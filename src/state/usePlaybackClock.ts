import { useSyncExternalStore } from 'react';
import { getPlaybackClock, subscribePlaybackClock } from './playbackClock';

/** Subscribes a component to the playback position (updates ~1Hz or faster in karaoke). */
export function usePlaybackClock(): number {
  return useSyncExternalStore(subscribePlaybackClock, getPlaybackClock, getPlaybackClock);
}