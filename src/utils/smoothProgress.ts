import { CSSProperties, useLayoutEffect, useRef } from 'react';

export interface SmoothProgressSnapshot {
  trackId: string | null;
  time: number;
  wallMs: number;
  smoothMs: number | null;
}

export interface SmoothProgressInput {
  trackId: string | null;
  displayTime: number;
  duration: number;
  isPlaying: boolean;
  isDragging?: boolean;
  isLive?: boolean;
  nowMs: number;
  prev: SmoothProgressSnapshot | null;
}

export interface SmoothProgressComputation {
  ratio: number;
  percent: number;
  smoothMs: number | null;
  nextSnapshot: SmoothProgressSnapshot;
}

/**
 * Computes normalized progress ratio plus a linear GPU transition duration between
 * discrete playback ticks (e.g. 1Hz React state updates) while snapping immediately
 * on seeks, track changes, pauses, or drags.
 */
export function computeSmoothProgressTransition(
  input: SmoothProgressInput
): SmoothProgressComputation {
  const {
    trackId,
    displayTime,
    duration,
    isPlaying,
    isDragging = false,
    isLive = false,
    nowMs,
    prev,
  } = input;

  const safeDuration = Number.isFinite(duration) && duration > 0 ? duration : 0;
  const safeTime = Number.isFinite(displayTime) && displayTime > 0 ? displayTime : 0;
  const ratio = isLive
    ? 1
    : safeDuration > 0
      ? Math.min(1, Math.max(0, safeTime / safeDuration))
      : 0;
  const percent = ratio * 100;

  if (!isPlaying || isDragging || isLive || safeDuration <= 0 || !prev || prev.trackId !== trackId) {
    return {
      ratio,
      percent,
      smoothMs: null,
      nextSnapshot: {
        trackId,
        time: safeTime,
        wallMs: nowMs,
        smoothMs: null,
      },
    };
  }

  const delta = safeTime - prev.time;
  if (delta === 0) {
    return {
      ratio,
      percent,
      smoothMs: prev.smoothMs,
      nextSnapshot: prev,
    };
  }

  if (delta > 0 && delta <= 2.5) {
    const wallDt = Math.max(0, nowMs - prev.wallMs);
    const expectedMs = delta * 1000;
    const baseMs =
      wallDt >= 120 && wallDt <= Math.max(1600, expectedMs * 1.6) ? wallDt : expectedMs;
    const smoothMs = Math.round(Math.min(1500, Math.max(180, baseMs * 1.05)));

    return {
      ratio,
      percent,
      smoothMs,
      nextSnapshot: {
        trackId,
        time: safeTime,
        wallMs: nowMs,
        smoothMs,
      },
    };
  }

  return {
    ratio,
    percent,
    smoothMs: null,
    nextSnapshot: {
      trackId,
      time: safeTime,
      wallMs: nowMs,
      smoothMs: null,
    },
  };
}

export interface UseSmoothProgressOptions {
  trackId: string | null;
  displayTime: number;
  duration: number;
  isPlaying: boolean;
  isDragging?: boolean;
  isLive?: boolean;
}

export interface SmoothProgressResult {
  ratio: number;
  percent: number;
  smoothMs: number | null;
  fillStyle: CSSProperties;
}

export function useSmoothProgress({
  trackId,
  displayTime,
  duration,
  isPlaying,
  isDragging = false,
  isLive = false,
}: UseSmoothProgressOptions): SmoothProgressResult {
  const prevRef = useRef<SmoothProgressSnapshot | null>(null);
  const nowMs = typeof performance !== 'undefined' ? performance.now() : Date.now();

  const computed = computeSmoothProgressTransition({
    trackId,
    displayTime,
    duration,
    isPlaying,
    isDragging,
    isLive,
    nowMs,
    prev: prevRef.current,
  });

  useLayoutEffect(() => {
    prevRef.current = computed.nextSnapshot;
  });

  const fillStyle: CSSProperties = {
    width: '100%',
    transform: `scaleX(${computed.ratio})`,
    transformOrigin: 'left center',
    transition: computed.smoothMs ? `transform ${computed.smoothMs}ms linear` : 'none',
    willChange: computed.smoothMs ? 'transform' : undefined,
  };

  return {
    ratio: computed.ratio,
    percent: computed.percent,
    smoothMs: computed.smoothMs,
    fillStyle,
  };
}
