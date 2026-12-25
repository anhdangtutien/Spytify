import { ArtistMix, SearchResult } from '../types';
import { LanguageCode, pickLang } from '../locales/i18n';

const PLAYLIST_COMPILATION_RE =
  /(^|\b)(playlist[-:\s]|the playlist|full playlist|full album|most popular hits playlist|top of the music hits|1 hour|2 hours|nonstop mix)(\b|$)/i;

function normalizeText(val?: string | null): string {
  return String(val || '')
    .toLowerCase()
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Filters out long playlist/album compilation videos so mixes play crisp individual tracks.
 * Gracefully falls back to the input list if fewer than 3 single tracks remain.
 */
export function filterOutPlaylistCompilations(tracks: SearchResult[]): SearchResult[] {
  if (!Array.isArray(tracks) || tracks.length === 0) return [];
  const clean = tracks.filter((t) => {
    if (!t || !t.title) return false;
    const duration = Number(t.duration_secs) || 0;
    if (duration > 600) return false;
    if (PLAYLIST_COMPILATION_RE.test(t.title)) return false;
    return true;
  });
  return clean.length >= 3 ? clean : tracks;
}

export interface BuildCombinedArtistMixParams {
  primaryArtist: { artist: string; avatar?: string | null };
  companionArtists: Array<{ artist: string; avatar?: string | null }>;
  tracksByArtist: Array<{ artist: string; tracks: SearchResult[] }>;
  language: LanguageCode;
  maxTracks?: number;
  cardPaletteHex?: string;
}

/**
 * Combines tracks from the main artist and both companion artists using a 2-1-1
 * weighted round-robin interleave so every artist represented on the card is heard immediately.
 */
export function buildCombinedArtistMix({
  primaryArtist,
  companionArtists,
  tracksByArtist,
  language,
  maxTracks = 28,
  cardPaletteHex,
}: BuildCombinedArtistMixParams): ArtistMix {
  const featuredArtists: Array<{ artist: string; avatar?: string | null }> = [];
  const seenNames = new Set<string>();

  for (const candidate of [primaryArtist, ...companionArtists]) {
    const cleanName = String(candidate?.artist || '').trim();
    const key = cleanName.toLowerCase();
    if (!cleanName || seenNames.has(key)) continue;
    seenNames.add(key);
    featuredArtists.push({ artist: cleanName, avatar: candidate.avatar });
  }

  const pools = featuredArtists.map((entry) => {
    const key = entry.artist.toLowerCase();
    const matched = tracksByArtist.find(
      (group) => group.artist.trim().toLowerCase() === key
    );
    const cleaned = filterOutPlaylistCompilations(matched?.tracks || []);
    return {
      artist: entry.artist,
      items: cleaned,
      cursor: 0,
    };
  });

  const combined: SearchResult[] = [];
  const seenIds = new Set<string>();
  const seenTitleArtist = new Set<string>();

  const pushUnique = (track?: SearchResult): boolean => {
    if (!track || !track.url_or_id || !track.title) return false;
    const idKey = normalizeText(track.url_or_id);
    const titleKey = `${normalizeText(track.title)}::${normalizeText(track.artist)}`;
    if (seenIds.has(idKey) || seenTitleArtist.has(titleKey)) return false;
    seenIds.add(idKey);
    seenTitleArtist.add(titleKey);
    combined.push(track);
    return true;
  };

  // Weighted 2-1-1 interleave: 2 from primary artist, 1 from each companion per cycle
  let madeProgress = true;
  while (combined.length < maxTracks && madeProgress) {
    madeProgress = false;
    for (let pIdx = 0; pIdx < pools.length && combined.length < maxTracks; pIdx++) {
      const pool = pools[pIdx];
      const quota = pIdx === 0 ? 2 : 1;
      let taken = 0;
      while (taken < quota && pool.cursor < pool.items.length && combined.length < maxTracks) {
        const candidate = pool.items[pool.cursor++];
        if (pushUnique(candidate)) {
          taken += 1;
          madeProgress = true;
        }
      }
      if (pool.cursor < pool.items.length) {
        madeProgress = true;
      }
    }
  }

  const artistNames = featuredArtists.map((a) => a.artist);
  const artistLabel = artistNames.join(', ');
  const hasCompanions = featuredArtists.length > 1;
  const title = hasCompanions
    ? `${primaryArtist.artist} Top Mix`
    : `${primaryArtist.artist} Mix`;

  const description = pickLang(language, {
    vi: `Mix tổng hợp từ ${artistLabel} và những giai điệu tương đồng`,
    en: `Blended mix featuring ${artistLabel} and more`,
    ja: `${artistLabel} ほか関連トラックをブレンドしたミックス`,
    zh: `融合 ${artistLabel} 与相似旋律的精选混音`,
    ko: `${artistLabel} 외 비슷한 분위기의 트랙을 담은 믹스`,
  });

  const companionAvatars = featuredArtists
    .slice(1)
    .map((a) => a.avatar)
    .filter((v): v is string => Boolean(v));

  return {
    artist: artistLabel || primaryArtist.artist,
    title,
    description,
    cover_art: primaryArtist.avatar || combined[0]?.thumbnail || null,
    track_count: combined.length,
    tracks: combined,
    ...(cardPaletteHex ? { card_palette_hex: cardPaletteHex } : {}),
    ...(companionAvatars.length > 0 ? { companion_avatars: companionAvatars } : {}),
  };
}
