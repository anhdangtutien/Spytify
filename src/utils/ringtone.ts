// Synthesizes a pleasant, looping Discord-style melodic ringtone for incoming Spy Jam calls.
// Uses Web Audio API so zero external MP3/WAV assets or extra network requests are required.

export type RingtoneVariant = 'dm' | 'voice';

let activeCtx: AudioContext | null = null;
let activeTimer: ReturnType<typeof setInterval> | null = null;
let activeVariant: RingtoneVariant | null = null;
let activeNodes: Set<{ osc: OscillatorNode; gain: GainNode }> = new Set();

function ensureAudioContext(): AudioContext | null {
  if (typeof window === 'undefined') return null;
  const AudioCtx = window.AudioContext || (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
  if (!AudioCtx) return null;
  if (!activeCtx || activeCtx.state === 'closed') {
    activeCtx = new AudioCtx();
  }
  if (activeCtx.state === 'suspended') {
    activeCtx.resume().catch(() => {});
  }
  return activeCtx;
}

function playMelodicBurst(variant: RingtoneVariant): void {
  const ctx = ensureAudioContext();
  if (!ctx) return;

  // Gentle major-9th / pentatonic arpeggio patterns (non-harsh, distinct for DM vs Voice)
  const notes =
    variant === 'dm'
      ? [
          { freq: 587.33, offset: 0, dur: 0.14 },    // D5
          { freq: 739.99, offset: 0.12, dur: 0.14 }, // F#5
          { freq: 880.0, offset: 0.24, dur: 0.18 },  // A5
          { freq: 1174.66, offset: 0.42, dur: 0.34 }, // D6
        ]
      : [
          { freq: 523.25, offset: 0, dur: 0.14 },    // C5
          { freq: 659.25, offset: 0.13, dur: 0.14 }, // E5
          { freq: 783.99, offset: 0.26, dur: 0.30 }, // G5
        ];

  const baseTime = ctx.currentTime + 0.02;

  notes.forEach(({ freq, offset, dur }) => {
    try {
      const osc = ctx.createOscillator();
      const subOsc = ctx.createOscillator();
      const gain = ctx.createGain();

      osc.type = 'sine';
      osc.frequency.setValueAtTime(freq, baseTime + offset);

      subOsc.type = 'triangle';
      subOsc.frequency.setValueAtTime(freq * 2, baseTime + offset);

      const subGain = ctx.createGain();
      subGain.gain.setValueAtTime(0.18, baseTime + offset);

      gain.gain.setValueAtTime(0.0001, baseTime + offset);
      gain.gain.exponentialRampToValueAtTime(0.11, baseTime + offset + 0.025);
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

export function startIncomingRingtone(variant: RingtoneVariant = 'dm'): void {
  if (typeof window === 'undefined') return;
  if (activeTimer && activeVariant === variant) {
    // Already ringing with the same variant
    ensureAudioContext();
    return;
  }
  stopIncomingRingtone();
  activeVariant = variant;
  playMelodicBurst(variant);
  activeTimer = setInterval(() => {
    playMelodicBurst(variant);
  }, 2600);
}

export function stopIncomingRingtone(): void {
  if (activeTimer) {
    clearInterval(activeTimer);
    activeTimer = null;
  }
  activeVariant = null;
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
