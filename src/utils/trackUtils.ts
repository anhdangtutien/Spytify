import React from 'react';
import { Track } from '../types';

export const DEFAULT_COVER_FALLBACK =
  'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=300&auto=format&fit=crop&q=60';

export function extractCleanYtId(raw?: string): string | null {
  if (!raw) return null;
  let s = raw.trim();
  if (s.startsWith('yt_')) s = s.slice(3);
  if (s.includes('v=')) s = s.split('v=')[1].split('&')[0];
  if (s.includes('vi/')) s = s.split('vi/')[1].split('/')[0];
  if (/^[a-zA-Z0-9_-]{11}$/.test(s)) return s;
  return null;
}

/**
 * Deduplicates a list of tracks by ID and by Title (case-insensitive & trimmed)
 * Keeps the first occurrence and removes subsequent duplicates.
 */
export function deduplicateTracks(tracks: Track[]): Track[] {
  if (!tracks || !Array.isArray(tracks)) return [];
  const seenIds = new Set<string>();
  const seenPaths = new Set<string>();
  const seenTitles = new Set<string>();
  const result: Track[] = [];

  for (const t of tracks) {
    if (!t) continue;
    const rawId = (t.id || '').trim().toLowerCase();
    const rawPath = (t.path_or_url || '').trim();
    const rawTitle = (t.title || '').trim().toLowerCase();
    const rawArtist = (t.artist || '').trim().toLowerCase();

    if (rawId && seenIds.has(rawId)) {
      continue;
    }

    if (rawPath && seenPaths.has(rawPath)) {
      continue;
    }

    // Chỉ gộp trùng khi trùng cả tên bài VÀ nghệ sĩ — không gộp các bài khác nghệ sĩ chỉ vì trùng tên
    const titleKey = rawTitle && rawArtist ? `${rawTitle}___${rawArtist}` : '';
    if (titleKey && seenTitles.has(titleKey)) {
      continue;
    }

    if (rawId) seenIds.add(rawId);
    if (rawPath) seenPaths.add(rawPath);
    if (titleKey) seenTitles.add(titleKey);
    result.push(t);
  }

  return result;
}

/**
 * Returns either '#000000' or '#ffffff' depending on background brightness
 * to ensure maximum contrast and readability on any custom theme color.
 */
export function getContrastTextColor(hexColor?: string): '#000000' | '#ffffff' {
  if (!hexColor) return '#ffffff';
  const clean = hexColor.replace('#', '').trim();
  if (clean.length === 3) {
    const r = parseInt(clean[0] + clean[0], 16);
    const g = parseInt(clean[1] + clean[1], 16);
    const b = parseInt(clean[2] + clean[2], 16);
    const lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
    return lum > 0.62 ? '#000000' : '#ffffff';
  }
  if (clean.length === 6) {
    const r = parseInt(clean.substring(0, 2), 16);
    const g = parseInt(clean.substring(2, 4), 16);
    const b = parseInt(clean.substring(4, 6), 16);
    const lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
    return lum > 0.62 ? '#000000' : '#ffffff';
  }
  return '#ffffff';
}

/**
 * Optimizes thumbnail image URLs (e.g. YouTube maxresdefault -> mqdefault)
 * and rewrites blocked googleusercontent URLs when a YouTube video ID is available.
 */
export function optimizeThumbnailUrl(url: string | undefined, fallbackIdOrUrl?: string): string {
  const cleanVid = extractCleanYtId(fallbackIdOrUrl) || extractCleanYtId(url);
  if (!url || !url.trim()) {
    return cleanVid ? `https://i.ytimg.com/vi/${cleanVid}/mqdefault.jpg` : DEFAULT_COVER_FALLBACK;
  }
  if (url.includes('googleusercontent.com') && cleanVid) {
    return `https://i.ytimg.com/vi/${cleanVid}/mqdefault.jpg`;
  }
  if (url.includes('i.ytimg.com') || url.includes('img.youtube.com')) {
    return url.replace('maxresdefault', 'mqdefault').replace('hqdefault', 'mqdefault');
  }
  return url;
}

/**
 * Cleans YouTube and localized metadata artifacts from track titles.
 * E.g. "Outside (cùng với Ellie Goulding)" -> "Outside (feat. Ellie Goulding)"
 * E.g. "Die With A Smile [Official Music Video]" -> "Die With A Smile"
 */
export function sanitizeTrackTitle(title: string | undefined): string {
  if (!title) return '';
  return title
    .replace(/\s*\((?:cùng với|với|cùng)\s+([^)]+)\)/gi, ' (feat. $1)')
    .replace(/\s*\[(?:cùng với|với|cùng)\s+([^\]]+)\]/gi, ' (feat. $1)')
    .replace(/\s*\[(?:Official\s*(?:Music\s*)?Video|MV|Audio|Visualizer|Lyric\s*Video|HD|4K|Lyrics?|Lyric|7clouds(?:\s+Rap)?)\]/gi, '')
    .replace(/\s*\((?:Official\s*(?:Music\s*)?Video|MV|Audio|Visualizer|Lyric\s*Video|HD|4K|Lyrics?|Lyric|7clouds(?:\s+Rap)?)\)/gi, '')
    .trim();
}

/**
 * Universal onError handler for <img> tags so broken thumbnail icons never appear.
 */
export function handleImageError(
  e: React.SyntheticEvent<HTMLImageElement, Event>,
  fallbackIdOrUrl?: string
) {
  const img = e.currentTarget;
  const cleanVid = extractCleanYtId(fallbackIdOrUrl) || extractCleanYtId(img.src);

  if (cleanVid) {
    const hqUrl = `https://i.ytimg.com/vi/${cleanVid}/hqdefault.jpg`;
    if (img.src !== hqUrl && !img.dataset.triedHq) {
      img.dataset.triedHq = '1';
      img.src = hqUrl;
      return;
    }
  }

  if (img.src !== DEFAULT_COVER_FALLBACK) {
    img.src = DEFAULT_COVER_FALLBACK;
  }
}

/**
 * Converts a linear UI volume slider value (0..1, displayed 0%..100%)
 * to a perceptual gain (0..1) for HTML5 <audio>, WebRTC, and Rust Rodio.
 * Low slider values (5%..25%) become genuinely quiet while 100% stays at full gain.
 */
export function toPerceptualVolume(uiVol: number): number {
  const v = Math.max(0, Math.min(1, typeof uiVol === 'number' && !isNaN(uiVol) ? uiVol : 0.8));
  if (v <= 0) return 0;
  return Math.pow(v, 2.4);
}

/**
 * Converts a linear UI volume slider value (0..1) to a perceptual 0..100 integer
 * for YouTube / SoundCloud iframe player APIs.
 */
export function toPerceptualPlayerPercent(uiVol: number): number {
  const v = Math.max(0, Math.min(1, typeof uiVol === 'number' && !isNaN(uiVol) ? uiVol : 0.8));
  if (v <= 0) return 0;
  return Math.max(1, Math.min(100, Math.round(Math.pow(v, 2.2) * 100)));
}

const NON_MUSIC_TITLE_INDICATORS = [
  'walking tour', 'food tour', 'solo trip', 'travel vlog', 'city tour', 'street food',
  'vlog', 'du lịch', 'chợ đồng xuân', 'làm gì bây giờ',
  'podcast', 'reaction', 'interview', 'phỏng vấn', 'documentary', 'phim tài liệu',
  'tutorial', 'hướng dẫn', 'unboxing', 'gameplay', 'walkthrough', 'review phim',
  'tóm tắt phim', 'bản tin', 'thời sự', 'mukbang',
  'cooking', 'recipe', 'news ',
];

const CONDITIONAL_NON_MUSIC_INDICATORS = [
  'livestream', 'trực tiếp', 'asmr',
];

const NON_MUSIC_ARTIST_INDICATORS = [
  'solo trip', 'food tour', 'walking', 'travel', 'vlog', 'productions',
  'thế giới kỳ lạ', 'documentary', 'podcast', 'news', 'gaming',
];

const MUSIC_SIGNAL_INDICATORS = [
  'official', 'mv', 'music video', 'lyrics', 'lyric', 'audio', 'topic',
  'vevo', 'records', 'soundtrack', 'ost', 'acoustic', 'cover', 'remix',
  'feat', 'ft.',
];

const LONG_FORM_MUSIC_INDICATORS = [
  // Ambient / Instrumental / Không lời
  'ambient', 'soundscape', 'atmospheric', 'drone', 'instrumental', 'không lời', 'khong loi',
  'hòa tấu', 'hoa tau', 'nhạc thiền', 'nhac thien', 'nhạc ngủ', 'nhac ngu',
  'nhạc học bài', 'nhac hoc bai', 'nhạc thư giãn', 'nhac thu gian', 'nhạc chill', 'nhac chill',
  // Lofi / Chill / Study / Sleep / Focus / Relax / Nature
  'lofi', 'lo-fi', 'lo fi', 'chillhop', 'chillout', 'chill beats', 'chill music',
  'study music', 'sleep music', 'focus music', 'deep focus', 'relaxing', 'meditation',
  'healing', 'binaural', '432hz', '528hz', 'zen', 'yoga', 'rain sounds', 'tiếng mưa',
  'white noise', 'brown noise', 'pink noise', 'beats to', 'coffee shop', 'cafe music', 'cafe jazz',
  // Classical / Piano / Jazz / Synthwave / OST / Mixes
  'piano', 'guitar', 'violin', 'cello', 'flute', 'sáo trúc', 'classical', 'symphony',
  'concerto', 'sonata', 'nocturne', 'orchestra', 'jazz', 'bossa nova', 'synthwave',
  'retrowave', 'vaporwave', 'cyberpunk', 'dungeon synth', 'post-rock', 'shoegaze',
  'soundtrack', 'ost', 'bgm', 'dj set', 'boiler room', 'set nhạc', 'nonstop',
  'vinahouse', 'deep house', 'progressive house', 'techno', 'trance', 'dnb', 'drum and bass',
  'full album', 'continuous mix', 'megamix', 'mixtape', 'nhạc tuyển chọn', 'tuyển tập',
  'bolero', 'nhạc xưa', 'extended', '10 hour', '10 hours', '10 tiếng', '12 hour', '24/7', 'radio',
];

/**
 * Returns true when a track matches long-form music genres/moods/formats
 * (ambient, instrumental, lofi, study/sleep, classical, OST, DJ sets, full albums, 10h+ mixes).
 */
export function isLongFormMusicTrack(item: {
  title?: string;
  artist?: string;
  album?: string;
}): boolean {
  if (!item) return false;
  const combined = `${item.title || ''} ${item.artist || ''} ${item.album || ''}`.toLowerCase();
  return LONG_FORM_MUSIC_INDICATORS.some(k => combined.includes(k));
}

/**
 * Filters out non-music YouTube videos (travel vlogs, tours, podcasts, etc.)
 * while allowing long-duration music (including 10h+ ambient, instrumental, lofi, mixes).
 */
export function isLikelyMusicTrack(
  item: {
    title?: string;
    artist?: string;
    album?: string;
    duration_secs?: number;
    source?: string;
  },
  options?: { allowLongDuration?: boolean }
): boolean {
  if (!item) return false;
  if (item.source === 'local') return true;

  const tLow = (item.title || '').toLowerCase();
  const aLow = (item.artist || '').toLowerCase();

  if (NON_MUSIC_TITLE_INDICATORS.some(k => tLow.includes(k))) {
    return false;
  }
  if (NON_MUSIC_ARTIST_INDICATORS.some(k => aLow.includes(k))) {
    return false;
  }
  if (tLow.includes('khám phá') && !hasMusicSignal(item) && !isLongFormMusicTrack(item)) {
    return false;
  }

  const isLongForm = isLongFormMusicTrack(item);
  if (CONDITIONAL_NON_MUSIC_INDICATORS.some(k => tLow.includes(k)) && !isLongForm) {
    return false;
  }

  const dur = Number(item.duration_secs || 0);
  if (dur > 0 && dur < 45) return false;

  const longFormAllowed = Boolean(options?.allowLongDuration) || isLongForm;
  if (dur > 900 && !longFormAllowed) {
    return false;
  }

  return true;
}

/**
 * Returns true if the title or artist contains clear music release markers.
 */
export function hasMusicSignal(item: { title?: string; artist?: string }): boolean {
  const combined = `${item.title || ''} ${item.artist || ''}`.toLowerCase();
  return MUSIC_SIGNAL_INDICATORS.some(k => combined.includes(k));
}

function normalizeArtistName(artist?: string): string {
  return (artist || '')
    .toLowerCase()
    .replace(/\s*-\s*topic\b/gi, '')
    .replace(/\b(official|vevo|music|records|channel|entertainment)\b/gi, '')
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Checks whether two artist names represent the same artist after stripping channel suffixes.
 */
export function isSameArtistName(a?: string, b?: string): boolean {
  const normA = normalizeArtistName(a);
  const normB = normalizeArtistName(b);
  if (normA.length < 2 || normB.length < 2 || normA === 'unknown' || normB === 'unknown') {
    return false;
  }
  return normA === normB || normA.includes(normB) || normB.includes(normA);
}
