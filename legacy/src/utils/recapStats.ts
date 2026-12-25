import { invoke } from '@tauri-apps/api/core';
import { HistoryItem, UserStats } from '../types';

export type RecapVibeKey =
  | 'night_owl'
  | 'early_bird'
  | 'afternoon_groover'
  | 'all_day_explorer';

export interface RecapArtistStat {
  name: string;
  plays: number;
  percent: number;
}

export interface RecapTrackStat {
  id: string;
  title: string;
  artist: string;
  thumbnail?: string;
  plays: number;
}

export interface SpytifyRecapSummary {
  year: number;
  totalPlays: number;
  estimatedMinutes: number;
  estimatedHours: number;
  favoritesCount: number;
  albumsCount: number;
  topArtists: RecapArtistStat[];
  topTracks: RecapTrackStat[];
  peakHour: number;
  vibeKey: RecapVibeKey;
}

function safeParseTrackJson(raw?: string): {
  title?: string;
  artist?: string;
  cover_art?: string | null;
  duration_secs?: number;
} | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch {
    return null;
  }
}

export function computeSpytifyRecap(params: {
  history: HistoryItem[];
  stats: UserStats;
  favoritesCount: number;
  albumsCount: number;
  year?: number;
}): SpytifyRecapSummary {
  const year = params.year ?? new Date().getFullYear();
  const history = Array.isArray(params.history) ? params.history : [];
  const totalPlays = Math.max(params.stats?.total_played || 0, history.length);

  const artistMap = new Map<string, { name: string; plays: number }>();
  const trackMap = new Map<string, RecapTrackStat>();
  const hourCounts = new Array<number>(24).fill(0);

  let sampledSecs = 0;
  let sampledWithDuration = 0;

  for (const item of history) {
    const meta = safeParseTrackJson(item.track_json);
    const title = (item.track_title || meta?.title || 'Unknown Track').trim();
    const artist = (item.artist || meta?.artist || 'Unknown Artist').trim();
    const thumbnail = item.cover_art || meta?.cover_art || undefined;
    const rawDuration = item.duration_secs || meta?.duration_secs;
    const durationSecs =
      typeof rawDuration === 'number' && rawDuration > 0 && rawDuration < 7200
        ? rawDuration
        : null;

    if (durationSecs) {
      sampledSecs += durationSecs;
      sampledWithDuration += 1;
    }

    if (artist && artist.toLowerCase() !== 'unknown' && artist.toLowerCase() !== 'unknown artist') {
      const key = artist.toLowerCase();
      const prev = artistMap.get(key);
      if (prev) {
        prev.plays += 1;
      } else {
        artistMap.set(key, { name: artist, plays: 1 });
      }
    }

    const trackKey = (item.track_id || `${title.toLowerCase()}__${artist.toLowerCase()}`).trim();
    const prevTrack = trackMap.get(trackKey);
    if (prevTrack) {
      prevTrack.plays += 1;
      if (!prevTrack.thumbnail && thumbnail) prevTrack.thumbnail = thumbnail;
    } else {
      trackMap.set(trackKey, {
        id: item.track_id || trackKey,
        title,
        artist,
        thumbnail,
        plays: 1,
      });
    }

    if (item.listened_at) {
      const dt = new Date(item.listened_at);
      if (!isNaN(dt.getTime())) {
        const h = dt.getHours();
        if (h >= 0 && h < 24) hourCounts[h] += 1;
      }
    }
  }

  // Fallback top artist from DB stats if history didn't include artist rows
  if (artistMap.size === 0 && params.stats?.top_artist) {
    const clean = params.stats.top_artist.trim();
    if (clean && clean.toLowerCase() !== 'unknown') {
      artistMap.set(clean.toLowerCase(), { name: clean, plays: Math.max(1, totalPlays) });
    }
  }

  const sortedArtists = Array.from(artistMap.values()).sort((a, b) => b.plays - a.plays).slice(0, 5);
  const maxArtistPlays = sortedArtists[0]?.plays || 1;
  const topArtists: RecapArtistStat[] = sortedArtists.map(a => ({
    name: a.name,
    plays: a.plays,
    percent: Math.max(18, Math.round((a.plays / maxArtistPlays) * 100)),
  }));

  const topTracks = Array.from(trackMap.values()).sort((a, b) => b.plays - a.plays).slice(0, 5);

  const avgTrackSecs = sampledWithDuration > 0 ? sampledSecs / sampledWithDuration : 215;
  const estimatedMinutes = Math.round((totalPlays * avgTrackSecs) / 60);
  const estimatedHours = Math.round((estimatedMinutes / 60) * 10) / 10;

  let peakHour = 21;
  let maxHourCount = 0;
  for (let h = 0; h < 24; h++) {
    if (hourCounts[h] > maxHourCount) {
      maxHourCount = hourCounts[h];
      peakHour = h;
    }
  }

  let vibeKey: RecapVibeKey = 'all_day_explorer';
  if (maxHourCount > 0) {
    if (peakHour >= 22 || peakHour < 5) {
      vibeKey = 'night_owl';
    } else if (peakHour >= 5 && peakHour < 12) {
      vibeKey = 'early_bird';
    } else if (peakHour >= 12 && peakHour < 18) {
      vibeKey = 'afternoon_groover';
    }
  }

  return {
    year,
    totalPlays,
    estimatedMinutes,
    estimatedHours,
    favoritesCount: Math.max(0, params.favoritesCount || params.stats?.favorite_count || 0),
    albumsCount: Math.max(0, params.albumsCount || 0),
    topArtists,
    topTracks,
    peakHour,
    vibeKey,
  };
}
/**
 * Rust-backed recap computation (same result as `computeSpytifyRecap`).
 * Falls back to the JS implementation on the web build or on invoke failures.
 */
export async function computeSpytifyRecapNative(params: {
  history: HistoryItem[];
  stats: UserStats;
  favoritesCount: number;
  albumsCount: number;
  year?: number;
}): Promise<SpytifyRecapSummary> {
  const fallback = () => computeSpytifyRecap(params);
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return fallback();
  try {
    const result = await invoke<SpytifyRecapSummary>('compute_recap', {
      history: Array.isArray(params.history) ? params.history : [],
      totalPlayed: params.stats?.total_played || 0,
      statsTopArtist: params.stats?.top_artist ?? null,
      favoriteCount: params.stats?.favorite_count || 0,
      favoritesCount: params.favoritesCount || 0,
      albumsCount: params.albumsCount || 0,
      year: params.year ?? null,
      timezoneOffsetMinutes: new Date().getTimezoneOffset(),
    });
    return result && typeof result === 'object' ? result : fallback();
  } catch {
    return fallback();
  }
}
