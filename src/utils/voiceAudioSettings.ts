export const DEFAULT_MIC_SENSITIVITY = 14;
export const DEFAULT_NOISE_GATE_HOLD_MS = 280;
export const DEFAULT_NOISE_GATE_HYSTERESIS = 2;

export function clampMicSensitivity(value: number): number {
  if (!Number.isFinite(value)) return DEFAULT_MIC_SENSITIVITY;
  return Math.max(0, Math.min(50, Math.round(value)));
}

/**
 * Computes a normalized 0..100 microphone level from Web Audio time-domain bytes (0..255, center 128).
 * Using RMS time-domain data guarantees identical readings across AudioContext sample rates.
 */
export function computeMicLevelFromTimeDomain(samples: Uint8Array): number {
  if (!samples || samples.length === 0) return 0;
  let sumSquares = 0;
  for (let i = 0; i < samples.length; i++) {
    const centered = (samples[i] - 128) / 128;
    sumSquares += centered * centered;
  }
  const rms = Math.sqrt(sumSquares / samples.length);
  return Math.min(100, Math.max(0, Math.round(rms * 260)));
}

export interface NoiseGateEvaluationParams {
  level: number;
  threshold: number;
  isMuted: boolean;
  nowMs: number;
  lastOpenAtMs: number;
  isCurrentlyOpen: boolean;
  holdMs?: number;
  hysteresis?: number;
}

export interface NoiseGateEvaluationResult {
  isOpen: boolean;
  lastOpenAtMs: number;
  targetGain: number;
}

export function evaluateNoiseGate(params: NoiseGateEvaluationParams): NoiseGateEvaluationResult {
  const {
    level,
    threshold,
    isMuted,
    nowMs,
    lastOpenAtMs,
    isCurrentlyOpen,
    holdMs = DEFAULT_NOISE_GATE_HOLD_MS,
    hysteresis = DEFAULT_NOISE_GATE_HYSTERESIS,
  } = params;

  if (isMuted) {
    return { isOpen: false, lastOpenAtMs, targetGain: 0 };
  }

  if (threshold <= 0) {
    return { isOpen: true, lastOpenAtMs: nowMs, targetGain: 1 };
  }

  if (level >= threshold) {
    return { isOpen: true, lastOpenAtMs: nowMs, targetGain: 1 };
  }

  const closeThreshold = Math.max(0, threshold - hysteresis);
  if (isCurrentlyOpen && (level >= closeThreshold || nowMs - lastOpenAtMs < holdMs)) {
    return { isOpen: true, lastOpenAtMs, targetGain: 1 };
  }

  return { isOpen: false, lastOpenAtMs, targetGain: 0 };
}

export function buildMicConstraints(opts: {
  deviceId?: string;
  noiseSuppression: boolean;
  echoCancellation: boolean;
}): MediaTrackConstraints {
  const trimmedDeviceId = opts.deviceId?.trim();
  return {
    noiseSuppression: opts.noiseSuppression,
    echoCancellation: opts.echoCancellation,
    autoGainControl: true,
    ...(trimmedDeviceId ? { deviceId: { exact: trimmedDeviceId } } : {}),
  };
}

export function buildScreenShareVideoConstraints(opts: {
  resolution: '720p' | '1080p';
  fps: 30 | 60;
  surface?: 'monitor' | 'window';
}): MediaTrackConstraints {
  const constraints: MediaTrackConstraints = {
    frameRate: { ideal: opts.fps, max: opts.fps },
    ...(opts.resolution === '720p'
      ? { width: { ideal: 1280, max: 1280 }, height: { ideal: 720, max: 720 } }
      : { width: { ideal: 1920, max: 1920 }, height: { ideal: 1080, max: 1080 } }),
  };
  if (opts.surface) {
    constraints.displaySurface = opts.surface;
  }
  return constraints;
}
