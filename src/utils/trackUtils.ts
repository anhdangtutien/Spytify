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
