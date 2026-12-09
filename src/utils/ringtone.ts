// Plays Spytify's bundled custom call ringtone MP3 for incoming & outgoing Spy Jam calls,
// falling back to synthesized Web Audio chimes if HTMLAudioElement playback is unavailable.
import callRingtoneUrl from '../assets/call-ringtone.mp3';

export const CALL_RINGTONE_URL = callRingtoneUrl;

export type RingtoneVariant = 'dm' | 'voice' | 'outgoing';

let activeAudio: HTMLAudioElement | null = null;
let isRinging = false;
let activeCtx: AudioContext | null = null;
let activeTimer: ReturnType<typeof setInterval> | null = null;
let activeVariant: RingtoneVariant | null = null;
let activeOwner: string | null = null;
const activeNodes: Set<{ osc: OscillatorNode; gain: GainNode }> = new Set();
let unlockAttached = false;

function getVolumeForVariant(variant: RingtoneVariant): number {
  return variant === 'outgoing' ? 0.55 : 0.85;
}

function getAudioContextConstructor(): typeof AudioContext | undefined {
  if (typeof window === 'undefined') return undefined;
  return (
    window.AudioContext ||
    (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext
  );
}

function ensureRingtoneAudio(): HTMLAudioElement | null {
  if (typeof Audio === 'undefined') return null;
  if (!activeAudio) {
    activeAudio = new Audio(callRingtoneUrl);
    activeAudio.loop = true;
    activeAudio.preload = 'auto';
  }
  return activeAudio;
}

function attachUnlockListeners(): void {
  if (typeof window === 'undefined' || unlockAttached || typeof window.addEventListener !== 'function') {
    return;
  }
  unlockAttached = true;
  const unlock = () => {
    if (isRinging && activeAudio && activeAudio.paused) {
      activeAudio.play().catch(() => {});
    }
    const AudioCtx = getAudioContextConstructor();
    if (!AudioCtx) return;
    if (!activeCtx || activeCtx.state === 'closed') {
      activeCtx = new AudioCtx();
    }
    if (activeCtx.state === 'suspended') {
      activeCtx.resume().catch(() => {});
    }
  };
  window.addEventListener('pointerdown', unlock, { passive: true, capture: true });
  window.addEventListener('keydown', unlock, { passive: true, capture: true });
}

if (typeof window !== 'undefined') {
  attachUnlockListeners();
}

function ensureAudioContext(): AudioContext | null {
  attachUnlockListeners();
  const AudioCtx = getAudioContextConstructor();
  if (!AudioCtx) return null;
  if (!activeCtx || activeCtx.state === 'closed') {
    activeCtx = new AudioCtx();
  }
  return activeCtx;
}

function scheduleBurstNotes(ctx: AudioContext, variant: RingtoneVariant): void {
  // Fallback synthesized chime if the MP3 audio element fails to decode
  const notes =
    variant === 'outgoing'
      ? [
          { freq: 440.0, offset: 0, dur: 0.85, peak: 0.12, subRatio: 480 / 440, subGainVal: 0.85, subWave: 'sine' as OscillatorType },
        ]
      : variant === 'dm'
      ? [
          { freq: 587.33, offset: 0, dur: 0.14, peak: 0.24, subRatio: 2, subGainVal: 0.2, subWave: 'triangle' as OscillatorType },
          { freq: 739.99, offset: 0.12, dur: 0.14, peak: 0.24, subRatio: 2, subGainVal: 0.2, subWave: 'triangle' as OscillatorType },
          { freq: 880.0, offset: 0.24, dur: 0.18, peak: 0.24, subRatio: 2, subGainVal: 0.2, subWave: 'triangle' as OscillatorType },
          { freq: 1174.66, offset: 0.42, dur: 0.34, peak: 0.24, subRatio: 2, subGainVal: 0.2, subWave: 'triangle' as OscillatorType },
        ]
      : [
          { freq: 523.25, offset: 0, dur: 0.14, peak: 0.22, subRatio: 2, subGainVal: 0.2, subWave: 'triangle' as OscillatorType },
          { freq: 659.25, offset: 0.13, dur: 0.14, peak: 0.22, subRatio: 2, subGainVal: 0.2, subWave: 'triangle' as OscillatorType },
          { freq: 783.99, offset: 0.26, dur: 0.3, peak: 0.22, subRatio: 2, subGainVal: 0.2, subWave: 'triangle' as OscillatorType },
        ];

  const baseTime = ctx.currentTime + 0.02;

  notes.forEach(({ freq, offset, dur, peak, subRatio, subGainVal, subWave }) => {
    try {
      const osc = ctx.createOscillator();
      const subOsc = ctx.createOscillator();
      const gain = ctx.createGain();

      osc.type = 'sine';
      osc.frequency.setValueAtTime(freq, baseTime + offset);

      subOsc.type = subWave;
      subOsc.frequency.setValueAtTime(freq * subRatio, baseTime + offset);

      const subGain = ctx.createGain();
      subGain.gain.setValueAtTime(subGainVal, baseTime + offset);

      gain.gain.setValueAtTime(0.0001, baseTime + offset);
      gain.gain.exponentialRampToValueAtTime(peak, baseTime + offset + 0.03);
      gain.gain.exponentialRampToValueAtTime(0.0001, baseTime + offset + dur);

      osc.connect(gain);
      subOsc.connect(subGain);
      subGain.connect(gain);
      gain.connect(ctx.destination);

      const entry = { osc, gain };
      const subEntry = { osc: subOsc, gain: subGain };
      activeNodes.add(entry);
      activeNodes.add(subEntry);

      osc.onended = () => {
        activeNodes.delete(entry);
        try {
          osc.disconnect();
          gain.disconnect();
        } catch {}
      };
      subOsc.onended = () => {
        activeNodes.delete(subEntry);
        try {
          subOsc.disconnect();
          subGain.disconnect();
        } catch {}
      };

      osc.start(baseTime + offset);
      subOsc.start(baseTime + offset);
      osc.stop(baseTime + offset + dur + 0.04);
      subOsc.stop(baseTime + offset + dur + 0.04);
    } catch {}
  });
}

function playMelodicBurst(variant: RingtoneVariant, owner: string): void {
  const ctx = ensureAudioContext();
  if (!ctx) return;

  if (ctx.state === 'suspended') {
    ctx
      .resume()
      .then(() => {
        if (activeTimer && activeVariant === variant && activeOwner === owner && ctx.state === 'running') {
          scheduleBurstNotes(ctx, variant);
        }
      })
      .catch(() => {});
    return;
  }

  scheduleBurstNotes(ctx, variant);
}

function startSynthFallback(variant: RingtoneVariant, owner: string): void {
  if (activeTimer) return;
  const intervalMs = variant === 'outgoing' ? 3000 : 2600;
  activeTimer = setInterval(() => {
    playMelodicBurst(variant, owner);
  }, intervalMs);
  playMelodicBurst(variant, owner);
}

export function startIncomingRingtone(variant: RingtoneVariant = 'dm', owner = 'default'): void {
  if (typeof window === 'undefined') return;
  attachUnlockListeners();

  if (isRinging && activeVariant === variant && activeOwner === owner) {
    if (activeAudio && activeAudio.paused) {
      activeAudio.play().catch(() => {});
    }
    if (activeTimer) {
      ensureAudioContext()?.resume().catch(() => {});
    }
    return;
  }

  stopIncomingRingtone();
  isRinging = true;
  activeVariant = variant;
  activeOwner = owner;

  const audio = ensureRingtoneAudio();
  if (audio) {
    audio.loop = true;
    audio.volume = getVolumeForVariant(variant);
    try {
      audio.currentTime = 0;
    } catch {}

    const playPromise = audio.play();
    if (playPromise && typeof playPromise.catch === 'function') {
      playPromise.catch((err: unknown) => {
        if (!isRinging || activeVariant !== variant || activeOwner !== owner) return;
        const errName = (err as { name?: string } | null)?.name;
        if (errName === 'NotAllowedError') {
          // Wait for pointerdown/keydown unlock listener while keeping isRinging = true
          return;
        }
        startSynthFallback(variant, owner);
      });
    }
    return;
  }

  startSynthFallback(variant, owner);
}

export function stopIncomingRingtone(owner?: string): void {
  if (owner && activeOwner !== null && activeOwner !== owner) {
    return;
  }
  isRinging = false;
  activeVariant = null;
  activeOwner = null;

  if (activeAudio) {
    try {
      activeAudio.pause();
      activeAudio.currentTime = 0;
    } catch {}
  }

  if (activeTimer) {
    clearInterval(activeTimer);
    activeTimer = null;
  }

  activeNodes.forEach(({ osc, gain }) => {
    try {
      gain.gain.setValueAtTime(0.0001, activeCtx?.currentTime || 0);
      osc.stop();
      osc.disconnect();
      gain.disconnect();
    } catch {}
  });
  activeNodes.clear();
}
