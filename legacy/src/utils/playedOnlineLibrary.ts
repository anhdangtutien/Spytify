import { Track } from '../types';
import { deduplicateTracks } from './trackUtils';

export const PLAYED_ONLINE_TRACKS_KEY = 'spytify_played_online_tracks_v1';
export const MAX_PLAYED_ONLINE_TRACKS = 200;

export type OnlineStreamSource = 'youtube' | 'soundcloud' | 'audius';

export function isOnlineStreamSource(
  source: Track['source'] | string | undefined
): source is OnlineStreamSource {
  return source === 'youtube' || source === 'soundcloud' || source === 'audius';
}

function getDefaultStorage(): Pick<Storage, 'getItem' | 'setItem'> | null {
  try {
    return typeof localStorage !== 'undefined' ? localStorage : null;
  } catch {
    return null;
  }
}

function isSameOnlineTrack(a: Track, b: Track): boolean {
  if (a.id && b.id && a.id === b.id) return true;
  if (a.path_or_url && b.path_or_url && a.path_or_url === b.path_or_url) return true;
  if (a.source === b.source) {
    const aTitle = (a.title || '').trim().toLowerCase();
    const bTitle = (b.title || '').trim().toLowerCase();
    const aArtist = (a.artist || '').trim().toLowerCase();
    const bArtist = (b.artist || '').trim().toLowerCase();
    if (aTitle && bTitle && aTitle === bTitle && aArtist === bArtist) {
      return true;
    }
  }
  return false;
}

/**
 * Load persisted online tracks that the user actually played.
 */
export function loadPlayedOnlineTracks(
  storage: Pick<Storage, 'getItem'> | null = getDefaultStorage()
): Track[] {
  try {
    const raw = storage?.getItem(PLAYED_ONLINE_TRACKS_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    const valid = parsed.filter(
      (t: any): t is Track =>
        Boolean(
          t &&
            typeof t === 'object' &&
            typeof t.id === 'string' &&
            t.id &&
            typeof t.title === 'string' &&
            t.title &&
            isOnlineStreamSource(t.source)
        )
    );
    return deduplicateTracks(valid).slice(0, MAX_PLAYED_ONLINE_TRACKS);
  } catch {
    return [];
  }
}

/**
 * Persist played online tracks to localStorage.
 */
export function savePlayedOnlineTracks(
  list: Track[],
  storage: Pick<Storage, 'setItem'> | null = getDefaultStorage()
): void {
  try {
    storage?.setItem(
      PLAYED_ONLINE_TRACKS_KEY,
      JSON.stringify(list.slice(0, MAX_PLAYED_ONLINE_TRACKS))
    );
  } catch {}
}

/**
 * Record an online track when playback actually starts (most recently played first).
 * Ignores local tracks and preserves is_downloaded if previously downloaded.
 */
export function recordPlayedOnlineTrack(
  prev: Track[],
  track: Track,
  maxItems = MAX_PLAYED_ONLINE_TRACKS
): Track[] {
  if (!track || !track.title || !isOnlineStreamSource(track.source)) {
    return prev;
  }

  const existing = prev.find(t => isSameOnlineTrack(t, track));
  const mergedTrack: Track =
    existing?.is_downloaded && !track.is_downloaded
      ? { ...track, is_downloaded: true }
      : track;

  const rest = prev.filter(t => !isSameOnlineTrack(t, track));
  return deduplicateTracks([mergedTrack, ...rest]).slice(0, maxItems);
}

/**
 * Mark an already-played online track as downloaded without inserting unplayed tracks.
 */
export function markPlayedOnlineTrackDownloaded(prev: Track[], track: Track): Track[] {
  if (!track) return prev;
  let changed = false;
  const next = prev.map(t => {
    if (isSameOnlineTrack(t, track) && !t.is_downloaded) {
      changed = true;
      return { ...t, is_downloaded: true };
    }
    return t;
  });
  return changed ? next : prev;
}

/**
 * Filter the played online library strictly by a single online streaming source.
 */
export function filterPlayedTracksByOnlineSource(
  playedOnlineTracks: Track[],
  source: OnlineStreamSource
): Track[] {
  return deduplicateTracks(playedOnlineTracks.filter(t => t.source === source));
}
