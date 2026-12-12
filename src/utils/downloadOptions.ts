import { Track } from '../types';
import { deduplicateTracks, isLocalVideoCandidate } from './trackUtils';

export type DownloadFormatMode = 'audio' | 'video';

/** MP4 resolution requested from yt-dlp ("auto" = best up to 4K). */
export type DownloadVideoQuality = 'auto' | '2160' | '1440' | '1080' | '720' | '480' | '360';

export const DOWNLOAD_FORMAT_STORAGE_KEY = 'spytify_download_format_mode';
export const DOWNLOAD_VIDEO_QUALITY_STORAGE_KEY = 'spytify_download_video_quality';

/** Highest resolution used for "auto" (keeps 8K downloads out of the library). */
export const DOWNLOAD_AUTO_MAX_HEIGHT = 2160;

export interface DownloadVideoQualityOption {
  value: DownloadVideoQuality;
  /** Max height passed to yt-dlp; null for the automatic choice. */
  maxHeight: number | null;
}

export const DOWNLOAD_VIDEO_QUALITY_OPTIONS: DownloadVideoQualityOption[] = [
  { value: 'auto', maxHeight: null },
  { value: '2160', maxHeight: 2160 },
  { value: '1440', maxHeight: 1440 },
  { value: '1080', maxHeight: 1080 },
  { value: '720', maxHeight: 720 },
  { value: '480', maxHeight: 480 },
  { value: '360', maxHeight: 360 },
];

export function normalizeDownloadVideoQuality(raw?: string | null): DownloadVideoQuality {
  return DOWNLOAD_VIDEO_QUALITY_OPTIONS.some(option => option.value === raw)
    ? (raw as DownloadVideoQuality)
    : 'auto';
}

export function loadSavedDownloadVideoQuality(): DownloadVideoQuality {
  try {
    return normalizeDownloadVideoQuality(localStorage.getItem(DOWNLOAD_VIDEO_QUALITY_STORAGE_KEY));
  } catch {
    return 'auto';
  }
}

export function saveDownloadVideoQuality(quality: DownloadVideoQuality): void {
  try {
    localStorage.setItem(DOWNLOAD_VIDEO_QUALITY_STORAGE_KEY, normalizeDownloadVideoQuality(quality));
  } catch {}
}

/** Max height passed to the Rust downloader; null means "auto / best". */
export function getDownloadVideoMaxHeight(quality: DownloadVideoQuality): number | null {
  return DOWNLOAD_VIDEO_QUALITY_OPTIONS.find(option => option.value === quality)?.maxHeight ?? null;
}

export function canTrackDownloadVideo(
  track: Pick<Track, 'source'> | null | undefined
): boolean {
  return track?.source === 'youtube';
}

export function loadSavedDownloadFormatMode(): DownloadFormatMode {
  try {
    const raw = localStorage.getItem(DOWNLOAD_FORMAT_STORAGE_KEY);
    return raw === 'video' ? 'video' : 'audio';
  } catch {
    return 'audio';
  }
}

export function saveDownloadFormatMode(mode: DownloadFormatMode): void {
  try {
    localStorage.setItem(DOWNLOAD_FORMAT_STORAGE_KEY, mode);
  } catch {}
}

export interface TrackLocalDownloadState {
  hasLocalAudio: boolean;
  hasLocalVideo: boolean;
}

export function getTrackLocalDownloadState(
  track: Track,
  localTracks: Track[]
): TrackLocalDownloadState {
  const nTitle = (track.title || '').trim().toLowerCase();
  const nArtist = (track.artist || '').trim().toLowerCase();

  const matches = localTracks.filter((lt) => {
    if (!lt || lt.source !== 'local') return false;
    if (lt.id === track.id || lt.id === `local_${track.id}`) return true;
    if (track.path_or_url && lt.path_or_url && lt.path_or_url === track.path_or_url) return true;
    if (
      nTitle &&
      (lt.title || '').trim().toLowerCase() === nTitle &&
      (!nArtist || (lt.artist || '').trim().toLowerCase() === nArtist)
    ) {
      return true;
    }
    return false;
  });

  const selfIsVideo = track.source === 'local' && isLocalVideoCandidate(track);
  const hasLocalVideo = selfIsVideo || matches.some((lt) => isLocalVideoCandidate(lt));
  const hasLocalAudio = track.source === 'local' || Boolean(track.is_downloaded) || matches.length > 0;

  return { hasLocalAudio, hasLocalVideo };
}

export function getDefaultAlbumChecklistIds(
  albumTracks: Track[],
  localTracks: Track[],
  mode: DownloadFormatMode
): string[] {
  const clean = deduplicateTracks(albumTracks);
  const result: string[] = [];

  for (const t of clean) {
    if (t.source === 'local') continue;
    const state = getTrackLocalDownloadState(t, localTracks);
    const alreadySatisfied =
      mode === 'video' && canTrackDownloadVideo(t)
        ? state.hasLocalVideo
        : state.hasLocalAudio;
    if (!alreadySatisfied) {
      result.push(t.id);
    }
  }

  return result;
}
