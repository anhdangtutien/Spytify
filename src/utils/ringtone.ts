// Synthesizes a pleasant, looping Discord-style melodic ringtone for incoming & outgoing Spy Jam calls.
// Uses Web Audio API so zero external MP3/WAV assets or extra network requests are required.

export type RingtoneVariant = 'dm' | 'voice' | 'outgoing';

let activeCtx: AudioContext | null = null;
let activeTimer: ReturnType<typeof setInterval> | null = null;
let activeVariant: RingtoneVariant | null = null;
let activeOwner: string | null = null;
let activeNodes: Set<{ osc: OscillatorNode; gain: GainNode }> = new Set();
let unlockAttached = false;

function getAudioContextConstructor(): typeof AudioContext | undefined {
  if (typeof window === 'undefined') return undefined;
  return (
    window.AudioContext ||
    (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext
  );
}

function attachUnlockListeners(): void {
  if (typeof window === 'undefined' || unlockAttached) return;
  unlockAttached = true;
  const unlock = () => {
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
  // Gentle major-9th / pentatonic arpeggio for incoming, soft dual-frequency tone for outgoing ringback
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

export function startIncomingRingtone(variant: RingtoneVariant = 'dm', owner = 'default'): void {
  if (typeof window === 'undefined') return;
  if (activeTimer && activeVariant === variant && activeOwner === owner) {
    ensureAudioContext()?.resume().catch(() => {});
    return;
  }
  stopIncomingRingtone();
  activeVariant = variant;
  activeOwner = owner;
  const intervalMs = variant === 'outgoing' ? 3000 : 2600;
  activeTimer = setInterval(() => {
    playMelodicBurst(variant, owner);
  }, intervalMs);
  playMelodicBurst(variant, owner);
}

export function stopIncomingRingtone(owner?: string): void {
  if (owner && activeOwner !== null && activeOwner !== owner) {
    return;
  }
  if (activeTimer) {
    clearInterval(activeTimer);
    activeTimer = null;
  }
  activeVariant = null;
  activeOwner = null;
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
