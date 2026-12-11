import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

interface MockAudioNode {
  kind: string;
  connections: Set<MockAudioNode>;
  connect: ReturnType<typeof vi.fn>;
  disconnect: ReturnType<typeof vi.fn>;
}

function createAudioParam(initial = 0) {
  return {
    value: initial,
    cancelScheduledValues: vi.fn(),
    setValueAtTime: vi.fn(),
    setTargetAtTime: vi.fn(),
  };
}

function createMockNode(kind: string, extra: Record<string, unknown> = {}): MockAudioNode & Record<string, unknown> {
  const connections = new Set<MockAudioNode>();
  const node: MockAudioNode & Record<string, unknown> = {
    kind,
    connections,
    connect: vi.fn((dest: MockAudioNode) => {
      connections.add(dest);
      return dest;
    }),
    disconnect: vi.fn((dest?: MockAudioNode) => {
      if (dest) {
        connections.delete(dest);
      } else {
        connections.clear();
      }
    }),
    ...extra,
  };
  return node;
}

function installMockWebAudio() {
  const createdNodes: Array<MockAudioNode & Record<string, unknown>> = [];
  const createConvolverSpy = vi.fn(() => {
    const n = createMockNode('ConvolverNode', { normalize: false, buffer: null });
    createdNodes.push(n);
    return n;
  });
  const createDynamicsCompressorSpy = vi.fn(() => {
    const n = createMockNode('DynamicsCompressorNode', {
      threshold: createAudioParam(-24),
      knee: createAudioParam(30),
      ratio: createAudioParam(12),
      attack: createAudioParam(0.003),
      release: createAudioParam(0.25),
    });
    createdNodes.push(n);
    return n;
  });
  const createChannelSplitterSpy = vi.fn(() => {
    const n = createMockNode('ChannelSplitterNode');
    createdNodes.push(n);
    return n;
  });

  const destination = createMockNode('AudioDestinationNode');
  const gainNodes: Array<MockAudioNode & Record<string, unknown>> = [];
  const analyserNodes: Array<MockAudioNode & Record<string, unknown>> = [];
  const createMediaElementSourceSpy = vi.fn(() => {
    const n = createMockNode('MediaElementAudioSourceNode');
    createdNodes.push(n);
    return n;
  });

  class MockAudioContext {
    currentTime = 1.0;
    sampleRate = 48000;
    state: AudioContextState = 'running';
    destination = destination;
    resume = vi.fn(async () => {
      this.state = 'running';
    });
    suspend = vi.fn(async () => {
      this.state = 'suspended';
    });
    createGain = vi.fn(() => {
      const n = createMockNode('GainNode', { gain: createAudioParam(1.0) });
      gainNodes.push(n);
      createdNodes.push(n);
      return n;
    });
    createBiquadFilter = vi.fn(() => {
      const n = createMockNode('BiquadFilterNode', {
        type: 'peaking',
        frequency: createAudioParam(1000),
        Q: createAudioParam(1),
        gain: createAudioParam(0),
      });
      createdNodes.push(n);
      return n;
    });
    createAnalyser = vi.fn(() => {
      const n = createMockNode('AnalyserNode', { fftSize: 256, smoothingTimeConstant: 0.8 });
      analyserNodes.push(n);
      createdNodes.push(n);
      return n;
    });
    createDelay = vi.fn(() => {
      const n = createMockNode('DelayNode', { delayTime: createAudioParam(0) });
      createdNodes.push(n);
      return n;
    });
    createChannelSplitter = createChannelSplitterSpy;
    createChannelMerger = vi.fn(() => {
      const n = createMockNode('ChannelMergerNode');
      createdNodes.push(n);
      return n;
    });
    createBuffer = vi.fn((channels: number, length: number, sampleRate: number) => ({
      numberOfChannels: channels,
      length,
      sampleRate,
      getChannelData: () => new Float32Array(length),
    }));
    createMediaElementSource = createMediaElementSourceSpy;
    createConvolver = createConvolverSpy;
    createDynamicsCompressor = createDynamicsCompressorSpy;
  }

  const storage = new Map<string, string>();
  const mockLocalStorage = {
    getItem: (key: string) => storage.get(key) ?? null,
    setItem: (key: string, value: string) => {
      storage.set(key, String(value));
    },
    removeItem: (key: string) => {
      storage.delete(key);
    },
  };

  Object.defineProperty(globalThis, 'window', {
    value: { AudioContext: MockAudioContext },
    configurable: true,
    writable: true,
  });
  Object.defineProperty(globalThis, 'localStorage', {
    value: mockLocalStorage,
    configurable: true,
    writable: true,
  });

  return {
    createdNodes,
    gainNodes,
    analyserNodes,
    destination,
    storage,
    createMediaElementSourceSpy,
    createConvolverSpy,
    createDynamicsCompressorSpy,
    createChannelSplitterSpy,
  };
}

function hasPathToNode(start: MockAudioNode, target: MockAudioNode): boolean {
  const visited = new Set<MockAudioNode>();
  const queue: MockAudioNode[] = [start];
  while (queue.length > 0) {
    const cur = queue.shift()!;
    if (cur === target) return true;
    if (visited.has(cur)) continue;
    visited.add(cur);
    for (const next of cur.connections) {
      if (!visited.has(next)) {
        queue.push(next);
      }
    }
  }
  return false;
}

describe('equalizer dynamic DSP graph bypass', () => {
  const originalWindow = Object.getOwnPropertyDescriptor(globalThis, 'window');
  const originalLocalStorage = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');

  beforeEach(() => {
    vi.resetModules();
  });

  afterEach(() => {
    if (originalWindow) {
      Object.defineProperty(globalThis, 'window', originalWindow);
    } else {
      Reflect.deleteProperty(globalThis, 'window');
    }
    if (originalLocalStorage) {
      Object.defineProperty(globalThis, 'localStorage', originalLocalStorage);
    } else {
      Reflect.deleteProperty(globalThis, 'localStorage');
    }
  });

  it('skips creating heavy Convolver, DynamicsCompressor, Spatial, and VocalCut subgraphs when all effects are OFF', async () => {
    const mock = installMockWebAudio();
    mock.storage.set('spytify_loudness_normalization', 'false');
    const eq = await import('./equalizer');

    expect(eq.initAudioGraph()).toBe(true);
    expect(mock.createConvolverSpy).not.toHaveBeenCalled();
    expect(mock.createDynamicsCompressorSpy).not.toHaveBeenCalled();
    expect(mock.createChannelSplitterSpy).not.toHaveBeenCalled();
  });

  it('dynamically connects and disconnects the reverb convolver when mix toggles between >0 and 0', async () => {
    const mock = installMockWebAudio();
    const eq = await import('./equalizer');

    expect(eq.initAudioGraph()).toBe(true);
    expect(mock.createConvolverSpy).not.toHaveBeenCalled();

    eq.setAudioReverbMix(0.45);
    expect(mock.createConvolverSpy).toHaveBeenCalledTimes(1);
    const convolverNode = mock.createConvolverSpy.mock.results[0].value as MockAudioNode;
    const wetGainConnectedToConvolver = mock.gainNodes.some((g) => g.connections.has(convolverNode));
    expect(wetGainConnectedToConvolver).toBe(true);

    eq.setAudioReverbMix(0);
    const stillConnectedAfterOff = mock.gainNodes.some((g) => g.connections.has(convolverNode));
    expect(stillConnectedAfterOff).toBe(false);
  });

  it('enables Loudness Normalization by default and cleanly disconnects/reconnects when toggled OFF/ON', async () => {
    const mock = installMockWebAudio();
    const eq = await import('./equalizer');

    expect(eq.isLoudnessNormalizationEnabled()).toBe(true);
    expect(eq.initAudioGraph()).toBe(true);
    expect(mock.createDynamicsCompressorSpy).toHaveBeenCalledTimes(1);
    const compressorNode = mock.createDynamicsCompressorSpy.mock.results[0].value as MockAudioNode;
    expect(mock.gainNodes.some((g) => g.connections.has(compressorNode))).toBe(true);

    eq.setLoudnessNormalizationEnabled(false);
    expect(mock.gainNodes.some((g) => g.connections.has(compressorNode))).toBe(false);
    const analyser = mock.analyserNodes[0];
    expect(mock.gainNodes.some((g) => g.connections.has(analyser))).toBe(true);

    eq.setLoudnessNormalizationEnabled(true);
    expect(mock.gainNodes.some((g) => g.connections.has(compressorNode))).toBe(true);
  });

  it('connects and disconnects 3D Spatial and Vocal Cut subgraphs on demand', async () => {
    const mock = installMockWebAudio();
    const eq = await import('./equalizer');

    expect(eq.initAudioGraph()).toBe(true);
    expect(mock.createChannelSplitterSpy).not.toHaveBeenCalled();

    eq.applyEqualizerStateToGraph({
      ...eq.DEFAULT_EQ_STATE,
      enabled: true,
      spatial3D: true,
    });
    expect(mock.createChannelSplitterSpy).toHaveBeenCalledTimes(1);
    const spatialSplitter = mock.createChannelSplitterSpy.mock.results[0].value as MockAudioNode;
    expect(mock.gainNodes.some((g) => g.connections.has(spatialSplitter))).toBe(true);

    eq.applyEqualizerStateToGraph({
      ...eq.DEFAULT_EQ_STATE,
      enabled: true,
      spatial3D: false,
    });
    expect(mock.gainNodes.some((g) => g.connections.has(spatialSplitter))).toBe(false);

    eq.setVocalCutEnabled(true);
    expect(mock.createChannelSplitterSpy).toHaveBeenCalledTimes(2);
    const vocalSplitter = mock.createChannelSplitterSpy.mock.results[1].value as MockAudioNode;
    expect(mock.gainNodes.some((g) => g.connections.has(vocalSplitter))).toBe(true);

    eq.setVocalCutEnabled(false);
    expect(mock.gainNodes.some((g) => g.connections.has(vocalSplitter))).toBe(false);
  });

  it('does not create AudioContext on resumeAudioContextIfCreated and suspends/resumes cleanly when idle', async () => {
    installMockWebAudio();
    const eq = await import('./equalizer');

    // No AudioContext created before playback
    eq.resumeAudioContextIfCreated();
    eq.suspendAudioContextIfIdle();

    // After initAudioGraph(), suspend/resume transitions AudioContext state cleanly
    expect(eq.initAudioGraph()).toBe(true);
    const ctx = eq.getOrCreateAudioContext()!;
    expect(ctx.state).toBe('running');

    eq.suspendAudioContextIfIdle();
    await Promise.resolve();
    expect(ctx.state).toBe('suspended');

    eq.resumeAudioContextIfCreated();
    await Promise.resolve();
    expect(ctx.state).toBe('running');
  });

  it('always preserves a connected dry signal path from MediaElementAudioSourceNode to AudioDestinationNode across every DSP toggle', async () => {
    const mock = installMockWebAudio();
    const eq = await import('./equalizer');

    const fakeAudioEl = { id: 'audio-el-1' } as unknown as HTMLAudioElement;
    eq.attachAudioElementToEqualizer(fakeAudioEl);
    expect(mock.createMediaElementSourceSpy).toHaveBeenCalledTimes(1);
    const sourceNode = mock.createMediaElementSourceSpy.mock.results[0].value as MockAudioNode;
    const preampNode = mock.gainNodes[0];

    expect(hasPathToNode(preampNode, mock.destination)).toBe(true);
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);

    // Toggle non-flat EQ, flat EQ, and disabled EQ
    eq.applyEqualizerStateToGraph({
      ...eq.DEFAULT_EQ_STATE,
      enabled: true,
      gains: [4.5, 2, 0, 0, 0, 0, 0, 0, 0, 3.5],
      bassBoost: 40,
    });
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);

    eq.applyEqualizerStateToGraph({ ...eq.DEFAULT_EQ_STATE, enabled: true });
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);

    eq.applyEqualizerStateToGraph({ ...eq.DEFAULT_EQ_STATE, enabled: false });
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);

    // Toggle 3D Spatial ON -> OFF
    eq.applyEqualizerStateToGraph({ ...eq.DEFAULT_EQ_STATE, enabled: true, spatial3D: true });
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);
    eq.applyEqualizerStateToGraph({ ...eq.DEFAULT_EQ_STATE, enabled: true, spatial3D: false });
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);

    // Toggle Reverb ON -> OFF
    eq.setAudioReverbMix(0.45);
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);
    eq.setAudioReverbMix(0);
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);

    // Toggle Vocal Cut ON -> OFF
    eq.setVocalCutEnabled(true);
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);
    eq.setVocalCutEnabled(false);
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);

    // Toggle Loudness Normalization ON -> OFF
    eq.setLoudnessNormalizationEnabled(true);
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);
    eq.setLoudnessNormalizationEnabled(false);
    expect(hasPathToNode(sourceNode, mock.destination)).toBe(true);
  });
});
