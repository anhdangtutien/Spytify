import { describe, expect, it } from 'vitest';
import {
  computeEffectiveCrossfadeSecs,
  selectCrossfadeCandidate,
  shouldCrossfadeRepeatOne,
} from './crossfade';
import appSource from '../App.tsx?raw';

describe('Repeat-One crossfade helpers', () => {
  it('computes effective crossfade seconds across disabled, mobile single-iframe, normal, and short tracks', () => {
    expect(computeEffectiveCrossfadeSecs(0, 200, true)).toBe(0);
    expect(computeEffectiveCrossfadeSecs(12, 200, false)).toBe(1.2);
    expect(computeEffectiveCrossfadeSecs(12, 200, true)).toBe(12);
    expect(computeEffectiveCrossfadeSecs(12, 20, true)).toBe(9);
  });

  it('selects currentTrack as crossfade candidate when repeatMode is one', () => {
    const current = { id: 'track_a', title: 'Loop Me' };
    const upcoming = { id: 'track_b', title: 'Next Track' };

    expect(selectCrossfadeCandidate('one', current, upcoming)).toBe(current);
    expect(selectCrossfadeCandidate('all', current, upcoming)).toBe(upcoming);
    expect(selectCrossfadeCandidate('off', current, upcoming)).toBe(upcoming);
  });

  it('distinguishes natural repeat-one crossfade from manual skip', () => {
    expect(shouldCrossfadeRepeatOne(false, 'one', true)).toBe(true);
    expect(shouldCrossfadeRepeatOne(true, 'one', true)).toBe(false);
    expect(shouldCrossfadeRepeatOne(false, 'one', false)).toBe(false);
  });

  it('forwards isCrossfade to playTrackInternal in App.tsx repeat-one handler instead of forcing direct cut', () => {
    const repeatOneBlockMatch = appSource.match(
      /if\s*\(!isManualSkip\s*&&\s*repeatModeRef\.current\s*===\s*'one'\s*&&\s*cur\)\s*\{([\s\S]*?return;[\r\n]+\s*\})/
    );
    expect(repeatOneBlockMatch).not.toBeNull();
    const block = repeatOneBlockMatch![1];
    expect(block).toContain('playTrackInternal(cur, false, isCrossfade)');
    expect(block).not.toContain('playTrackInternal(cur, false, false)');
  });
});
