import { LanguageCode } from '../locales/i18n';

export const EQ_FREQUENCIES = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000] as const;
export const EQ_LABELS = ['32Hz', '64Hz', '125Hz', '250Hz', '500Hz', '1kHz', '2kHz', '4kHz', '8kHz', '16kHz'] as const;

export interface EqualizerPreset {
  id: string;
  name: Record<LanguageCode, string>;
  gains: number[]; // 10 values in dB (-15 to +15)
  preamp?: number;
  bassBoost?: number; // 0 to 100
}

export interface CustomEqualizerPreset {
  id: string;
  name: string;
  gains: number[];
  preamp: number;
  bassBoost: number;
  spatial3D?: boolean;
  createdAt: number;
}

export interface EqualizerState {
  enabled: boolean;
  presetId: string;
  gains: number[];
  preamp: number;
  bassBoost: number;
  spatial3D: boolean;
}

export const EQ_PRESETS: EqualizerPreset[] = [
  {
    id: 'flat',
    name: {
      vi: 'Cân bằng (Flat)',
      'en-US': 'Flat / Default',
      ja: 'フラット',
      'zh-CN': '均衡',
      ko: '플랫 (기본)',
    },
    gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    preamp: 0,
    bassBoost: 0,
  },
  {
    id: 'bass_boost',
    name: {
      vi: 'Siêu trầm (Bass Boost)',
      'en-US': 'Bass Booster',
      ja: '低音ブースト',
      'zh-CN': '低音增强',
      ko: '베이스 부스트',
    },
    gains: [7, 6, 5, 3, 1, 0, 0, 1, 2, 3],
    preamp: -1.5,
    bassBoost: 60,
  },
  {
    id: 'vocal_booster',
    name: {
      vi: 'Tôn giọng ca sĩ (Vocal)',
      'en-US': 'Vocal Booster',
      ja: 'ボーカルブースト',
      'zh-CN': '人声增强',
      ko: '보컬 부스트',
    },
    gains: [-2, -1, 0, 2, 4, 5, 3, 1, 0, -1],
    preamp: 0,
    bassBoost: 0,
  },
  {
    id: 'electronic',
    name: {
      vi: 'Nhạc điện tử (EDM / Dance)',
      'en-US': 'Electronic / Club',
      ja: 'エレクトロニック',
      'zh-CN': '电子舞曲',
      ko: '일렉트로닉',
    },
    gains: [6, 5, 2, 0, -2, 1, 2, 4, 5, 5],
    preamp: -1,
    bassBoost: 45,
  },
  {
    id: 'rock',
    name: {
      vi: 'Rock & Metal (V-Shape)',
      'en-US': 'Rock & Metal',
      ja: 'ロック / メタル',
      'zh-CN': '摇滚金属',
      ko: '록 / 메탈',
    },
    gains: [5, 4, 3, 1, -1, 0, 2, 4, 5, 5],
    preamp: -0.5,
    bassBoost: 30,
  },
  {
    id: 'hiphop',
    name: {
      vi: 'Hip-Hop & R&B',
      'en-US': 'Hip-Hop & Urban',
      ja: 'ヒップホップ',
      'zh-CN': '嘻哈',
      ko: '힙합 & R&B',
    },
    gains: [6, 5, 3, 1, -1, 0, 1, 2, 4, 4],
    preamp: -1,
    bassBoost: 50,
  },
  {
    id: 'treble_booster',
    name: {
      vi: 'Sáng tiếng (Treble Boost)',
      'en-US': 'Treble Booster',
      ja: '高音ブースト',
      'zh-CN': '高音增强',
      ko: '고음 부스트',
    },
    gains: [-1, 0, 0, 0, 1, 2, 4, 6, 8, 9],
    preamp: -0.5,
    bassBoost: 0,
  },
  {
    id: 'acoustic',
    name: {
      vi: 'Acoustic & Jazz',
      'en-US': 'Acoustic & Jazz',
      ja: 'アコースティック',
      'zh-CN': '原声与爵士',
      ko: '어쿠스틱',
    },
    gains: [3, 2, 1, 1, 2, 2, 3, 4, 4, 3],
    preamp: 0,
    bassBoost: 15,
  },
  {
    id: 'cyberpunk',
    name: {
      vi: '⚡ Cyberpunk 2077 Nightcore',
      'en-US': '⚡ Cyberpunk Nightcore',
      ja: '⚡ サイバーパンク',
      'zh-CN': '⚡ 赛博朋克',
      ko: '⚡ 사이버펑크 2077',
    },
    gains: [8, 7, 4, 1, -2, 1, 3, 6, 8, 9],
    preamp: -2,
    bassBoost: 75,
  },
  {
    id: 'custom',
    name: {
      vi: 'Tùy chỉnh riêng (Custom)',
      'en-US': 'Custom Profile',
      ja: 'カスタム',
      'zh-CN': '自定义',
      ko: '사용자 지정',
    },
    gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    preamp: 0,
    bassBoost: 0,
  },
];

const STORAGE_KEY = 'spytify_equalizer_settings_v1';
const CUSTOM_PRESETS_KEY = 'spytify_custom_eq_presets_v1';
const LOUDNESS_NORM_STORAGE_KEY = 'spytify_loudness_normalization';

function readLoudnessNormPref(): boolean {
  try {
    return localStorage.getItem(LOUDNESS_NORM_STORAGE_KEY) !== 'false';
  } catch {
    return true;
  }
}

export function loadCustomPresets(): CustomEqualizerPreset[] {
  try {
    const raw = localStorage.getItem(CUSTOM_PRESETS_KEY);
    if (raw) {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return parsed.filter(p => p && typeof p.id === 'string' && typeof p.name === 'string' && Array.isArray(p.gains));
      }
    }
  } catch {}
  return [];
}

export function saveCustomPreset(name: string, state: EqualizerState): CustomEqualizerPreset {
  const customPresets = loadCustomPresets();
  const id = `custom_${Date.now()}`;
  const newPreset: CustomEqualizerPreset = {
    id,
    name: name.trim() || `Preset ${customPresets.length + 1}`,
    gains: [...state.gains],
    preamp: state.preamp,
    bassBoost: state.bassBoost,
    spatial3D: state.spatial3D,
    createdAt: Date.now(),
  };
  const updated = [newPreset, ...customPresets];
  try {
    localStorage.setItem(CUSTOM_PRESETS_KEY, JSON.stringify(updated));
  } catch {}
  return newPreset;
}

export function deleteCustomPreset(id: string): CustomEqualizerPreset[] {
  const customPresets = loadCustomPresets().filter(p => p.id !== id);
  try {
    localStorage.setItem(CUSTOM_PRESETS_KEY, JSON.stringify(customPresets));
  } catch {}
  return customPresets;
}

export const DEFAULT_EQ_STATE: EqualizerState = {
  enabled: true,
  presetId: 'flat',
  gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  preamp: 0,
  bassBoost: 0,
  spatial3D: false,
};

// Singleton Web Audio Nodes
let audioCtx: AudioContext | null = null;
let preampNode: GainNode | null = null;
let filterNodes: BiquadFilterNode[] = [];
let bassBoostNode: BiquadFilterNode | null = null;
let eqOutNode: GainNode | null = null;
let masterGainNode: GainNode | null = null;
let loudnessCompressorNode: DynamicsCompressorNode | null = null;
let loudnessMakeupNode: GainNode | null = null;
let loudnessNormalizationEnabled = readLoudnessNormPref();
let analyserNode: AnalyserNode | null = null;

// 3D Spatial Audio Engine Nodes (Binaural Haas Crossfeed + Diffuse Atmosphere)
let spatialDryGain: GainNode | null = null;
let spatialWetGain: GainNode | null = null;
let spatialSplitter: ChannelSplitterNode | null = null;
let spatialMerger: ChannelMergerNode | null = null;
let spatialDirectGainL: GainNode | null = null;
let spatialDirectGainR: GainNode | null = null;
let spatialDelayL: DelayNode | null = null;
let spatialDelayR: DelayNode | null = null;
let spatialFilterL: BiquadFilterNode | null = null;
let spatialFilterR: BiquadFilterNode | null = null;
let spatialCrossGainL: GainNode | null = null;
let spatialCrossGainR: GainNode | null = null;
let spatialRoomDelayL: DelayNode | null = null;
let spatialRoomDelayR: DelayNode | null = null;
let spatialRoomFilterL: BiquadFilterNode | null = null;
let spatialRoomFilterR: BiquadFilterNode | null = null;
let spatialRoomGain: GainNode | null = null;

// Real-Time Karaoke Vocal Remover (Center-Channel Phase Subtraction & Bass Retention)
let vocalRemoverDryGain: GainNode | null = null;
let vocalRemoverWetGain: GainNode | null = null;
let vocalRemoverSplitter: ChannelSplitterNode | null = null;
let vocalRemoverMerger: ChannelMergerNode | null = null;
let vocalInverterR: GainNode | null = null;
let vocalDiffL: GainNode | null = null;
let vocalDiffR: GainNode | null = null;
let vocalBassFilter: BiquadFilterNode | null = null;
let vocalOutNode: GainNode | null = null;
let isVocalCutActive = false;

// Algorithmic Stereo Reverb (used by Slowed + Reverb DSP preset)
let reverbConvolver: ConvolverNode | null = null;
let reverbDryGain: GainNode | null = null;
let reverbWetGain: GainNode | null = null;
let reverbSumGain: GainNode | null = null;
let reverbMixAmount = 0;

// Dynamic DSP bypass state (prevents idle FFT/filter CPU burn when effects are OFF)
let isEqChainConnected: boolean | null = null;
let isSpatialConnected: boolean | null = null;
let isReverbConnected: boolean | null = null;
let isVocalCutConnected: boolean | null = null;
let isLoudnessConnected: boolean | null = null;

function safeDisconnect(from: AudioNode | null, to: AudioNode | null): void {
  if (!from || !to) return;
  try {
    from.disconnect(to);
  } catch {}
}

function isEqShapingActive(state: EqualizerState): boolean {
  return (
    state.enabled &&
    (state.gains.some((g) => Math.abs(g) > 0.001) || Math.abs(state.bassBoost) > 0.001)
  );
}

function syncEqChainRouting(active: boolean): void {
  if (!preampNode || !eqOutNode || !bassBoostNode || filterNodes.length === 0) return;
  if (isEqChainConnected === active) return;

  if (active) {
    safeDisconnect(preampNode, eqOutNode);
    preampNode.connect(filterNodes[0]);
    bassBoostNode.connect(eqOutNode);
  } else {
    safeDisconnect(preampNode, filterNodes[0]);
    safeDisconnect(bassBoostNode, eqOutNode);
    preampNode.connect(eqOutNode);
  }
  isEqChainConnected = active;
}

function ensureSpatialNodes(ctx: AudioContext): boolean {
  if (spatialSplitter && spatialMerger && spatialWetGain) return true;
  try {
    spatialSplitter = ctx.createChannelSplitter(2);
    spatialMerger = ctx.createChannelMerger(2);

    spatialDirectGainL = ctx.createGain();
    spatialDirectGainL.gain.value = 0.95;
    spatialDirectGainR = ctx.createGain();
    spatialDirectGainR.gain.value = 0.95;

    spatialDelayL = ctx.createDelay(0.1);
    spatialDelayL.delayTime.value = 0.016;
    spatialDelayR = ctx.createDelay(0.1);
    spatialDelayR.delayTime.value = 0.016;

    spatialFilterL = ctx.createBiquadFilter();
    spatialFilterL.type = 'lowpass';
    spatialFilterL.frequency.value = 2400;

    spatialFilterR = ctx.createBiquadFilter();
    spatialFilterR.type = 'lowpass';
    spatialFilterR.frequency.value = 2400;

    spatialCrossGainL = ctx.createGain();
    spatialCrossGainL.gain.value = -0.38;
    spatialCrossGainR = ctx.createGain();
    spatialCrossGainR.gain.value = -0.38;

    spatialRoomDelayL = ctx.createDelay(0.1);
    spatialRoomDelayL.delayTime.value = 0.024;
    spatialRoomDelayR = ctx.createDelay(0.1);
    spatialRoomDelayR.delayTime.value = 0.038;

    spatialRoomFilterL = ctx.createBiquadFilter();
    spatialRoomFilterL.type = 'highshelf';
    spatialRoomFilterL.frequency.value = 3200;
    spatialRoomFilterL.gain.value = -3.5;

    spatialRoomFilterR = ctx.createBiquadFilter();
    spatialRoomFilterR.type = 'highshelf';
    spatialRoomFilterR.frequency.value = 3200;
    spatialRoomFilterR.gain.value = -3.5;

    spatialRoomGain = ctx.createGain();
    spatialRoomGain.gain.value = 0.22;

    spatialSplitter.connect(spatialDirectGainL, 0);
    spatialDirectGainL.connect(spatialMerger, 0, 0);

    spatialSplitter.connect(spatialDirectGainR, 1);
    spatialDirectGainR.connect(spatialMerger, 0, 1);

    spatialSplitter.connect(spatialFilterL, 0);
    spatialFilterL.connect(spatialDelayL);
    spatialDelayL.connect(spatialCrossGainL);
    spatialCrossGainL.connect(spatialMerger, 0, 1);

    spatialSplitter.connect(spatialFilterR, 1);
    spatialFilterR.connect(spatialDelayR);
    spatialDelayR.connect(spatialCrossGainR);
    spatialCrossGainR.connect(spatialMerger, 0, 0);

    spatialSplitter.connect(spatialRoomFilterL, 0);
    spatialRoomFilterL.connect(spatialRoomDelayL);
    spatialRoomDelayL.connect(spatialRoomGain);
    spatialRoomGain.connect(spatialMerger, 0, 0);

    spatialSplitter.connect(spatialRoomFilterR, 1);
    spatialRoomFilterR.connect(spatialRoomDelayR);
    spatialRoomDelayR.connect(spatialRoomGain);
    spatialRoomGain.connect(spatialMerger, 0, 1);

    if (spatialWetGain) {
      spatialMerger.connect(spatialWetGain);
    }
    return true;
  } catch {
    return false;
  }
}

function syncSpatialRouting(ctx: AudioContext, is3DActive: boolean): void {
  if (!eqOutNode || !masterGainNode || !spatialDryGain || !spatialWetGain) return;
  if (isSpatialConnected === is3DActive) return;

  if (is3DActive) {
    if (!ensureSpatialNodes(ctx) || !spatialSplitter) return;
    eqOutNode.connect(spatialSplitter);
    spatialWetGain.connect(masterGainNode);
  } else {
    safeDisconnect(eqOutNode, spatialSplitter);
    safeDisconnect(spatialWetGain, masterGainNode);
  }
  isSpatialConnected = is3DActive;
}

function syncReverbRouting(ctx: AudioContext, mix: number): void {
  if (!masterGainNode || !reverbSumGain || !reverbWetGain) return;
  const active = mix > 0.001;
  if (isReverbConnected === active) return;

  if (active) {
    if (!reverbConvolver) {
      reverbConvolver = ctx.createConvolver();
      reverbConvolver.normalize = true;
      reverbConvolver.buffer = createSyntheticReverbImpulse(ctx);
      reverbConvolver.connect(reverbWetGain);
    }
    masterGainNode.connect(reverbConvolver);
    reverbWetGain.connect(reverbSumGain);
  } else {
    safeDisconnect(masterGainNode, reverbConvolver);
    safeDisconnect(reverbWetGain, reverbSumGain);
  }
  isReverbConnected = active;
}

function ensureVocalCutNodes(ctx: AudioContext): boolean {
  if (vocalRemoverSplitter && vocalRemoverMerger && vocalRemoverWetGain) return true;
  try {
    vocalRemoverSplitter = ctx.createChannelSplitter(2);
    vocalRemoverMerger = ctx.createChannelMerger(2);

    vocalInverterR = ctx.createGain();
    vocalInverterR.gain.value = -1.0;

    vocalDiffL = ctx.createGain();
    vocalDiffL.gain.value = 0.85;

    vocalDiffR = ctx.createGain();
    vocalDiffR.gain.value = -1.0;

    vocalBassFilter = ctx.createBiquadFilter();
    vocalBassFilter.type = 'lowpass';
    vocalBassFilter.frequency.value = 160;

    vocalRemoverSplitter.connect(vocalDiffL, 0);
    vocalRemoverSplitter.connect(vocalInverterR, 1);
    vocalInverterR.connect(vocalDiffL);

    vocalRemoverSplitter.connect(vocalBassFilter, 0);
    vocalRemoverSplitter.connect(vocalBassFilter, 1);

    vocalDiffL.connect(vocalRemoverMerger, 0, 0);
    vocalBassFilter.connect(vocalRemoverMerger, 0, 0);

    vocalDiffL.connect(vocalDiffR);
    vocalDiffR.connect(vocalRemoverMerger, 0, 1);
    vocalBassFilter.connect(vocalRemoverMerger, 0, 1);

    if (vocalRemoverWetGain) {
      vocalRemoverMerger.connect(vocalRemoverWetGain);
    }
    return true;
  } catch {
    return false;
  }
}

function syncVocalCutRouting(ctx: AudioContext, active: boolean): void {
  if (!reverbSumGain || !vocalOutNode || !vocalRemoverWetGain) return;
  if (isVocalCutConnected === active) return;

  if (active) {
    if (!ensureVocalCutNodes(ctx) || !vocalRemoverSplitter) return;
    reverbSumGain.connect(vocalRemoverSplitter);
    vocalRemoverWetGain.connect(vocalOutNode);
  } else {
    safeDisconnect(reverbSumGain, vocalRemoverSplitter);
    safeDisconnect(vocalRemoverWetGain, vocalOutNode);
  }
  isVocalCutConnected = active;
}

function syncLoudnessRouting(ctx: AudioContext, enabled: boolean): void {
  if (!vocalOutNode || !analyserNode) return;
  if (isLoudnessConnected === enabled) return;

  if (enabled) {
    if (!loudnessCompressorNode || !loudnessMakeupNode) {
      loudnessCompressorNode = ctx.createDynamicsCompressor();
      loudnessMakeupNode = ctx.createGain();
      loudnessCompressorNode.connect(loudnessMakeupNode);
    }
    applyLoudnessNormParameters(ctx, true);
    safeDisconnect(vocalOutNode, analyserNode);
    vocalOutNode.connect(loudnessCompressorNode);
    loudnessMakeupNode.connect(analyserNode);
  } else {
    safeDisconnect(vocalOutNode, loudnessCompressorNode);
    safeDisconnect(loudnessMakeupNode, analyserNode);
    vocalOutNode.connect(analyserNode);
  }
  isLoudnessConnected = enabled;
}

function createSyntheticReverbImpulse(
  ctx: AudioContext,
  durationSec = 2.3,
  decay = 2.5
): AudioBuffer {
  const sampleRate = ctx.sampleRate || 44100;
  const length = Math.max(1, Math.floor(sampleRate * durationSec));
  const impulse = ctx.createBuffer(2, length, sampleRate);
  for (let ch = 0; ch < 2; ch++) {
    const channelData = impulse.getChannelData(ch);
    let lpState = 0;
    for (let i = 0; i < length; i++) {
      const t = i / length;
      // Exponential tail decay with soft initial attack envelope + warm low-pass damping
      const attack = Math.min(1, i / Math.max(1, sampleRate * 0.018));
      const envelope = attack * Math.pow(1 - t, decay);
      const white = Math.random() * 2 - 1;
      lpState = lpState * 0.65 + white * 0.35;
      channelData[i] = lpState * envelope;
    }
  }
  return impulse;
}

const connectedSources = new WeakMap<HTMLAudioElement, MediaElementAudioSourceNode>();

export function getOrCreateAudioContext(): AudioContext | null {
  if (typeof window === 'undefined') return null;
  if (!audioCtx) {
    const AudioContextClass = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!AudioContextClass) return null;
    audioCtx = new AudioContextClass();
  }
  if (audioCtx.state === 'suspended') {
    audioCtx.resume().catch(() => {});
  }
  return audioCtx;
}

export function ensureAudioContextRunning(): void {
  const ctx = getOrCreateAudioContext();
  if (ctx && ctx.state === 'suspended') {
    ctx.resume().catch(() => {});
  }
}

export function resumeAudioContextIfCreated(): void {
  if (audioCtx && audioCtx.state === 'suspended') {
    audioCtx.resume().catch(() => {});
  }
}

export function suspendAudioContextIfIdle(): void {
  if (audioCtx && audioCtx.state === 'running') {
    audioCtx.suspend().catch(() => {});
  }
}

export function initAudioGraph(): boolean {
  const ctx = getOrCreateAudioContext();
  if (!ctx) return false;
  if (
    filterNodes.length === EQ_FREQUENCIES.length &&
    preampNode &&
    eqOutNode &&
    masterGainNode &&
    spatialDryGain &&
    spatialWetGain &&
    reverbSumGain &&
    vocalRemoverDryGain &&
    vocalRemoverWetGain &&
    vocalOutNode &&
    analyserNode
  ) {
    return true;
  }

  try {
    preampNode = ctx.createGain();
    preampNode.gain.value = 1.0;

    filterNodes = EQ_FREQUENCIES.map((freq, index) => {
      const filter = ctx.createBiquadFilter();
      filter.frequency.value = freq;
      if (index === 0) {
        filter.type = 'lowshelf';
      } else if (index === EQ_FREQUENCIES.length - 1) {
        filter.type = 'highshelf';
      } else {
        filter.type = 'peaking';
        filter.Q.value = 1.414;
      }
      filter.gain.value = 0;
      return filter;
    });

    // Bass booster peaking node at 80Hz
    bassBoostNode = ctx.createBiquadFilter();
    bassBoostNode.type = 'lowshelf';
    bassBoostNode.frequency.value = 80;
    bassBoostNode.gain.value = 0;

    eqOutNode = ctx.createGain();
    eqOutNode.gain.value = 1.0;

    // Pre-wire internal filter serial chain (connected into preamp -> eqOut dynamically only when non-flat)
    let previousNode: AudioNode = filterNodes[0];
    for (let i = 1; i < filterNodes.length; i++) {
      previousNode.connect(filterNodes[i]);
      previousNode = filterNodes[i];
    }
    previousNode.connect(bassBoostNode);

    // Dry 3D Spatial & Master anchors (wet 3D nodes are created & connected lazily only when spatial3D is ON)
    spatialDryGain = ctx.createGain();
    spatialDryGain.gain.value = 1.0;

    spatialWetGain = ctx.createGain();
    spatialWetGain.gain.value = 0.0;

    masterGainNode = ctx.createGain();
    masterGainNode.gain.value = 1.0;

    eqOutNode.connect(spatialDryGain);
    spatialDryGain.connect(masterGainNode);

    // Algorithmic Stereo Reverb dry path (ConvolverNode is created & connected lazily only when mix > 0)
    reverbDryGain = ctx.createGain();
    reverbDryGain.gain.value = Math.max(0, 1 - reverbMixAmount * 0.25);

    reverbWetGain = ctx.createGain();
    reverbWetGain.gain.value = reverbMixAmount;

    reverbSumGain = ctx.createGain();
    reverbSumGain.gain.value = 1.0;

    masterGainNode.connect(reverbDryGain);
    reverbDryGain.connect(reverbSumGain);

    // Real-Time Karaoke Vocal Cut dry path (wet subtraction subgraph is created & connected lazily only when active)
    vocalRemoverDryGain = ctx.createGain();
    vocalRemoverDryGain.gain.value = isVocalCutActive ? 0.0 : 1.0;

    vocalRemoverWetGain = ctx.createGain();
    vocalRemoverWetGain.gain.value = isVocalCutActive ? 1.0 : 0.0;

    vocalOutNode = ctx.createGain();
    vocalOutNode.gain.value = 1.0;

    reverbSumGain.connect(vocalRemoverDryGain);
    vocalRemoverDryGain.connect(vocalOutNode);

    // Analyser node for real-time visual response
    analyserNode = ctx.createAnalyser();
    analyserNode.fftSize = 256;
    analyserNode.smoothingTimeConstant = 0.8;
    analyserNode.connect(ctx.destination);

    // Initialize parameters & dynamic DSP routing from saved state
    const saved = loadEqualizerState();
    if (preampNode) {
      const targetDb = saved.enabled ? saved.preamp : 0;
      preampNode.gain.value = Math.pow(10, targetDb / 20);
    }
    filterNodes.forEach((node, i) => {
      node.gain.value = saved.enabled ? (saved.gains[i] ?? 0) : 0;
    });
    if (bassBoostNode) {
      bassBoostNode.gain.value = saved.enabled ? (saved.bassBoost / 100) * 15 : 0;
    }

    const is3DActive = saved.enabled && Boolean(saved.spatial3D);
    if (spatialDryGain && spatialWetGain) {
      spatialDryGain.gain.value = is3DActive ? 0.0 : 1.0;
      spatialWetGain.gain.value = is3DActive ? 1.0 : 0.0;
    }

    isEqChainConnected = null;
    isSpatialConnected = null;
    isReverbConnected = null;
    isVocalCutConnected = null;
    isLoudnessConnected = null;

    syncEqChainRouting(isEqShapingActive(saved));
    syncSpatialRouting(ctx, is3DActive);
    syncReverbRouting(ctx, reverbMixAmount);
    syncVocalCutRouting(ctx, isVocalCutActive);
    syncLoudnessRouting(ctx, loudnessNormalizationEnabled);

    return true;
  } catch (err) {
    console.warn('[Equalizer] Failed to initialize Web Audio graph:', err);
    return false;
  }
}

export function loadEqualizerState(): EqualizerState {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (raw) {
      const parsed = JSON.parse(raw);
      if (parsed && typeof parsed === 'object') {
        const gains = Array.isArray(parsed.gains) && parsed.gains.length === EQ_FREQUENCIES.length
          ? parsed.gains.map((g: unknown) => (typeof g === 'number' && !isNaN(g) ? Math.max(-15, Math.min(15, g)) : 0))
          : [...DEFAULT_EQ_STATE.gains];

        return {
          enabled: typeof parsed.enabled === 'boolean' ? parsed.enabled : DEFAULT_EQ_STATE.enabled,
          presetId: typeof parsed.presetId === 'string' ? parsed.presetId : DEFAULT_EQ_STATE.presetId,
          gains,
          preamp: typeof parsed.preamp === 'number' ? Math.max(-15, Math.min(15, parsed.preamp)) : 0,
          bassBoost: typeof parsed.bassBoost === 'number' ? Math.max(0, Math.min(100, parsed.bassBoost)) : 0,
          spatial3D: typeof parsed.spatial3D === 'boolean' ? parsed.spatial3D : false,
        };
      }
    }
  } catch {}
  return { ...DEFAULT_EQ_STATE };
}

export function saveEqualizerState(state: EqualizerState): void {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
  } catch {}
  applyEqualizerStateToGraph(state);
}

export function attachAudioElementToEqualizer(element: HTMLAudioElement | null | undefined): void {
  if (!element) return;
  if (typeof window !== 'undefined' && (window as any).__TAURI_WEB_SHIM__) return;
  const ctx = getOrCreateAudioContext();
  if (!ctx) return;
  if (ctx.state === 'suspended') {
    ctx.resume().catch(() => {});
  }

  if (!initAudioGraph() || !preampNode) return;

  if (connectedSources.has(element)) {
    return;
  }

  try {
    const sourceNode = ctx.createMediaElementSource(element);
    sourceNode.connect(preampNode);
    connectedSources.set(element, sourceNode);
  } catch (err) {
    // If element was already connected previously by browser, ignore
    console.warn('[Equalizer] attachAudioElementToEqualizer notification:', err);
  }
}

export function applyEqualizerStateToGraph(state: EqualizerState): void {
  const ctx = getOrCreateAudioContext();
  if (!ctx || !initAudioGraph()) return;
  if (ctx.state === 'suspended') {
    ctx.resume().catch(() => {});
  }

  const { enabled, gains, preamp, bassBoost, spatial3D } = state;

  // 1. Preamp Gain (Instant 0ms real-time parameter update)
  if (preampNode) {
    const targetDb = enabled ? preamp : 0;
    const linearGain = Math.pow(10, targetDb / 20);
    preampNode.gain.cancelScheduledValues(ctx.currentTime);
    preampNode.gain.setValueAtTime(linearGain, ctx.currentTime);
    preampNode.gain.value = linearGain;
  }

  // 2. 10 Bands (Instant 0ms real-time parameter update)
  filterNodes.forEach((node, i) => {
    const targetGain = enabled ? (gains[i] ?? 0) : 0;
    node.gain.cancelScheduledValues(ctx.currentTime);
    node.gain.setValueAtTime(targetGain, ctx.currentTime);
    node.gain.value = targetGain;
  });

  // 3. Bass Booster (0 to +15dB at 80Hz, Instant 0ms real-time update)
  if (bassBoostNode) {
    const extraBassDb = enabled ? (bassBoost / 100) * 15 : 0;
    bassBoostNode.gain.cancelScheduledValues(ctx.currentTime);
    bassBoostNode.gain.setValueAtTime(extraBassDb, ctx.currentTime);
    bassBoostNode.gain.value = extraBassDb;
  }

  syncEqChainRouting(isEqShapingActive(state));

  // 4. 3D Spatial Audio Engine (Smooth click-free transition + dynamic graph bypass)
  const is3DActive = enabled && Boolean(spatial3D);
  syncSpatialRouting(ctx, is3DActive);
  if (spatialDryGain && spatialWetGain) {
    const dryTarget = is3DActive ? 0.0 : 1.0;
    const wetTarget = is3DActive ? 1.0 : 0.0;
    spatialDryGain.gain.cancelScheduledValues(ctx.currentTime);
    spatialDryGain.gain.setTargetAtTime(dryTarget, ctx.currentTime, 0.02);
    spatialDryGain.gain.value = dryTarget;
    spatialWetGain.gain.cancelScheduledValues(ctx.currentTime);
    spatialWetGain.gain.setTargetAtTime(wetTarget, ctx.currentTime, 0.02);
    spatialWetGain.gain.value = wetTarget;
  }
}

export function getEqualizerAnalyser(): AnalyserNode | null {
  initAudioGraph();
  return analyserNode;
}

let broadcastMediaStreamDest: MediaStreamAudioDestinationNode | null = null;

/**
 * Returns a live MediaStream containing the complete processed master audio output
 * (including all Equalizer bands, 3D Spatial Audio, and volume settings)
 * ready for real-time WebRTC broadcast to mobile via LiveKit SFU.
 */
export function getOrCreateMasterAudioStream(): MediaStream | null {
  const ctx = getOrCreateAudioContext();
  if (!ctx) return null;
  if (!initAudioGraph() || !masterGainNode) return null;

  if (!broadcastMediaStreamDest) {
    try {
      broadcastMediaStreamDest = ctx.createMediaStreamDestination();
      masterGainNode.connect(broadcastMediaStreamDest);
    } catch (e) {
      console.warn('[Equalizer] Failed to create MediaStreamDestination for broadcast:', e);
      return null;
    }
  }
  return broadcastMediaStreamDest.stream;
}

export function isVocalCutEnabled(): boolean {
  return isVocalCutActive;
}

export function getAudioReverbMix(): number {
  return reverbMixAmount;
}

export function setAudioReverbMix(mix: number): number {
  const clamped = Number.isFinite(mix) ? Math.max(0, Math.min(1, mix)) : 0;
  reverbMixAmount = clamped;
  const ctx = getOrCreateAudioContext();
  if (!ctx) return reverbMixAmount;
  initAudioGraph();
  syncReverbRouting(ctx, clamped);
  if (reverbDryGain && reverbWetGain) {
    if (ctx.state === 'suspended') ctx.resume().catch(() => {});
    const now = ctx.currentTime;
    const dryTarget = Math.max(0, 1 - clamped * 0.25);
    reverbDryGain.gain.cancelScheduledValues(now);
    reverbWetGain.gain.cancelScheduledValues(now);
    reverbDryGain.gain.setTargetAtTime(dryTarget, now, 0.04);
    reverbWetGain.gain.setTargetAtTime(clamped, now, 0.04);
  }
  return reverbMixAmount;
}

export function setVocalCutEnabled(enabled: boolean): boolean {
  isVocalCutActive = enabled;
  const ctx = getOrCreateAudioContext();
  if (!ctx) return false;
  initAudioGraph();
  syncVocalCutRouting(ctx, enabled);
  if (vocalRemoverDryGain && vocalRemoverWetGain) {
    if (ctx.state === 'suspended') ctx.resume().catch(() => {});
    const now = ctx.currentTime;
    vocalRemoverDryGain.gain.cancelScheduledValues(now);
    vocalRemoverWetGain.gain.cancelScheduledValues(now);
    vocalRemoverDryGain.gain.setValueAtTime(enabled ? 0.0 : 1.0, now);
    vocalRemoverWetGain.gain.setValueAtTime(enabled ? 1.0 : 0.0, now);
  }
  return isVocalCutActive;
}

function applyLoudnessNormParameters(ctx: AudioContext, enabled: boolean): void {
  if (!loudnessCompressorNode || !loudnessMakeupNode) return;
  const now = ctx.currentTime;
  loudnessCompressorNode.threshold.setTargetAtTime(enabled ? -18 : 0, now, 0.03);
  loudnessCompressorNode.knee.setTargetAtTime(enabled ? 24 : 0, now, 0.03);
  loudnessCompressorNode.ratio.setTargetAtTime(enabled ? 4 : 1, now, 0.03);
  loudnessCompressorNode.attack.setTargetAtTime(enabled ? 0.008 : 0.003, now, 0.02);
  loudnessCompressorNode.release.setTargetAtTime(0.25, now, 0.02);
  loudnessMakeupNode.gain.setTargetAtTime(enabled ? 1.22 : 1.0, now, 0.04);
}

export function isLoudnessNormalizationEnabled(): boolean {
  return loudnessNormalizationEnabled;
}

export function setLoudnessNormalizationEnabled(enabled: boolean): void {
  loudnessNormalizationEnabled = Boolean(enabled);
  try {
    localStorage.setItem(LOUDNESS_NORM_STORAGE_KEY, loudnessNormalizationEnabled ? 'true' : 'false');
  } catch {}
  const ctx = getOrCreateAudioContext();
  if (!ctx) return;
  if (!initAudioGraph()) return;
  if (ctx.state === 'suspended') {
    ctx.resume().catch(() => {});
  }
  syncLoudnessRouting(ctx, loudnessNormalizationEnabled);
}
