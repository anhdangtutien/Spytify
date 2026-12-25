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
 * Keeps the local downloaded copy of a track and hides the matching online row.
 * The online row itself is not deleted, so another device without the local file
 * can still fall back to its original YouTube/stream URL.
 */
export function deduplicateTracksPreferLocal(tracks: Track[]): Track[] {
  const base = deduplicateTracks(tracks);
  const localDurations = new Map<string, number[]>();
  const localSourceUrls = new Set<string>();

  for (const track of base) {
    if (track.source !== 'local') continue;
    const key = (track.title || '').trim().toLowerCase();
    if (!key) continue;
    const list = localDurations.get(key) || [];
    list.push(Number(track.duration_secs) || 0);
    localDurations.set(key, list);
    if (track.source_url) localSourceUrls.add(track.source_url.trim().toLowerCase());
  }

  if (localDurations.size === 0) return base;

  return base.filter(track => {
    if (track.source === 'local') return true;
    if (track.path_or_url && localSourceUrls.has(track.path_or_url.trim().toLowerCase())) {
      return false;
    }
    const key = (track.title || '').trim().toLowerCase();
    const durations = key ? localDurations.get(key) : undefined;
    if (!durations) return true;
    const onlineDuration = Number(track.duration_secs) || 0;
    return !durations.some(localDuration =>
      !localDuration || !onlineDuration || Math.abs(localDuration - onlineDuration) <= 3
    );
  });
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

function srgbToLinear(c: number): number {
  return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function getRelativeLuminance(r: number, g: number, b: number): number {
  return 0.2126 * srgbToLinear(r) + 0.7152 * srgbToLinear(g) + 0.0722 * srgbToLinear(b);
}

function softenAccentColor(hexColor: string, ratio = 0.3): string {
  let clean = hexColor.trim().toLowerCase();
  if (clean === 'white') clean = '#ffffff';
  if (clean.startsWith('#')) clean = clean.slice(1);
  if (clean.length === 3 && /^[0-9a-f]{3}$/.test(clean)) {
    clean = clean[0] + clean[0] + clean[1] + clean[1] + clean[2] + clean[2];
  }
  if (!/^[0-9a-f]{6}$/.test(clean)) return hexColor;
  const mix = (value: number) =>
    Math.round(value + (255 - value) * ratio)
      .toString(16)
      .padStart(2, '0');
  const r = parseInt(clean.substring(0, 2), 16);
  const g = parseInt(clean.substring(2, 4), 16);
  const b = parseInt(clean.substring(4, 6), 16);
  return `#${mix(r)}${mix(g)}${mix(b)}`;
}

function rgbToHsl(r: number, g: number, b: number): [number, number, number] {
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  if (max === min) return [0, 0, l];
  const d = max - min;
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  let h = 0;
  if (max === r) h = (g - b) / d + (g < b ? 6 : 0);
  else if (max === g) h = (b - r) / d + 2;
  else h = (r - g) / d + 4;
  return [h / 6, s, l];
}

function hueToRgb(p: number, q: number, t: number): number {
  let nt = t;
  if (nt < 0) nt += 1;
  if (nt > 1) nt -= 1;
  if (nt < 1 / 6) return p + (q - p) * 6 * nt;
  if (nt < 1 / 2) return q;
  if (nt < 2 / 3) return p + (q - p) * (2 / 3 - nt) * 6;
  return p;
}

function hslToRgb(h: number, s: number, l: number): [number, number, number] {
  if (s === 0) return [l, l, l];
  const q = l < 0.5 ? l * (1 + s) : l + s - l * s;
  const p = 2 * l - q;
  return [hueToRgb(p, q, h + 1 / 3), hueToRgb(p, q, h), hueToRgb(p, q, h - 1 / 3)];
}

/**
 * Ensures any accent color has crisp visual contrast on soft warm Light Mode
 * surfaces (#ece9e2 / #f4f2ec) while leaving Dark Mode colors untouched.
 */
export function getReadableAccentColor(
  hexColor?: string,
  themeMode: 'dark' | 'light' = 'dark'
): string {
  if (!hexColor) return '#ff7a95';
  if (themeMode !== 'light') return softenAccentColor(hexColor);

  let clean = hexColor.trim();
  if (clean.toLowerCase() === 'white') clean = '#ffffff';
  if (clean.startsWith('#')) clean = clean.slice(1);
  if (clean.length === 3 && /^[0-9a-fA-F]{3}$/.test(clean)) {
    clean = clean[0] + clean[0] + clean[1] + clean[1] + clean[2] + clean[2];
  }
  if (!/^[0-9a-fA-F]{6}$/.test(clean)) return hexColor;

  const r = parseInt(clean.substring(0, 2), 16) / 255;
  const g = parseInt(clean.substring(2, 4), 16) / 255;
  const b = parseInt(clean.substring(4, 6), 16) / 255;
  const lum = getRelativeLuminance(r, g, b);
  const [h, s, l] = rgbToHsl(r, g, b);

  // Near-white or low-saturation pale grays blend into cream paper backgrounds
  if (s < 0.14 && lum > 0.35) {
    return '#1f242d';
  }
  if (lum <= 0.28) {
    return `#${clean.toLowerCase()}`;
  }

  const sat = Math.min(1, Math.max(s, 0.72));
  let low = 0.08;
  let high = l;
  for (let i = 0; i < 16; i++) {
    const mid = (low + high) / 2;
    const [mr, mg, mb] = hslToRgb(h, sat, mid);
    if (getRelativeLuminance(mr, mg, mb) <= 0.20) {
      low = mid;
    } else {
      high = mid;
    }
  }

  const [fr, fg, fb] = hslToRgb(h, sat, low);
  const toHex = (v: number) => Math.max(0, Math.min(255, Math.round(v * 255))).toString(16).padStart(2, '0');
  return `#${toHex(fr)}${toHex(fg)}${toHex(fb)}`;
}

/**
 * Strips leading emoji / pictographic / playback symbol prefixes from notification strings
 * so toasts stay clean, text-only, and minimal across the app.
 */
export function formatCleanNotificationText(message: string): string {
  if (!message) return '';
  return message
    .replace(
      /^(?:[\p{Extended_Pictographic}\p{Emoji_Presentation}\u25B6\u23F9\u23ED\u23EE\u26A0\u26A1\u2705\u274C\u2728\u2601\u2139\uFE0E\uFE0F\u200D]+\s*)+/gu,
      ''
    )
    .trim();
}

export type ThumbnailSizePreset = 'thumb' | 'card' | 'hero';

/**
 * Optimizes thumbnail image URLs (e.g. YouTube maxresdefault -> mqdefault,
 * iTunes/Deezer/SoundCloud oversized covers -> appropriately sized CDN URLs)
 * to avoid multi-megabyte GPU/Blink bitmap allocations on small tiles,
 * and rewrites blocked googleusercontent URLs when a YouTube video ID is available.
 */
export function optimizeThumbnailUrl(
  url: string | undefined,
  fallbackIdOrUrl?: string,
  size: ThumbnailSizePreset = 'card'
): string {
  const cleanVid = extractCleanYtId(fallbackIdOrUrl) || extractCleanYtId(url);
  if (!url || !url.trim()) {
    return cleanVid ? `https://i.ytimg.com/vi/${cleanVid}/mqdefault.jpg` : DEFAULT_COVER_FALLBACK;
  }
  if (url.includes('googleusercontent.com') && cleanVid) {
    return `https://i.ytimg.com/vi/${cleanVid}/mqdefault.jpg`;
  }
  if (url.includes('i.ytimg.com') || url.includes('img.youtube.com')) {
    if (size === 'hero') return url;
    return url.replace('maxresdefault', 'mqdefault').replace('hqdefault', 'mqdefault');
  }
  if (size !== 'hero') {
    if (url.includes('mzstatic.com')) {
      const targetDim = size === 'thumb' ? 200 : 400;
      return url.replace(
        /\/(\d{3,4})x(\d{3,4})(bb|cc)?\.(jpg|jpeg|png|webp)(\?.*)?$/i,
        (_m, w, h, suffix, ext, qs) => {
          const maxCur = Math.max(parseInt(w, 10) || 0, parseInt(h, 10) || 0);
          if (maxCur > targetDim) {
            return `/${targetDim}x${targetDim}${suffix || 'bb'}.${ext}${qs || ''}`;
          }
          return _m;
        }
      );
    }
    if (url.includes('dzcdn.net')) {
      const targetDim = size === 'thumb' ? 250 : 500;
      return url.replace(/\/(\d{3,4})x(\d{3,4})-/i, (_m, w, h) => {
        const maxCur = Math.max(parseInt(w, 10) || 0, parseInt(h, 10) || 0);
        return maxCur > targetDim ? `/${targetDim}x${targetDim}-` : _m;
      });
    }
    if (url.includes('sndcdn.com')) {
      if (size === 'thumb') {
        return url.replace(/-(?:original|t500x500|crop)\b/i, '-t300x300');
      }
      return url.replace(/-original\b/i, '-t500x500');
    }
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
 * Automatically zooms letterboxed / 4:3 YouTube-style album covers (e.g. 480×360
 * with baked-in black/gray bars) so the inner square artwork fills the frame.
 * Uses CSS `transform` so it composes cleanly with Tailwind v4 `scale-*` hover utilities.
 */
const COVER_AUTO_ZOOM_CACHE_MAX = 300;
const coverAutoZoomCache = new Map<string, string>();
const coverAutoZoomInFlight = new Set<string>();

function rememberCoverAutoZoom(key: string, value: string): void {
  coverAutoZoomCache.delete(key);
  coverAutoZoomCache.set(key, value);
  while (coverAutoZoomCache.size > COVER_AUTO_ZOOM_CACHE_MAX) {
    const oldest = coverAutoZoomCache.keys().next().value;
    if (oldest === undefined) break;
    coverAutoZoomCache.delete(oldest);
  }
}

function measureBakedCoverBarTransform(source: CanvasImageSource): string | null {
  if (typeof document === 'undefined') return null;
  const size = 64;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx) return null;
  ctx.drawImage(source, 0, 0, size, size);
  const { data } = ctx.getImageData(0, 0, size, size);

  const sampleStart = Math.floor(size * 0.2);
  const sampleEnd = Math.ceil(size * 0.8);
  const sampleCount = Math.max(1, sampleEnd - sampleStart);
  const maxScan = Math.floor(size * 0.24);

  const isUniformBar = (horizontal: boolean, lineIdx: number): boolean => {
    let minR = 255, minG = 255, minB = 255;
    let maxR = 0, maxG = 0, maxB = 0;
    let sumLum = 0;
    for (let i = sampleStart; i < sampleEnd; i += 1) {
      const x = horizontal ? i : lineIdx;
      const y = horizontal ? lineIdx : i;
      const off = (y * size + x) * 4;
      const a = data[off + 3];
      if (a < 220) return false;
      const r = data[off];
      const g = data[off + 1];
      const b = data[off + 2];
      if (r < minR) minR = r;
      if (g < minG) minG = g;
      if (b < minB) minB = b;
      if (r > maxR) maxR = r;
      if (g > maxG) maxG = g;
      if (b > maxB) maxB = b;
      sumLum += 0.299 * r + 0.587 * g + 0.114 * b;
    }
    const maxSpread = Math.max(maxR - minR, maxG - minG, maxB - minB);
    const meanLum = sumLum / sampleCount;
    return maxSpread <= 18 && meanLum < 78;
  };

  let topBars = 0;
  while (topBars < maxScan && isUniformBar(true, topBars)) topBars += 1;
  let bottomBars = 0;
  while (bottomBars < maxScan && isUniformBar(true, size - 1 - bottomBars)) bottomBars += 1;
  let leftBars = 0;
  while (leftBars < maxScan && isUniformBar(false, leftBars)) leftBars += 1;
  let rightBars = 0;
  while (rightBars < maxScan && isUniformBar(false, size - 1 - rightBars)) rightBars += 1;

  const insetRatio = Math.max(topBars, bottomBars, leftBars, rightBars) / size;
  if (insetRatio < 0.035 || insetRatio >= 0.4) return null;
  const scale = Math.min(1.55, 1 / (1 - 2 * insetRatio) + 0.02);
  return `scale(${scale.toFixed(2)})`;
}

export function applyCoverAutoZoom(e: React.SyntheticEvent<HTMLImageElement>): void {
  const img = e.currentTarget;
  const w = img.naturalWidth;
  const h = img.naturalHeight;
  if (!w || !h) return;
  // Detect YouTube's 120x90 grey "..." placeholder image (returned with HTTP 200/404)
  if (w <= 120 && h <= 90 && /ytimg\.com\/vi\//i.test(img.currentSrc || img.src || '')) {
    const cur = img.currentSrc || img.src || '';
    if (/\/(maxresdefault|sddefault)\.jpg/i.test(cur) && img.dataset.ytDowngraded !== '1') {
      img.dataset.ytDowngraded = '1';
      img.src = cur.replace(/\/(maxresdefault|sddefault)\.jpg/i, '/hqdefault.jpg');
      return;
    }
    if (img.dataset.ytPlaceholderHandled !== '1') {
      img.dataset.ytPlaceholderHandled = '1';
      img.dispatchEvent(new Event('error'));
      return;
    }
  }
  const ratio = w / h;
  let fallbackTransform = '';
  if (ratio >= 1.22 && ratio <= 1.45) {
    fallbackTransform = 'scale(1.38)';
  } else if (ratio > 1.45 || ratio < 0.82) {
    fallbackTransform = 'scale(1.08)';
  }
  img.style.transform = fallbackTransform;

  const src = img.currentSrc || img.src || '';
  if (!src || ratio < 0.85 || ratio > 1.2) return;

  const cached = coverAutoZoomCache.get(src);
  if (cached !== undefined) {
    if (cached) img.style.transform = cached;
    return;
  }

  try {
    const detected = measureBakedCoverBarTransform(img);
    rememberCoverAutoZoom(src, detected || fallbackTransform);
    if (detected) img.style.transform = detected;
    return;
  } catch {
    // Origin lacked CORS headers on the visible <img>; probe once offscreen without breaking display.
  }

  if (coverAutoZoomInFlight.has(src) || typeof Image === 'undefined') return;
  coverAutoZoomInFlight.add(src);
  const probe = new Image();
  probe.crossOrigin = 'anonymous';
  probe.onload = () => {
    coverAutoZoomInFlight.delete(src);
    try {
      const detected = measureBakedCoverBarTransform(probe);
      const resolved = detected || fallbackTransform;
      rememberCoverAutoZoom(src, resolved);
      if (detected && img.isConnected && (img.currentSrc || img.src) === src) {
        img.style.transform = detected;
      }
    } catch {
      rememberCoverAutoZoom(src, fallbackTransform);
    }
  };
  probe.onerror = () => {
    coverAutoZoomInFlight.delete(src);
    rememberCoverAutoZoom(src, fallbackTransform);
  };
  probe.src = src;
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

/**
 * Computes the next clamped UI volume (0..1) for keyboard arrow / PageUp / PageDown / Home / End shortcuts.
 * Returns null when the key does not control volume.
 */
export function adjustVolumeByKey(
  currentVolume: number,
  key: string,
  shiftKey = false
): number | null {
  const safe = Math.max(0, Math.min(1, Number.isFinite(currentVolume) ? currentVolume : 0.8));
  const step = shiftKey ? 0.01 : 0.05;
  let next: number;
  if (key === 'ArrowUp' || key === 'ArrowRight') {
    next = safe + step;
  } else if (key === 'ArrowDown' || key === 'ArrowLeft') {
    next = safe - step;
  } else if (key === 'PageUp') {
    next = safe + 0.1;
  } else if (key === 'PageDown') {
    next = safe - 0.1;
  } else if (key === 'Home') {
    next = 0;
  } else if (key === 'End') {
    next = 1;
  } else {
    return null;
  }
  const clamped = Math.max(0, Math.min(1, next));
  return Math.round(clamped * 100) / 100;
}

const MP4_MEDIA_EXTENSION_REGEX = /\.mp4(?:[?#].*)?$/i;

/**
 * Returns true if the given track is a local .mp4 file (including web-imported indexeddb:// .mp4 IDs)
 * whose media container may carry a video stream in addition to audio.
 */
export function isLocalVideoCandidate(
  track: Pick<Track, 'source' | 'path_or_url' | 'id'> | null | undefined
): boolean {
  if (!track || track.source !== 'local') return false;
  const path = (track.path_or_url || '').trim();
  const id = (track.id || '').trim();
  return MP4_MEDIA_EXTENSION_REGEX.test(path) || MP4_MEDIA_EXTENSION_REGEX.test(id);
}
/**
 * Indicator lists shared with the Rust related-track scorer. Kept here as the
 * single source of truth so JS and Rust make identical decisions.
 */
export const RELATED_TRACK_INDICATORS = {
  nonMusicTitle: NON_MUSIC_TITLE_INDICATORS,
  nonMusicArtist: NON_MUSIC_ARTIST_INDICATORS,
  conditionalNonMusic: CONDITIONAL_NON_MUSIC_INDICATORS,
  musicSignal: MUSIC_SIGNAL_INDICATORS,
  longForm: LONG_FORM_MUSIC_INDICATORS,
  discoveryToken: 'khám phá',
};
