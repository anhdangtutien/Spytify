/**
 * Playback clock — a tiny external store for the current playback position.
 *
 * Keeping the 1Hz position outside React state means the whole App tree no
 * longer re-renders every second while a track plays: only the components that
 * actually display the time (PlayerBar, Karaoke, mini player, visualizer, ...)
 * subscribe through `usePlaybackClock`.
 */
type PlaybackClockListener = (seconds: number) => void;

let playbackSeconds = 0;
const listeners = new Set<PlaybackClockListener>();

export function getPlaybackClock(): number {
  return playbackSeconds;
}

export function setPlaybackClock(nextSeconds: number): void {
  const safe = Number.isFinite(nextSeconds) && nextSeconds >= 0 ? nextSeconds : 0;
  if (safe === playbackSeconds) return;
  playbackSeconds = safe;
  listeners.forEach(listener => {
    try {
      listener(safe);
    } catch {}
  });
}

export function subscribePlaybackClock(listener: PlaybackClockListener): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}