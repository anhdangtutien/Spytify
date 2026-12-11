import { describe, expect, it } from 'vitest';
import {
  TIMELINE_TARGET_FPS,
  computeSmoothProgressTransition,
  SmoothProgressSnapshot,
} from './smoothProgress';

describe('computeSmoothProgressTransition', () => {
  const basePrev: SmoothProgressSnapshot = {
    trackId: 'track-1',
    time: 10,
    wallMs: 5000,
    smoothMs: 1050,
  };

  it('interpolates at capped 24fps steps on normal 1Hz playback ticks', () => {
    expect(TIMELINE_TARGET_FPS).toBe(24);

    const res = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 11,
      duration: 200,
      isPlaying: true,
      nowMs: 6000,
      prev: basePrev,
    });

    expect(res.ratio).toBeCloseTo(11 / 200, 6);
    expect(res.percent).toBeCloseTo(5.5, 6);
    expect(res.smoothMs).toBe(1050);
    expect(res.steps).toBe(25);
    expect(res.timingFunction).toBe('steps(25, end)');
  });

  it('adapts transition duration and step count for slowed, sped-up, and 4Hz karaoke ticks', () => {
    // 0.8x slowed: 1s track progression over 1250ms wall time
    const slowed = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 11,
      duration: 200,
      isPlaying: true,
      nowMs: 6250,
      prev: basePrev,
    });
    expect(slowed.smoothMs).toBe(1313);
    expect(slowed.steps).toBe(32);

    // 1.5x nightcore: 1s track progression over 667ms wall time
    const nightcore = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 11,
      duration: 200,
      isPlaying: true,
      nowMs: 5667,
      prev: basePrev,
    });
    expect(nightcore.smoothMs).toBe(700);
    expect(nightcore.steps).toBe(17);

    // 4Hz karaoke mode: +0.25s over 250ms wall time
    const karaoke = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 10.25,
      duration: 200,
      isPlaying: true,
      nowMs: 5250,
      prev: basePrev,
    });
    expect(karaoke.smoothMs).toBe(263);
    expect(karaoke.steps).toBe(6);
  });

  it('preserves active transition and previous snapshot on unrelated mid-second re-renders', () => {
    const res = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 10,
      duration: 200,
      isPlaying: true,
      nowMs: 5400,
      prev: basePrev,
    });

    expect(res.smoothMs).toBe(1050);
    expect(res.steps).toBe(25);
    expect(res.timingFunction).toBe('steps(25, end)');
    expect(res.nextSnapshot).toBe(basePrev);
  });

  it('snaps instantaneously on forward seek, backward seek, track switch, pause, and drag', () => {
    const seekForward = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 40,
      duration: 200,
      isPlaying: true,
      nowMs: 5200,
      prev: basePrev,
    });
    expect(seekForward.smoothMs).toBeNull();
    expect(seekForward.steps).toBeNull();

    const seekBackward = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 5,
      duration: 200,
      isPlaying: true,
      nowMs: 5200,
      prev: basePrev,
    });
    expect(seekBackward.smoothMs).toBeNull();
    expect(seekBackward.steps).toBeNull();

    const trackSwitch = computeSmoothProgressTransition({
      trackId: 'track-2',
      displayTime: 11,
      duration: 200,
      isPlaying: true,
      nowMs: 6000,
      prev: basePrev,
    });
    expect(trackSwitch.smoothMs).toBeNull();
    expect(trackSwitch.steps).toBeNull();

    const paused = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 11,
      duration: 200,
      isPlaying: false,
      nowMs: 6000,
      prev: basePrev,
    });
    expect(paused.smoothMs).toBeNull();
    expect(paused.steps).toBeNull();

    const dragging = computeSmoothProgressTransition({
      trackId: 'track-1',
      displayTime: 11,
      duration: 200,
      isPlaying: true,
      isDragging: true,
      nowMs: 6000,
      prev: basePrev,
    });
    expect(dragging.smoothMs).toBeNull();
    expect(dragging.steps).toBeNull();
  });
});
