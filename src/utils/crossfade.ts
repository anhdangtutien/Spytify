export type CrossfadeRepeatMode = 'all' | 'one' | 'off';

/**
 * Computes effective crossfade duration clamped for short clips and single-iframe mobile limits.
 */
export function computeEffectiveCrossfadeSecs(
  configuredSecs: number,
  trackDurationSecs: number,
  canDoEarlyOverlap: boolean
): number {
  if (!Number.isFinite(configuredSecs) || configuredSecs <= 0) return 0;
  if (!canDoEarlyOverlap) return 1.2;
  if (Number.isFinite(trackDurationSecs) && trackDurationSecs > 10) {
    return Math.min(configuredSecs, Math.max(1.5, trackDurationSecs * 0.45));
  }
  return configuredSecs;
}

/**
 * Selects which track should prepare/prevalidate for an upcoming crossfade transition.
 */
export function selectCrossfadeCandidate<T>(
  repeatMode: CrossfadeRepeatMode,
  currentTrack: T | null,
  upcomingCandidate: T | null
): T | null {
  return repeatMode === 'one' ? currentTrack : upcomingCandidate;
}

/**
 * Determines whether a Repeat-One transition should launch parallel equal-power crossfade overlap.
 */
export function shouldCrossfadeRepeatOne(
  isManualSkip: boolean,
  repeatMode: CrossfadeRepeatMode,
  isCrossfade: boolean
): boolean {
  return !isManualSkip && repeatMode === 'one' && isCrossfade;
}
