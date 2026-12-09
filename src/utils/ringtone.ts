// Plays Spytify's bundled custom call ringtone MP3 for incoming & outgoing Spy Jam calls,
// using gesture-primed HTMLAudioElement, Web Audio MP3 AudioBuffer fallback, and ref-counted owners.
import callRingtoneUrl from '../assets/call-ringtone.mp3';

export const CALL_RINGTONE_URL = callRingtoneUrl;

export type RingtoneVariant = 'dm' | 'voice' | 'outgoing';

let activeAudio: HTMLAudioElement | null = null;
let isRinging = false;
let activeCtx: AudioContext | null = null;
let activeTimer: ReturnType<typeof setInterval> | null = null;
let activeVariant: RingtoneVariant | null = null;
let activeBufferSource: AudioBufferSourceNode | null = null;
let activeBufferGain: GainNode | null = null;
let decodedRingtoneBuffer: AudioBuffer | null = null;
let decodingRingtonePromise: Promise<AudioBuffer | null> | null = null;
const activeOwners: Map<string, RingtoneVariant> = new Map();
const activeNodes: Set<{ osc: OscillatorNode; gain: GainNode }> = new Set();
let unlockAttached = false;
let audioPrimed = false;

function getVolumeForVariant(variant: RingtoneVariant): number {
  return variant === 'outgoing' ? 0.55 : 0.85;
}

function getEffectiveVariant(): RingtoneVariant {
  const vals = Array.from(activeOwners.values());
  if (vals.includes('dm')) return 'dm';
  if (vals.includes('voice')) return 'voice';
  return vals[0] || activeVariant || 'dm';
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

async function decodeRingtoneBuffer(ctx: AudioContext): Promise<AudioBuffer | null> {
  if (decodedRingtoneBuffer) return decodedRingtoneBuffer;
  if (typeof fetch !== 'function' || typeof ctx.decodeAudioData !== 'function') return null;
  if (!decodingRingtonePromise) {
    decodingRingtonePromise = fetch(callRingtoneUrl)
      .then(res => (res.ok ? res.arrayBuffer() : null))
      .then(buf => (buf ? ctx.decodeAudioData(buf.slice(0)) : null))
      .then(decoded => {
        if (decoded) decodedRingtoneBuffer = decoded;
        return decoded;
      })
      .catch(() => null);
  }
  return decodingRingtonePromise;
}

function stopBufferPlayback(): void {
  if (activeBufferSource) {
    try {
      activeBufferSource.stop();
      activeBufferSource.disconnect();
    } catch {}
    activeBufferSource = null;
  }
  if (activeBufferGain) {
    try {
      activeBufferGain.disconnect();
    } catch {}
    activeBufferGain = null;
  }
}

async function startBufferMp3Playback(variant: RingtoneVariant): Promise<boolean> {
  const ctx = ensureAudioContext();
  if (!ctx) return false;
  if (ctx.state === 'suspended') {
    try {
      await ctx.resume();
    } catch {}
  }
  if (ctx.state !== 'running') return false;
  const buffer = await decodeRingtoneBuffer(ctx);
  if (!buffer || !isRinging) return false;

  stopBufferPlayback();
  try {
    const source = ctx.createBufferSource();
    source.buffer = buffer;
    source.loop = true;
    const gain = ctx.createGain();
    gain.gain.value = getVolumeForVariant(variant);
    source.connect(gain);
    gain.connect(ctx.destination);
    source.start(0);
    activeBufferSource = source;
    activeBufferGain = gain;
    return true;
  } catch {
    return false;
  }
}

function stopAllPlayback(): void {
  isRinging = false;
  activeVariant = null;

  if (activeAudio) {
    try {
      activeAudio.pause();
      activeAudio.currentTime = 0;
      activeAudio.muted = false;
    } catch {}
  }

  stopBufferPlayback();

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

function attachUnlockListeners(): void {
  if (typeof window === 'undefined' || unlockAttached || typeof window.addEventListener !== 'function') {
    return;
  }
  unlockAttached = true;
  const unlock = () => {
    const AudioCtx = getAudioContextConstructor();
    if (AudioCtx) {
      if (!activeCtx || activeCtx.state === 'closed') {
        activeCtx = new AudioCtx();
      }
      if (activeCtx.state === 'suspended') {
        activeCtx.resume().catch(() => {});
      }
    }

    if (isRinging) {
      if (activeAudio && activeAudio.paused) {
        activeAudio.muted = false;
        activeAudio.play().catch(() => {});
      }
      return;
    }

    // Pre-prime the shared Audio element silently on first user gesture so future
    // incoming calls (arriving asynchronously via Realtime without user gesture) can play!
    if (!audioPrimed) {
      audioPrimed = true;
      const audio = ensureRingtoneAudio();
      if (audio && audio.paused) {
        const prevMuted = audio.muted;
        audio.muted = true;
        try {
          const p = audio.play();
          if (p && typeof p.then === 'function') {
            p.then(() => {
              if (!isRinging) {
                try {
                  audio.pause();
                  audio.currentTime = 0;
                } catch {}
              }
              audio.muted = prevMuted;
            }).catch(() => {
              audio.muted = prevMuted;
              audioPrimed = false;
            });
          } else {
            audio.muted = prevMuted;
          }
        } catch {
          audio.muted = prevMuted;
          audioPrimed = false;
        }
      }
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
        if (activeTimer && activeOwners.has(owner) && ctx.state === 'running') {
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

  const alreadyOwned = activeOwners.has(owner);
  activeOwners.set(owner, variant);
  const effectiveVariant = getEffectiveVariant();

  if (isRinging) {
    activeVariant = effectiveVariant;
    if (activeAudio) {
      activeAudio.muted = false;
      activeAudio.volume = getVolumeForVariant(effectiveVariant);
      if (activeAudio.paused && !activeBufferSource && !alreadyOwned) {
        activeAudio.play().catch(() => {});
      }
    }
    if (activeBufferGain) {
      activeBufferGain.gain.value = getVolumeForVariant(effectiveVariant);
    }
    if (activeTimer) {
      ensureAudioContext()?.resume().catch(() => {});
    }
    return;
  }

  stopAllPlayback();
  isRinging = true;
  activeVariant = effectiveVariant;

  const audio = ensureRingtoneAudio();
  if (audio) {
    audio.muted = false;
    audio.loop = true;
    audio.volume = getVolumeForVariant(effectiveVariant);
    try {
      audio.currentTime = 0;
    } catch {}

    const playPromise = audio.play();
    if (playPromise && typeof playPromise.catch === 'function') {
      playPromise.catch(async (err: unknown) => {
        if (!isRinging || !activeOwners.has(owner)) return;
        const playedMp3Buffer = await startBufferMp3Playback(effectiveVariant);
        if (playedMp3Buffer) return;
        const errName = (err as { name?: string } | null)?.name;
        if (errName === 'NotAllowedError') {
          // Wait for pointerdown/keydown unlock listener while keeping isRinging = true
          return;
        }
        startSynthFallback(effectiveVariant, owner);
      });
    }
    return;
  }

  startSynthFallback(effectiveVariant, owner);
}

export function stopIncomingRingtone(owner?: string): void {
  if (owner) {
    if (!activeOwners.has(owner)) {
      return;
    }
    activeOwners.delete(owner);
    if (activeOwners.size > 0) {
      const remainingVariant = getEffectiveVariant();
      activeVariant = remainingVariant;
      if (activeAudio) {
        activeAudio.volume = getVolumeForVariant(remainingVariant);
      }
      if (activeBufferGain) {
        activeBufferGain.gain.value = getVolumeForVariant(remainingVariant);
      }
      return;
    }
  } else {
    activeOwners.clear();
  }

  stopAllPlayback();
}
