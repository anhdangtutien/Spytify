import { CSSProperties, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { getPerformanceProfile, PERFORMANCE_MODE_EVENT } from './performanceMode';

export const TIMELINE_TARGET_FPS = 24;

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
  targetFps?: number;
  nowMs: number;
  prev: SmoothProgressSnapshot | null;
}

export interface SmoothProgressComputation {
  ratio: number;
  percent: number;
  smoothMs: number | null;
  steps: number | null;
  timingFunction: string | null;
  nextSnapshot: SmoothProgressSnapshot;
}

/**
 * Computes normalized progress ratio plus a stepped GPU transition (capped at 24fps)
 * between discrete playback ticks while snapping immediately on seeks, track changes,
 * pauses, or drags.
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
    targetFps = TIMELINE_TARGET_FPS,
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
      steps: null,
      timingFunction: null,
      nextSnapshot: {
        trackId,
        time: safeTime,
        wallMs: nowMs,
        smoothMs: null,
      },
    };
  }

  const buildSteppedResult = (smoothMs: number | null, nextSnapshot: SmoothProgressSnapshot) => {
    const safeFps = Number.isFinite(targetFps) && targetFps > 0 ? targetFps : TIMELINE_TARGET_FPS;
    const steps =
      smoothMs !== null ? Math.max(2, Math.round((smoothMs / 1000) * safeFps)) : null;
    const timingFunction = steps !== null ? `steps(${steps}, end)` : null;
    return {
      ratio,
      percent,
      smoothMs,
      steps,
      timingFunction,
      nextSnapshot,
    };
  };

  const delta = safeTime - prev.time;
  if (delta === 0) {
    return buildSteppedResult(prev.smoothMs, prev);
  }

  if (delta > 0 && delta <= 2.5) {
    const wallDt = Math.max(0, nowMs - prev.wallMs);
    const expectedMs = delta * 1000;
    const baseMs =
      wallDt >= 120 && wallDt <= Math.max(1600, expectedMs * 1.6) ? wallDt : expectedMs;
    const smoothMs = Math.round(Math.min(1500, Math.max(180, baseMs * 1.05)));

    return buildSteppedResult(smoothMs, {
      trackId,
      time: safeTime,
      wallMs: nowMs,
      smoothMs,
    });
  }

  return {
    ratio,
    percent,
    smoothMs: null,
    steps: null,
    timingFunction: null,
    nextSnapshot: {
      trackId,
      time: safeTime,
      wallMs: nowMs,
      smoothMs: null,
    },
  };
}

function readIsActiveDisplay(): boolean {
  if (typeof document === 'undefined') return true;
  if (document.hidden) return false;
  if (typeof document.hasFocus === 'function' && !document.hasFocus()) return false;
  const cls = document.documentElement?.classList;
  if (cls && cls.contains('app-minimized')) {
    return false;
  }
  return true;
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
  steps: number | null;
  timingFunction: string | null;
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
  const [isActiveDisplay, setIsActiveDisplay] = useState<boolean>(readIsActiveDisplay);
  const [targetFps, setTargetFps] = useState<number>(() => getPerformanceProfile().timelineFps);

  useEffect(() => {
    if (typeof window === 'undefined' || typeof document === 'undefined') return;
    const sync = () => {
      setIsActiveDisplay(readIsActiveDisplay());
      setTargetFps(getPerformanceProfile().timelineFps);
    };
    sync();

    let classObserver: MutationObserver | null = null;
    if (typeof MutationObserver !== 'undefined' && document.documentElement) {
      classObserver = new MutationObserver(sync);
      classObserver.observe(document.documentElement, {
        attributes: true,
        attributeFilter: ['class'],
      });
    }

    document.addEventListener('visibilitychange', sync);
    window.addEventListener('blur', sync);
    window.addEventListener('focus', sync);
    window.addEventListener(PERFORMANCE_MODE_EVENT, sync);
    return () => {
      classObserver?.disconnect();
      document.removeEventListener('visibilitychange', sync);
      window.removeEventListener('blur', sync);
      window.removeEventListener('focus', sync);
      window.removeEventListener(PERFORMANCE_MODE_EVENT, sync);
    };
  }, []);

  const nowMs = typeof performance !== 'undefined' ? performance.now() : Date.now();

  const computed = computeSmoothProgressTransition({
    trackId,
    displayTime,
    duration,
    isPlaying,
    isDragging,
    isLive,
    targetFps,
    nowMs,
    prev: prevRef.current,
  });

  useLayoutEffect(() => {
    prevRef.current = computed.nextSnapshot;
  });

  const effectiveSmoothMs = isActiveDisplay ? computed.smoothMs : null;
  const effectiveSteps = isActiveDisplay ? computed.steps : null;
  const effectiveTiming = isActiveDisplay ? computed.timingFunction : null;

  const fillStyle: CSSProperties = {
    width: '100%',
    transform: `scaleX(${computed.ratio})`,
    transformOrigin: 'left center',
    transition:
      effectiveSmoothMs && effectiveTiming
        ? `transform ${effectiveSmoothMs}ms ${effectiveTiming}`
        : 'none',
    willChange: effectiveSmoothMs ? 'transform' : undefined,
  };

  return {
    ratio: computed.ratio,
    percent: computed.percent,
    smoothMs: effectiveSmoothMs,
    steps: effectiveSteps,
    timingFunction: effectiveTiming,
    fillStyle,
  };
}
