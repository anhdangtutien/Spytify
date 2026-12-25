export interface SampledFrequencyEnergy {
  energy: number;
  bass: number;
  active: boolean;
}

export interface CallRingPulseInput {
  voiceLevel: number;
  musicEnergy: number;
  musicBass: number;
  isSpeaking: boolean;
  isPlaying: boolean;
  isRinging?: boolean;
}

export interface CallRingPulseVisual {
  avatarScale: number;
  ringScale: number;
  ringOpacity: number;
  glowBlurPx: number;
  glowOpacity: number;
  borderWidthPx: number;
  isActive: boolean;
  mode: 'voice' | 'music' | 'ringing' | 'idle';
}

function clamp01(val: number): number {
  if (!Number.isFinite(val)) return 0;
  return Math.min(1, Math.max(0, val));
}

export function sampleFrequencyEnergy(bins: ArrayLike<number>): SampledFrequencyEnergy {
  const len = Math.min(48, bins?.length ?? 0);
  if (len <= 0) {
    return { energy: 0, bass: 0, active: false };
  }

  const bassLen = Math.min(8, len);
  let sum = 0;
  let bassSum = 0;

  for (let i = 0; i < len; i++) {
    const val = Number(bins[i]) || 0;
    sum += val;
    if (i < bassLen) {
      bassSum += val;
    }
  }

  const active = sum > 20;
  if (!active) {
    return { energy: 0, bass: 0, active: false };
  }

  return {
    energy: Math.min(1, sum / len / 160),
    bass: Math.min(1, bassSum / bassLen / 180),
    active: true,
  };
}

export function synthesizeMusicBeat(timeSec: number): { energy: number; bass: number } {
  const safeTime = Number.isFinite(timeSec) ? timeSec : 0;
  const beatPhase = ((safeTime * 2.06) % 1 + 1) % 1;
  const kick = Math.pow(Math.max(0, 1 - beatPhase * 3.4), 2.1);

  const snarePhase = ((safeTime * 2.06 + 0.5) % 1 + 1) % 1;
  const snare = Math.pow(Math.max(0, 1 - snarePhase * 4.0), 2.0);
  const shimmer = Math.sin(safeTime * 12) * 0.12 + 0.12;

  const bass = clamp01(0.22 + kick * 0.72);
  const energy = clamp01(bass * 0.62 + (0.18 + snare * 0.5 + shimmer) * 0.38);

  return { energy, bass };
}

export function computeCallRingPulse(input: CallRingPulseInput): CallRingPulseVisual {
  const voiceLevel = clamp01(input.voiceLevel);
  const musicEnergy = clamp01(input.musicEnergy);
  const musicBass = clamp01(input.musicBass);

  const voiceActive = Boolean(input.isSpeaking) || voiceLevel > 0.08;
  const musicActive = Boolean(input.isPlaying) && (musicEnergy > 0.06 || musicBass > 0.06);
  const isActive = voiceActive || musicActive;

  const mode: CallRingPulseVisual['mode'] = voiceActive
    ? 'voice'
    : musicActive
    ? 'music'
    : input.isRinging
    ? 'ringing'
    : 'idle';

  const voiceSignal = voiceActive ? Math.max(voiceLevel, input.isSpeaking ? 0.52 : 0) : 0;
  const musicSignal = musicActive ? Math.min(1, musicBass * 0.72 + musicEnergy * 0.28) : 0;
  const intensity = Math.min(
    1,
    Math.max(voiceSignal, musicSignal) + Math.min(voiceSignal, musicSignal) * 0.25
  );

  const avatarScale = Number((1 + intensity * 0.055).toFixed(4));
  const ringScale = Number((1.05 + intensity * 0.16).toFixed(4));
  const ringOpacity = isActive
    ? Number(Math.min(0.95, 0.3 + intensity * 0.65).toFixed(3))
    : input.isRinging
    ? 0.38
    : 0;
  const glowBlurPx = Math.round(isActive ? 10 + intensity * 24 : input.isRinging ? 12 : 0);
  const glowOpacity = isActive
    ? Number(Math.min(0.88, 0.22 + intensity * 0.66).toFixed(3))
    : input.isRinging
    ? 0.28
    : 0;
  const borderWidthPx = isActive ? 3 : 2;

  return {
    avatarScale,
    ringScale,
    ringOpacity,
    glowBlurPx,
    glowOpacity,
    borderWidthPx,
    isActive,
    mode,
  };
}
