import { Track } from '../types';
import { deduplicateTracks, isLocalVideoCandidate } from './trackUtils';

export type DownloadFormatMode = 'audio' | 'video';

export const DOWNLOAD_FORMAT_STORAGE_KEY = 'spytify_download_format_mode';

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
