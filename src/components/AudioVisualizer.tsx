import React, { useEffect, useRef, useState } from 'react';
import { Activity, Radio, Sliders, RotateCcw } from 'lucide-react';
import { LanguageCode, getTranslation } from '../locales/i18n';
import { Track } from '../types';
import { MarqueeText } from './MarqueeText';
import { getReadableAccentColor } from '../utils/trackUtils';
import { getPerformanceProfile, PERFORMANCE_MODE_EVENT } from '../utils/performanceMode';
import {
  EqualizerState,
  loadEqualizerState,
  saveEqualizerState,
  applyEqualizerStateToGraph,
  ensureAudioContextRunning,
} from '../services/equalizer';

type QuickEqBandKey = 'bass' | 'mid' | 'treble';

const QUICK_EQ_BANDS: ReadonlyArray<{
  key: QuickEqBandKey;
  label: string;
  range: string;
  indices: readonly number[];
  hoverClass: string;
}> = [
  { key: 'bass', label: 'BASS', range: '32–125Hz', indices: [0, 1, 2], hoverClass: 'hover:text-emerald-400' },
  { key: 'mid', label: 'MID', range: '250Hz–2kHz', indices: [3, 4, 5, 6], hoverClass: 'hover:text-cyan-400' },
  { key: 'treble', label: 'TREBLE', range: '4–16kHz', indices: [7, 8, 9], hoverClass: 'hover:text-amber-400' },
];

function getBandGroupAvg(gains: number[], indices: readonly number[]): number {
  if (!Array.isArray(gains) || indices.length === 0) return 0;
  const sum = indices.reduce((acc, idx) => acc + (Number(gains[idx]) || 0), 0);
  const rounded = Math.round((sum / indices.length) * 2) / 2;
  return Object.is(rounded, -0) ? 0 : rounded;
}

function formatDbShort(val: number): string {
  const clean = Object.is(val, -0) ? 0 : val;
  if (clean === 0) return '0';
  return clean > 0 ? `+${clean}` : `${clean}`;
}

interface AudioVisualizerProps {
  isPlaying: boolean;
  language?: LanguageCode;
  accentColor?: string;
  source?: string;
  audioElement?: HTMLAudioElement | null;
  currentTime?: number;
  themeMode?: 'dark' | 'light';
  currentTrack?: Track | null;
  isEqualizerActive?: boolean;
  onEqualizerStateChange?: (enabled: boolean) => void;
  onOpenEqualizer?: () => void;
}

const SOURCE_LABELS: Record<string, string> = {
  youtube: 'YT Stream',
  soundcloud: 'SoundCloud',
  audius: 'Audius',
  local: 'Local File',
};

// Global singleton Web Audio Analyser
let sharedAudioCtx: AudioContext | null = null;
let sharedAnalyser: AnalyserNode | null = null;
let connectedElement: HTMLAudioElement | null = null;

function setupAudioAnalyser(_audioEl?: HTMLAudioElement | null): AnalyserNode | null {
  return null; // Keep audio element on direct native pipeline to prevent CORS muting
}

export const AudioVisualizer: React.FC<AudioVisualizerProps> = ({
  isPlaying,
  language = 'vi',
  accentColor = '#ff2a55',
  source,
  audioElement,
  currentTime = 0,
  themeMode = 'dark',
  currentTrack,
  isEqualizerActive,
  onEqualizerStateChange,
  onOpenEqualizer,
}) => {
  const isLight = themeMode === 'light';
  const isVi = language === 'vi';
  const effectiveAccent = getReadableAccentColor(accentColor, themeMode);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const freqDataRef = useRef<Uint8Array | null>(null);
  const popoverRef = useRef<HTMLDivElement | null>(null);
  const [eqState, setEqState] = useState<EqualizerState>(() => loadEqualizerState());
  const [openBand, setOpenBand] = useState<QuickEqBandKey | null>(null);

  useEffect(() => {
    setEqState(loadEqualizerState());
  }, [isEqualizerActive]);

  useEffect(() => {
    if (!openBand) return;
    const onMouseDown = (e: MouseEvent) => {
      if (popoverRef.current && !popoverRef.current.contains(e.target as Node)) {
        setOpenBand(null);
      }
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpenBand(null);
    };
    document.addEventListener('mousedown', onMouseDown);
    window.addEventListener('keydown', onKeyDown);
    return () => {
      document.removeEventListener('mousedown', onMouseDown);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, [openBand]);

  const commitEqState = (next: EqualizerState) => {
    setEqState(next);
    saveEqualizerState(next);
    ensureAudioContextRunning();
    applyEqualizerStateToGraph(next);
    onEqualizerStateChange?.(next.enabled);
  };

  const handleBandButtonClick = (bandKey: QuickEqBandKey) => {
    setEqState(loadEqualizerState());
    setOpenBand(prev => (prev === bandKey ? null : bandKey));
  };

  const handleBandSliderChange = (bandKey: QuickEqBandKey, valueDb: number) => {
    const bandDef = QUICK_EQ_BANDS.find(b => b.key === bandKey);
    if (!bandDef) return;
    const clamped = Math.max(-12, Math.min(12, Math.round(valueDb * 2) / 2));
    const nextGains = [...(eqState.gains.length === 10 ? eqState.gains : [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])];
    for (const idx of bandDef.indices) {
      nextGains[idx] = clamped;
    }
    commitEqState({
      ...eqState,
      enabled: true,
      presetId: 'custom',
      gains: nextGains,
    });
  };

  const handleToggleEqEnabled = () => {
    commitEqState({
      ...eqState,
      enabled: !eqState.enabled,
    });
  };

  const handleResetQuickEq = () => {
    commitEqState({
      ...eqState,
      enabled: false,
      presetId: 'flat',
      gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      bassBoost: 0,
    });
  };
  
  // Smooth energy & amplitude physics for decay and idle breathing
  const energyRef = useRef(0.1);
  const bassRef = useRef(0.1);
  const trebleRef = useRef(0.1);
  const phaseRef = useRef(0);
  const currentTimeRef = useRef(currentTime);
  currentTimeRef.current = currentTime;
  const isPlayingRef = useRef(isPlaying);
  isPlayingRef.current = isPlaying;
  const wakeLoopRef = useRef<(() => void) | null>(null);

  useEffect(() => {
    if (isPlaying) {
      wakeLoopRef.current?.();
    }
  }, [isPlaying]);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const analyser = setupAudioAnalyser(audioElement);
    if (analyser && !freqDataRef.current) {
      freqDataRef.current = new Uint8Array(analyser.frequencyBinCount);
    }

    const CSS_WIDTH = 224;
    const CSS_HEIGHT = 24;

    let animationId = 0;
    let lastTime = performance.now();
    let frameFps = getPerformanceProfile().visualizerFps;
    let frameInterval = frameFps > 0 ? 1000 / frameFps : Number.POSITIVE_INFINITY;
    let isWindowBlurred = typeof document !== 'undefined' ? !document.hasFocus() : false;
    // The low tier keeps drawing at its own FPS floor (45fps); only stop when
    // the window is hidden/minimized or the profile disables the visualizer.
    const isPaused = () =>
      frameFps <= 0 ||
      document.hidden ||
      isWindowBlurred ||
      document.documentElement.classList.contains('app-minimized') ||
      // The MV covers the whole layout (theater/fullscreen): the canvas is
      // invisible behind the video, so stop burning GPU frames on it.
      document.documentElement.classList.contains('video-covers-layout');

    const renderLoop = (now: number) => {
      animationId = 0;
      if (isPaused()) return;
      if (now - lastTime < frameInterval) {
        animationId = requestAnimationFrame(renderLoop);
        return;
      }
      const dt = Math.min((now - lastTime) / 1000, 0.1);
      lastTime = now;

      const dpr = Math.min(typeof window !== 'undefined' ? (window.devicePixelRatio || 1) : 1, 2);
      const targetBufW = Math.round(CSS_WIDTH * dpr);
      const targetBufH = Math.round(CSS_HEIGHT * dpr);
      if (canvas.width !== targetBufW || canvas.height !== targetBufH) {
        canvas.width = targetBufW;
        canvas.height = targetBufH;
      }
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

      const width = CSS_WIDTH;
      const height = CSS_HEIGHT;
      const midY = height / 2;

      ctx.clearRect(0, 0, width, height);

      // Subtle studio oscilloscope horizon line
      ctx.save();
      ctx.strokeStyle = isLight ? 'rgba(31, 36, 45, 0.10)' : 'rgba(255, 255, 255, 0.08)';
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(0, midY);
      ctx.lineTo(width, midY);
      ctx.stroke();
      ctx.restore();

      // ─── Audio Data or Synthesis Sampling ───
      let targetEnergy = 0.08; // Idle breathing baseline
      let targetBass = 0.05;
      let targetTreble = 0.05;

      if (isPlayingRef.current) {
        let hasRealFreq = false;
        if (analyser && freqDataRef.current) {
          analyser.getByteFrequencyData(freqDataRef.current as any);
          let sum = 0;
          let bSum = 0;
          let tSum = 0;
          const len = Math.min(64, freqDataRef.current.length);
          for (let i = 0; i < len; i++) {
            const val = freqDataRef.current[i];
            sum += val;
            if (i < 8) bSum += val;
            if (i > 24) tSum += val;
          }
          if (sum > 20) {
            hasRealFreq = true;
            targetEnergy = Math.min(1.0, (sum / len) / 180);
            targetBass = Math.min(1.0, (bSum / 8) / 190);
            targetTreble = Math.min(1.0, (tSum / (len - 24)) / 160);
          }
        }

        if (!hasRealFreq) {
          // Acoustic rhythm synthesis (124 BPM)
          const timeSecs = currentTimeRef.current > 0 ? currentTimeRef.current : now / 1000;
          const beatPhase = (timeSecs * 2.06) % 1.0;
          const kick = Math.pow(Math.max(0, 1 - beatPhase * 3.5), 2.2);
          const snarePhase = (timeSecs * 2.06 + 0.5) % 1.0;
          const snare = Math.pow(Math.max(0, 1 - snarePhase * 4.0), 2.0);
          const flutter = Math.sin(timeSecs * 14) * 0.2 + 0.2;

          targetBass = 0.25 + kick * 0.65;
          targetTreble = 0.2 + snare * 0.5 + flutter * 0.3;
          targetEnergy = Math.min(1.0, targetBass * 0.6 + targetTreble * 0.4);
        }
      }

      // ─── Smooth Exponential Decay / Ballistics ───
      // When stopping, energy gently decays into the relaxing idle wave (never cuts abruptly)
      const attackSpeed = 0.35;
      const decaySpeed = isPlayingRef.current ? 0.08 : 0.035; // gentle, graceful falloff when stopped

      energyRef.current += (targetEnergy - energyRef.current) * (targetEnergy > energyRef.current ? attackSpeed : decaySpeed);
      bassRef.current += (targetBass - bassRef.current) * (targetBass > bassRef.current ? attackSpeed : decaySpeed);
      trebleRef.current += (targetTreble - trebleRef.current) * (targetTreble > trebleRef.current ? attackSpeed : decaySpeed);

      const speedMult = isPlayingRef.current ? (1.8 + energyRef.current * 2.5) : 0.85;
      phaseRef.current += dt * speedMult;
      const phase = phaseRef.current;
      const amp = energyRef.current * (height * 0.42);

      // ─── Multi-Layer Fluid Waveform Rendering ───
      const points = 72;
      const step = width / (points - 1);

      // Layer 1: Ambient Under-Glow Translucent Area Fill
      const bgGrad = ctx.createLinearGradient(0, isLight ? midY - height * 0.4 : 0, 0, height);
      bgGrad.addColorStop(0, `${effectiveAccent}${isLight ? '16' : '30'}`);
      bgGrad.addColorStop(0.5, `${effectiveAccent}${isLight ? '05' : '12'}`);
      bgGrad.addColorStop(1, `${effectiveAccent}00`);

      ctx.beginPath();
      ctx.moveTo(0, height);

      for (let i = 0; i < points; i++) {
        const x = i * step;
        const normX = i / (points - 1);
        // Window function so ends smoothly taper to zero at edges
        const edgeWindow = Math.sin(normX * Math.PI);

        const w1 = Math.sin(normX * 9.0 - phase * 3.2);
        const w2 = Math.cos(normX * 17.0 + phase * 2.1) * (0.35 + trebleRef.current * 0.45);
        const w3 = Math.sin(normX * 4.0 - phase * 1.5) * (0.5 + bassRef.current * 0.6);

        const yOffset = (w1 * 0.5 + w2 * 0.3 + w3 * 0.4) * amp * edgeWindow;
        const y = midY + yOffset;

        if (i === 0) {
          ctx.lineTo(x, y);
        } else {
          ctx.lineTo(x, y);
        }
      }

      ctx.lineTo(width, height);
      ctx.closePath();
      ctx.fillStyle = bgGrad;
      ctx.fill();

      // Layer 2: Secondary Harmonic Wave (Ghost wave with subtle opacity)
      ctx.save();
      ctx.beginPath();
      ctx.strokeStyle = `${effectiveAccent}${isLight ? '45' : '55'}`;
      ctx.lineWidth = isLight ? 1.0 : 1.2;
      for (let i = 0; i < points; i++) {
        const x = i * step;
        const normX = i / (points - 1);
        const edgeWindow = Math.sin(normX * Math.PI);
        const waveGhost = Math.sin(normX * 13.0 + phase * 2.6) * Math.cos(normX * 5.0 - phase);
        const y = midY + waveGhost * (amp * 0.7) * edgeWindow;
        if (i === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      }
      ctx.stroke();
      ctx.restore();

      // Layer 3: Primary Crest Wave
      ctx.save();
      ctx.shadowColor = isLight ? 'transparent' : effectiveAccent;
      ctx.shadowBlur = isLight ? 0 : (isPlayingRef.current ? 4 : 0);
      ctx.strokeStyle = effectiveAccent;
      ctx.lineWidth = isLight ? 1.85 : 2.0;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';

      ctx.beginPath();
      for (let i = 0; i < points; i++) {
        const x = i * step;
        const normX = i / (points - 1);
        const edgeWindow = Math.sin(normX * Math.PI);

        const w1 = Math.sin(normX * 9.0 - phase * 3.2);
        const w2 = Math.cos(normX * 17.0 + phase * 2.1) * (0.35 + trebleRef.current * 0.45);
        const w3 = Math.sin(normX * 4.0 - phase * 1.5) * (0.5 + bassRef.current * 0.6);

        const yOffset = (w1 * 0.5 + w2 * 0.3 + w3 * 0.4) * amp * edgeWindow;
        const y = midY + yOffset;

        if (i === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      }
      ctx.stroke();
      ctx.restore();

      // Layer 4: Bright Peak Center Accent
      if (isPlayingRef.current && energyRef.current > 0.4) {
        ctx.save();
        ctx.strokeStyle = isLight ? effectiveAccent : '#ffffff';
        ctx.lineWidth = isLight ? 1.1 : 1.0;
        ctx.beginPath();
        for (let i = Math.floor(points * 0.3); i <= Math.floor(points * 0.7); i++) {
          const x = i * step;
          const normX = i / (points - 1);
          const edgeWindow = Math.sin(normX * Math.PI);
          const w1 = Math.sin(normX * 9.0 - phase * 3.2);
          const w2 = Math.cos(normX * 17.0 + phase * 2.1) * (0.35 + trebleRef.current * 0.45);
          const y = midY + (w1 * 0.5 + w2 * 0.3) * amp * edgeWindow;
          if (i === Math.floor(points * 0.3)) ctx.moveTo(x, y);
          else ctx.lineTo(x, y);
        }
        ctx.stroke();
        ctx.restore();
      }

      if (isPlayingRef.current || energyRef.current > 0.085) {
        animationId = requestAnimationFrame(renderLoop);
      }
    };

    const startLoop = () => {
      if (animationId || isPaused()) return;
      lastTime = performance.now() - frameInterval;
      animationId = requestAnimationFrame(renderLoop);
    };

    const handlePerformanceModeChange = () => {
      frameFps = getPerformanceProfile().visualizerFps;
      frameInterval = frameFps > 0 ? 1000 / frameFps : Number.POSITIVE_INFINITY;
      handleVisibilityChange();
    };

    const handleVisibilityChange = () => {
      if (isPaused()) {
        if (animationId) {
          cancelAnimationFrame(animationId);
          animationId = 0;
        }
      } else {
        startLoop();
      }
    };

    const handleBlur = () => {
      isWindowBlurred = true;
      handleVisibilityChange();
    };

    const handleFocus = () => {
      isWindowBlurred = false;
      handleVisibilityChange();
    };

    let classObserver: MutationObserver | null = null;
    if (typeof MutationObserver !== 'undefined') {
      classObserver = new MutationObserver(handleVisibilityChange);
      classObserver.observe(document.documentElement, {
        attributes: true,
        attributeFilter: ['class'],
      });
    }

    wakeLoopRef.current = startLoop;
    startLoop();
    document.addEventListener('visibilitychange', handleVisibilityChange);
    window.addEventListener('blur', handleBlur);
    window.addEventListener('focus', handleFocus);
    window.addEventListener(PERFORMANCE_MODE_EVENT, handlePerformanceModeChange);

    return () => {
      if (animationId) cancelAnimationFrame(animationId);
      classObserver?.disconnect();
      document.removeEventListener('visibilitychange', handleVisibilityChange);
      window.removeEventListener('blur', handleBlur);
      window.removeEventListener('focus', handleFocus);
      window.removeEventListener(PERFORMANCE_MODE_EVENT, handlePerformanceModeChange);
      wakeLoopRef.current = null;
      canvas.width = 0;
      canvas.height = 0;
    };
  }, [effectiveAccent, audioElement, isLight]);

  const sourceLabel = source ? SOURCE_LABELS[source] || source.toUpperCase() : '—';

  return (
    <div className={`relative z-20 w-full rounded-xl px-4 py-2 flex items-center justify-between mb-3.5 select-none shadow-sm backdrop-blur transition-colors ${
      isLight 
        ? 'bg-[#f4f2ec]/95 border border-[#d8d3c8] shadow-sm' 
        : 'bg-[#09090d] border border-[#161622]'
    }`}>
      <div className="flex items-center gap-3 min-w-0 flex-1 overflow-hidden pr-3">
        <div 
          className="w-7 h-7 rounded-lg flex items-center justify-center border transition-all shrink-0"
          style={{
            backgroundColor: `${effectiveAccent}1a`,
            borderColor: `${effectiveAccent}3d`,
            color: effectiveAccent,
            boxShadow: isPlaying ? `0 0 10px ${effectiveAccent}30` : undefined,
          }}
        >
          <Activity className={`w-3.5 h-3.5 ${isPlaying ? 'animate-pulse' : ''}`} />
        </div>
        <div className="flex items-center gap-2 min-w-0 overflow-hidden">
          <span className={`text-xs font-bold tracking-tight shrink-0 ${isLight ? 'text-[#0f172a]' : 'text-white'}`}>
            {isPlaying ? getTranslation(language, 'visualizer.playing') : getTranslation(language, 'visualizer.idle')}
          </span>
          {currentTrack && (
            <div className="flex items-center gap-1.5 min-w-0 flex-1 overflow-hidden">
              <span className="text-[10px] text-[#555] font-mono shrink-0">•</span>
              <div className="min-w-0 flex-1 max-w-[240px] sm:max-w-[380px] md:max-w-[480px]">
                <MarqueeText
                  text={currentTrack.title}
                  className={`text-xs font-semibold ${isLight ? 'text-[#0f172a]' : 'text-zinc-200'}`}
                />
              </div>
              <span className="text-[11px] text-[#777] truncate shrink-0 hidden sm:inline">
                — {currentTrack.artist}
              </span>
            </div>
          )}
          <span className={`text-[10px] font-mono px-1.5 py-0.2 rounded border shrink-0 ${
            isLight 
              ? 'bg-[#e5e1d8] text-[#434a56] border-[#d8d3c8]' 
              : 'bg-[#13131c] text-zinc-400 border-white/10'
          }`}>
            {sourceLabel}
          </span>
        </div>
      </div>

      <div ref={popoverRef} className="relative flex items-center gap-2.5 shrink-0 pl-2">
        <div className="hidden sm:flex items-center gap-1 pr-1 shrink-0">
          {QUICK_EQ_BANDS.map(band => {
            const avgDb = getBandGroupAvg(eqState.gains, band.indices);
            const hasActiveBoost = eqState.enabled && avgDb !== 0;
            const isBandOpen = openBand === band.key;
            return (
              <button
                key={band.key}
                type="button"
                onClick={() => handleBandButtonClick(band.key)}
                title={isVi ? `Nhấn để chỉnh nhanh ${band.label} (${band.range})` : `Quick adjust ${band.label} (${band.range})`}
                className={`px-1.5 py-0.5 rounded-md border text-[9px] font-mono font-bold tracking-wider uppercase transition-colors cursor-pointer flex items-center gap-1 ${
                  isBandOpen || hasActiveBoost
                    ? isLight
                      ? 'text-slate-900 bg-slate-200 border-slate-300'
                      : 'text-white bg-white/[0.08] border-white/15'
                    : isLight
                    ? `text-[#64748b] border-transparent hover:bg-slate-100 ${band.hoverClass}`
                    : `text-[#71717a] border-transparent hover:bg-white/[0.05] ${band.hoverClass}`
                }`}
              >
                <span>{band.label}</span>
                {hasActiveBoost && (
                  <span className="text-[8px] font-semibold opacity-90 tabular-nums">
                    {formatDbShort(avgDb)}
                  </span>
                )}
              </button>
            );
          })}
        </div>

        <div
          className={`relative rounded-lg px-2 py-0.5 border overflow-hidden shrink-0 flex items-center justify-center transition-colors ${
            isLight
              ? 'bg-[#e9e5dc] border-[#cdc7ba] shadow-[inset_0_1px_2px_rgba(31,36,45,0.08)]'
              : 'bg-[#14141e] border-white/[0.12] shadow-[inset_0_1px_4px_rgba(0,0,0,0.7)]'
          }`}
        >
          <canvas ref={canvasRef} width={224} height={24} className="block w-[224px] h-[24px] shrink-0" />
        </div>

        {openBand !== null && (
          <div
            className={`absolute right-0 top-full mt-2 z-50 w-[290px] rounded-2xl border p-3.5 shadow-2xl backdrop-blur-xl ${
              isLight
                ? 'bg-white/95 border-slate-200 text-slate-900'
                : 'bg-[#111116]/95 border-white/[0.1] text-white'
            }`}
          >
            <div className="flex items-center justify-between gap-2 mb-3">
              <div className="flex items-center gap-2 min-w-0">
                <span className="text-xs font-semibold tracking-tight">Quick EQ</span>
                <button
                  type="button"
                  onClick={handleToggleEqEnabled}
                  className={`px-2 py-0.5 rounded-full text-[10px] font-semibold border cursor-pointer transition-colors ${
                    eqState.enabled
                      ? isLight
                        ? 'bg-slate-900 text-white border-slate-900'
                        : 'bg-white text-black border-white'
                      : isLight
                      ? 'bg-slate-100 text-slate-500 border-slate-200 hover:bg-slate-200'
                      : 'bg-white/[0.05] text-zinc-400 border-white/[0.08] hover:text-white'
                  }`}
                >
                  {eqState.enabled ? (isVi ? 'Bật' : 'On') : (isVi ? 'Tắt' : 'Off')}
                </button>
              </div>

              <div className="flex items-center gap-1 shrink-0">
                <button
                  type="button"
                  onClick={handleResetQuickEq}
                  title={isVi ? 'Đặt lại về mặc định (0 dB)' : 'Reset to flat (0 dB)'}
                  className={`w-7 h-7 rounded-lg border flex items-center justify-center cursor-pointer transition-colors ${
                    isLight
                      ? 'bg-slate-50 border-slate-200 text-slate-600 hover:bg-slate-100'
                      : 'bg-white/[0.04] border-white/[0.08] text-zinc-400 hover:text-white hover:bg-white/[0.09]'
                  }`}
                >
                  <RotateCcw className="w-3.5 h-3.5" />
                </button>
                {onOpenEqualizer && (
                  <button
                    type="button"
                    onClick={() => {
                      setOpenBand(null);
                      onOpenEqualizer();
                    }}
                    className={`h-7 px-2 rounded-lg border text-[11px] font-medium flex items-center gap-1 cursor-pointer transition-colors ${
                      isLight
                        ? 'bg-slate-50 border-slate-200 text-slate-700 hover:bg-slate-100'
                        : 'bg-white/[0.04] border-white/[0.08] text-zinc-300 hover:text-white hover:bg-white/[0.09]'
                    }`}
                    title={isVi ? 'Mở Equalizer 10 dải đầy đủ' : 'Open full 10-band Equalizer'}
                  >
                    <Sliders className="w-3 h-3" />
                    <span>{isVi ? 'EQ 10 dải' : '10-Band'}</span>
                  </button>
                )}
              </div>
            </div>

            <div className="space-y-2.5">
              {QUICK_EQ_BANDS.map(band => {
                const avgDb = getBandGroupAvg(eqState.gains, band.indices);
                const isFocused = openBand === band.key;
                return (
                  <div
                    key={band.key}
                    className={`rounded-xl px-2.5 py-2 border transition-colors ${
                      isFocused
                        ? isLight
                          ? 'bg-slate-100/90 border-slate-300'
                          : 'bg-white/[0.06] border-white/[0.14]'
                        : isLight
                        ? 'bg-slate-50/70 border-slate-200/70'
                        : 'bg-white/[0.02] border-white/[0.06]'
                    }`}
                  >
                    <div className="flex items-center justify-between text-[11px] mb-1">
                      <div className="flex items-center gap-1.5">
                        <span className="font-mono font-bold tracking-wider">{band.label}</span>
                        <span className={`text-[10px] ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                          {band.range}
                        </span>
                      </div>
                      <span className="font-mono font-semibold text-[11px] tabular-nums">
                        {formatDbShort(avgDb)} dB
                      </span>
                    </div>
                    <input
                      type="range"
                      min={-12}
                      max={12}
                      step={0.5}
                      value={avgDb}
                      onChange={(e) => handleBandSliderChange(band.key, Number(e.target.value))}
                      style={{ accentColor: effectiveAccent }}
                      className="w-full h-1.5 cursor-pointer accent-current"
                    />
                  </div>
                );
              })}
            </div>
          </div>
        )}
      </div>
    </div>
  );
};
