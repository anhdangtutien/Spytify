import { invoke } from '@tauri-apps/api/core';
import { RELATED_TRACK_INDICATORS } from '../utils/trackUtils';

/**
 * Smart DJ related-track scoring in the Rust core.
 * Returns the ordered candidate list, or null so callers can fall back to the
 * existing JS pipeline (web build, invoke failure, tests).
 */
export async function scoreRelatedTracksNative(params: {
  target: any;
  candidates: any[];
  userTracks: any[];
  allowLong: boolean;
  recommendModeMix: boolean;
}): Promise<any[] | null> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return null;
  try {
    const ordered = await invoke<any[]>('score_related_tracks', {
      target: params.target,
      candidates: params.candidates,
      userTracks: params.userTracks,
      nonMusicTitle: RELATED_TRACK_INDICATORS.nonMusicTitle,
      nonMusicArtist: RELATED_TRACK_INDICATORS.nonMusicArtist,
      conditionalNonMusic: RELATED_TRACK_INDICATORS.conditionalNonMusic,
      musicSignal: RELATED_TRACK_INDICATORS.musicSignal,
      longForm: RELATED_TRACK_INDICATORS.longForm,
      discoveryToken: RELATED_TRACK_INDICATORS.discoveryToken,
      allowLong: params.allowLong,
      recommendModeMix: params.recommendModeMix,
    });
    return Array.isArray(ordered) ? ordered : null;
  } catch {
    return null;
  }
}