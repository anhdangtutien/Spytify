import { Track } from '../types';

export type LiveTrackLike = Pick<Track, 'source' | 'title' | 'album' | 'duration_secs' | 'is_live'>;

const RECORDED_LIVE_KEYWORDS = [
  'live lounge',
  'live session',
  'live at',
  'live in',
  'live acoustic',
  'live version',
  'live performance',
  'live cover',
];

/**
 * Single source of truth for "is this YouTube item a live broadcast?".
 *
 * Order of precedence:
 *  1. Explicit `is_live` flag (channel-RSS videos are `false` even while their
 *     duration is still unknown, so they keep a seekable timeline).
 *  2. Recorded-live sessions (e.g. "Live at Wembley") are regular videos.
 *  3. Missing duration or live/radio keywords in the title.
 */
export function isTrackLiveBroadcast(track?: LiveTrackLike | null): boolean {
  if (!track || track.source !== 'youtube') return false;
  if (track.is_live === true) return true;
  if (track.is_live === false) return false;
  if (track.album === 'On-Demand Music Queue') return false;

  const title = (track.title || '').toLowerCase();
  if (RECORDED_LIVE_KEYWORDS.some(keyword => title.includes(keyword))) return false;

  const duration = track.duration_secs || 0;
  if (duration <= 0) return true;

  if (
    title.includes('24/7') ||
    title.includes('trực tiếp') ||
    title.includes('livestream') ||
    title.includes('live stream') ||
    title.includes('live radio') ||
    title.includes('hip hop radio') ||
    title.includes('lofi radio') ||
    title.includes('chill radio')
  ) {
    return true;
  }

  if (title.includes('radio') || title.includes('live')) {
    return duration > 7200;
  }

  return false;
}
