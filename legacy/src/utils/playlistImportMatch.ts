import { SearchResult } from '../types';
import { invoke } from '@tauri-apps/api/core';

export interface ImportedPlaylistTrack {
  title: string;
  artist: string;
  duration_secs: number;
  video_id?: string | null;
  source_url?: string | null;
  thumbnail?: string | null;
}

export type ExternalPlaylistProvider = 'youtube' | 'spotify' | 'soundcloud';

export interface ImportedPlaylistMetadata {
  provider: ExternalPlaylistProvider;
  title: string;
  description: string;
  cover_art?: string | null;
  tracks: ImportedPlaylistTrack[];
}

const SOUNDCLOUD_UTILITY_SEGMENTS = new Set([
  'search',
  'discover',
  'stream',
  'upload',
  'charts',
  'stations',
  'you',
  'settings',
  'terms-of-use',
  'pages',
]);

export function detectExternalPlaylistProvider(url: string): ExternalPlaylistProvider | null {
  const trimmed = (url || '').trim();
  if (!trimmed) return null;
  const lower = trimmed.toLowerCase();

  if (
    (lower.includes('youtube.com/') || lower.includes('youtu.be/')) &&
    (lower.includes('?list=') || lower.includes('&list='))
  ) {
    return 'youtube';
  }

  if (
    lower.includes('open.spotify.com/') &&
    (/\/playlist\/[a-z0-9]+/i.test(trimmed) || /\/album\/[a-z0-9]+/i.test(trimmed))
  ) {
    return 'spotify';
  }

  if (lower.includes('spotify.link/') || lower.includes('spoti.fi/')) {
    return 'spotify';
  }

  if (lower.includes('on.soundcloud.com/') || lower.includes('soundcloud.app.goo.gl/')) {
    return 'soundcloud';
  }

  if (lower.includes('soundcloud.com/')) {
    const afterHost = trimmed.split(/soundcloud\.com\//i)[1] || '';
    const pathOnly = afterHost.split(/[?#]/)[0] || '';
    const segments = pathOnly.split('/').filter(Boolean);
    if (segments.length >= 1) {
      const firstSeg = segments[0].toLowerCase();
      if (!SOUNDCLOUD_UTILITY_SEGMENTS.has(firstSeg)) {
        return 'soundcloud';
      }
    }
  }

  return null;
}

function normalizeTokens(text: string): string[] {
  return (text || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9]+/g, ' ')
    .trim()
    .split(/\s+/)
    .filter((t) => t.length >= 2);
}

const UNWANTED_VARIANT_TOKENS = [
  'karaoke',
  'nightcore',
  '8d',
  'slowed',
  'reverb',
  'cover',
  'reaction',
  'tutorial',
  'piano',
];

export function pickBestYoutubeMatchForImportedTrack(
  target: { title: string; artist: string; duration_secs: number },
  candidates: SearchResult[]
): SearchResult | null {
  if (!candidates || candidates.length === 0) return null;

  const targetTitleLower = (target.title || '').toLowerCase();
  const titleTokens = normalizeTokens(target.title);
  const artistTokens = normalizeTokens(target.artist);

  let best: SearchResult | null = null;
  let bestScore = -Infinity;

  for (const cand of candidates) {
    if (!cand || cand.source !== 'youtube' || !cand.url_or_id) continue;

    const candTitleLower = (cand.title || '').toLowerCase();
    const candArtistLower = (cand.artist || '').toLowerCase();
    const candCombined = `${candTitleLower} ${candArtistLower}`;

    let score = 0;

    // Title token matches
    if (titleTokens.length > 0) {
      let matched = 0;
      for (const tok of titleTokens) {
        if (candTitleLower.includes(tok)) {
          matched += 1;
        }
      }
      score += Math.round((matched / titleTokens.length) * 60);
    }

    // Artist overlap
    for (const tok of artistTokens) {
      if (candCombined.includes(tok)) {
        score += 15;
      }
    }

    // Prefer official audio / official video / topic uploads
    if (
      candTitleLower.includes('official audio') ||
      candTitleLower.includes('official video') ||
      candArtistLower.includes('topic') ||
      candTitleLower.includes('lyrics')
    ) {
      score += 10;
    }

    // Penalize unwanted derivative edits unless requested by target track title
    for (const bad of UNWANTED_VARIANT_TOKENS) {
      if (candTitleLower.includes(bad) && !targetTitleLower.includes(bad)) {
        score -= 45;
      }
    }

    // Duration proximity check
    if (target.duration_secs > 0 && cand.duration_secs > 0) {
      const diff = Math.abs(target.duration_secs - cand.duration_secs);
      if (diff <= 12) {
        score += 25;
      } else if (diff <= 25) {
        score += 12;
      } else if (diff > 90) {
        score -= 35;
      }
    }

    if (score > bestScore) {
      bestScore = score;
      best = cand;
    }
  }

  return best || candidates[0] || null;
}

/**
 * Native (Rust) variant: token normalisation stays in JS (cheap), the O(n ×
 * tokens) scoring loop runs in the Rust core. Falls back to the JS version on
 * the web build or when the invoke fails.
 */
export async function pickBestYoutubeMatchForImportedTrackNative(
  target: { title: string; artist: string; duration_secs: number },
  candidates: SearchResult[]
): Promise<SearchResult | null> {
  if (!candidates || candidates.length === 0) return null;
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return pickBestYoutubeMatchForImportedTrack(target, candidates);
  try {
    const best = await invoke<SearchResult | null>('pick_best_youtube_match', {
      targetTitleLower: (target.title || '').toLowerCase(),
      titleTokens: normalizeTokens(target.title),
      artistTokens: normalizeTokens(target.artist),
      targetDurationSecs: Math.max(0, Math.round(target.duration_secs || 0)),
      candidates,
    });
    return best ?? pickBestYoutubeMatchForImportedTrack(target, candidates);
  } catch {
    return pickBestYoutubeMatchForImportedTrack(target, candidates);
  }
}
