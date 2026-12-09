import React, { useState, useEffect, useRef } from 'react';
import {
  X,
  RotateCcw,
  Check,
  Trash2,
  ChevronLeft,
  ChevronRight,
} from 'lucide-react';
import {
  EQ_FREQUENCIES,
  EQ_LABELS,
  EQ_PRESETS,
  EqualizerState,
  CustomEqualizerPreset,
  loadEqualizerState,
  saveEqualizerState,
  applyEqualizerStateToGraph,
  loadCustomPresets,
  saveCustomPreset,
  deleteCustomPreset,
} from '../services/equalizer';
import { LanguageCode } from '../locales/i18n';
import { Track } from '../types';
import { getReadableAccentColor } from '../utils/trackUtils';

interface EqualizerModalProps {
  isOpen: boolean;
  onClose: () => void;
  currentTrack?: Track | null;
  accentColor?: string;
  themeMode?: 'dark' | 'light';
  language?: LanguageCode;
  crossfadeDuration?: number;
  onUpdateCrossfadeDuration?: (durationSecs: number) => void;
  showVisualizer?: boolean;
  onToggleVisualizer?: () => void;
  sleepTimerMinutes?: number | null;
  sleepTimerRemainingSecs?: number | null;
  onSetSleepTimer?: (minutes: number | null) => void;
  playbackRate?: number;
  onUpdatePlaybackRate?: (rate: number) => void;
  audioFxPreset?: 'normal' | 'nightcore' | 'slowed';
  onUpdateAudioFxPreset?: (preset: 'normal' | 'nightcore' | 'slowed') => void;
}

export const EqualizerModal: React.FC<EqualizerModalProps> = ({
  isOpen,
  onClose,
  currentTrack,
  accentColor = '#ff2a55',
  themeMode = 'dark',
  language = 'vi',
  crossfadeDuration = 0,
  onUpdateCrossfadeDuration,
  showVisualizer = false,
  onToggleVisualizer,
  sleepTimerMinutes = null,
  sleepTimerRemainingSecs = null,
  onSetSleepTimer,
  playbackRate = 1.0,
  onUpdatePlaybackRate,
  audioFxPreset = 'normal',
  onUpdateAudioFxPreset,
}) => {
  const isLight = themeMode === 'light';
  const effectiveAccent = getReadableAccentColor(accentColor, themeMode);
  const [eqState, setEqState] = useState<EqualizerState>(() => loadEqualizerState());
  const [customPresets, setCustomPresets] = useState<CustomEqualizerPreset[]>(() => loadCustomPresets());
  const [isSavingPreset, setIsSavingPreset] = useState(false);
  const [newPresetName, setNewPresetName] = useState('');
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const saveTimeoutRef = useRef<number | null>(null);
  const draggingBandRef = useRef<number | null>(null);

  const presetsScrollRef = useRef<HTMLDivElement | null>(null);
  const isMouseDownRef = useRef(false);
  const startXRef = useRef(0);
  const scrollLeftRef = useRef(0);

  const scrollPresets = (direction: 'left' | 'right') => {
    if (presetsScrollRef.current) {
      presetsScrollRef.current.scrollBy({
        left: direction === 'left' ? -160 : 160,
        behavior: 'smooth',
      });
    }
  };

  useEffect(() => {
    if (isOpen) {
      const current = loadEqualizerState();
      setEqState(current);
      setCustomPresets(loadCustomPresets());
      applyEqualizerStateToGraph(current);
    }
  }, [isOpen]);

  useEffect(() => {
    return () => {
      if (saveTimeoutRef.current) clearTimeout(saveTimeoutRef.current);
    };
  }, []);

  // Draw crisp studio frequency response curve without heavy glow slop
  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const rect = canvas.getBoundingClientRect();
    const width = Math.max(240, Math.round(rect.width || 640));
    const height = Math.max(96, Math.round(rect.height || 116));
    const dpr = Math.min(Math.max(typeof window !== 'undefined' ? (window.devicePixelRatio || 1) : 2, 2), 3);
    const targetBufW = Math.round(width * dpr);
    const targetBufH = Math.round(height * dpr);
    if (canvas.width !== targetBufW || canvas.height !== targetBufH) {
      canvas.width = targetBufW;
      canvas.height = targetBufH;
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, width, height);

    // Subtle +7.5dB / -7.5dB horizontal guides
    ctx.strokeStyle = isLight ? 'rgba(15, 23, 42, 0.06)' : 'rgba(255, 255, 255, 0.05)';
    ctx.lineWidth = 1;
    [height * 0.25, height * 0.75].forEach(y => {
      ctx.beginPath();
      ctx.moveTo(0, y);
      ctx.lineTo(width, y);
      ctx.stroke();
    });

    // Center 0 dB dashed guide
    const zeroY = height / 2;
    ctx.beginPath();
    ctx.strokeStyle = isLight ? 'rgba(15, 23, 42, 0.16)' : 'rgba(255, 255, 255, 0.14)';
    ctx.setLineDash([4, 4]);
    ctx.moveTo(0, zeroY);
    ctx.lineTo(width, zeroY);
    ctx.stroke();
    ctx.setLineDash([]);

    const points: { x: number; y: number }[] = [];
    const numBands = EQ_FREQUENCIES.length;
    const paddingX = 28;
    const availableWidth = width - paddingX * 2;
    const stepX = availableWidth / (numBands - 1);

    for (let i = 0; i < numBands; i++) {
      const gain = eqState.enabled ? eqState.gains[i] : 0;
      const normalized = -gain / 15;
      const y = zeroY + normalized * (zeroY - 14);
      const x = paddingX + i * stepX;
      points.push({ x, y });
    }

    if (points.length === 0) return;

    // Soft under-curve fill
    const gradient = ctx.createLinearGradient(0, 0, 0, height);
    if (eqState.enabled) {
      gradient.addColorStop(0, `${effectiveAccent}30`);
      gradient.addColorStop(0.65, `${effectiveAccent}0d`);
      gradient.addColorStop(1, 'rgba(0, 0, 0, 0)');
    } else {
      gradient.addColorStop(0, 'rgba(148, 163, 184, 0.12)');
      gradient.addColorStop(1, 'rgba(0, 0, 0, 0)');
    }

    ctx.beginPath();
    ctx.moveTo(points[0].x, points[0].y);
    for (let i = 0; i < points.length - 1; i++) {
      const p0 = points[i];
      const p1 = points[i + 1];
      const cpx = (p0.x + p1.x) / 2;
      ctx.bezierCurveTo(cpx, p0.y, cpx, p1.y, p1.x, p1.y);
    }
    ctx.lineTo(points[points.length - 1].x, height);
    ctx.lineTo(points[0].x, height);
    ctx.closePath();
    ctx.fillStyle = gradient;
    ctx.fill();

    // Clean 2px response curve
    ctx.beginPath();
    ctx.moveTo(points[0].x, points[0].y);
    for (let i = 0; i < points.length - 1; i++) {
      const p0 = points[i];
      const p1 = points[i + 1];
      const cpx = (p0.x + p1.x) / 2;
      ctx.bezierCurveTo(cpx, p0.y, cpx, p1.y, p1.x, p1.y);
    }
    ctx.strokeStyle = eqState.enabled ? effectiveAccent : (isLight ? '#94a3b8' : '#52525b');
    ctx.lineWidth = 2;
    ctx.stroke();

    // Minimalist control nodes
    points.forEach(p => {
      ctx.beginPath();
      ctx.arc(p.x, p.y, 3, 0, Math.PI * 2);
      ctx.fillStyle = isLight ? '#f4f2ec' : '#0b0b0f';
      ctx.fill();
      ctx.strokeStyle = eqState.enabled ? effectiveAccent : (isLight ? '#94a3b8' : '#52525b');
      ctx.lineWidth = 1.75;
      ctx.stroke();
    });
  }, [eqState, effectiveAccent, isLight, isOpen]);

  if (!isOpen) return null;

  const debouncedSave = (state: EqualizerState) => {
    if (saveTimeoutRef.current) clearTimeout(saveTimeoutRef.current);
    saveTimeoutRef.current = window.setTimeout(() => {
      saveEqualizerState(state);
    }, 250);
  };

  const handleToggleEnable = () => {
    const next: EqualizerState = { ...eqState, enabled: !eqState.enabled };
    setEqState(next);
    applyEqualizerStateToGraph(next);
    saveEqualizerState(next);
  };

  const handleSelectPreset = (presetId: string) => {
    const matched = EQ_PRESETS.find(p => p.id === presetId);
    if (!matched) return;
    const next: EqualizerState = {
      ...eqState,
      presetId,
      gains: [...matched.gains],
      preamp: matched.preamp ?? 0,
      bassBoost: matched.bassBoost ?? 0,
    };
    setEqState(next);
    applyEqualizerStateToGraph(next);
    saveEqualizerState(next);
  };

  const handleSelectCustomPreset = (preset: CustomEqualizerPreset) => {
    const next: EqualizerState = {
      ...eqState,
      presetId: preset.id,
      gains: [...preset.gains],
      preamp: preset.preamp,
      bassBoost: preset.bassBoost,
      spatial3D: preset.spatial3D ?? eqState.spatial3D,
    };
    setEqState(next);
    applyEqualizerStateToGraph(next);
    saveEqualizerState(next);
  };

  const handleSaveCustom = (e?: React.FormEvent) => {
    if (e) e.preventDefault();
    const name = newPresetName.trim();
    if (!name) return;
    const created = saveCustomPreset(name, eqState);
    const updated = loadCustomPresets();
    setCustomPresets(updated);
    setNewPresetName('');
    setIsSavingPreset(false);
    const next: EqualizerState = { ...eqState, presetId: created.id };
    setEqState(next);
    saveEqualizerState(next);
  };

  const handleDeleteCustom = (id: string, e: React.MouseEvent) => {
    e.stopPropagation();
    const updated = deleteCustomPreset(id);
    setCustomPresets(updated);
    if (eqState.presetId === id) {
      handleSelectPreset('flat');
    }
  };

  const handleBandGainChange = (index: number, value: number) => {
    const nextGains = [...eqState.gains];
    nextGains[index] = value;
    const next: EqualizerState = {
      ...eqState,
      enabled: true,
      gains: nextGains,
      presetId: 'custom',
    };
    setEqState(next);
    applyEqualizerStateToGraph(next);
    debouncedSave(next);
  };

  const handlePreampChange = (value: number) => {
    const next: EqualizerState = { ...eqState, enabled: true, preamp: value, presetId: 'custom' };
    setEqState(next);
    applyEqualizerStateToGraph(next);
    debouncedSave(next);
  };

  const handleBassBoostChange = (value: number) => {
    const next: EqualizerState = { ...eqState, enabled: true, bassBoost: value, presetId: 'custom' };
    setEqState(next);
    applyEqualizerStateToGraph(next);
    debouncedSave(next);
  };

  const handleToggleSpatial = () => {
    const next: EqualizerState = { ...eqState, spatial3D: !eqState.spatial3D };
    setEqState(next);
    applyEqualizerStateToGraph(next);
    saveEqualizerState(next);
  };

  const handleResetToFlat = () => {
    handleSelectPreset('flat');
  };

  const updateBandFromPointer = (index: number, clientY: number, rect: DOMRect) => {
    const ratio = Math.max(0, Math.min(1, (clientY - rect.top) / Math.max(1, rect.height)));
    const snapped = Math.round((15 - ratio * 30) * 2) / 2;
    handleBandGainChange(index, Math.max(-15, Math.min(15, snapped)));
  };

  const isDirectAudioSource = currentTrack?.source === 'local' || currentTrack?.source === 'audius';
  const isYoutubeSource = currentTrack?.source === 'youtube';

  const surfaceCard = isLight
    ? 'bg-slate-50/90 border-slate-200'
    : 'bg-white/[0.025] border-white/[0.07]';
  const subLabel = isLight ? 'text-slate-500' : 'text-zinc-400';
  const segIdle = isLight
    ? 'bg-slate-200/70 text-slate-600 hover:bg-slate-200 hover:text-slate-900'
    : 'bg-white/[0.05] text-zinc-400 hover:bg-white/[0.1] hover:text-white';
  const segActive = isLight
    ? 'bg-slate-900 text-white font-semibold'
    : 'bg-white text-zinc-950 font-semibold';

  const activePresetTitle = (() => {
    const c = customPresets.find(p => p.id === eqState.presetId);
    if (c) return c.name;
    const b = EQ_PRESETS.find(p => p.id === eqState.presetId);
    if (b) return b.name[language] || b.name['en-US'] || b.id;
    return language === 'vi' ? 'Tùy chỉnh' : 'Custom';
  })();

  return (
    <div
      className="fixed inset-0 z-[99999] flex items-center justify-center p-2.5 sm:p-4 bg-black/80 backdrop-blur-md animate-in fade-in duration-150"
      onClick={onClose}
    >
      <div
        className={`relative w-full max-w-5xl max-h-[90dvh] flex flex-col rounded-2xl border shadow-2xl overflow-hidden ${
          isLight
            ? 'bg-white border-slate-200 text-slate-900'
            : 'bg-[#0b0b0f] border-white/[0.08] text-zinc-100'
        }`}
        onClick={e => e.stopPropagation()}
      >
        {/* Clean Pro Header */}
        <div
          className={`flex items-center justify-between gap-3 px-4 sm:px-5 py-3 border-b shrink-0 ${
            isLight ? 'border-slate-200 bg-slate-50' : 'border-white/[0.07] bg-[#0e0e13]'
          }`}
        >
          <div className="min-w-0 flex items-center gap-2.5">
            <h2 className="text-sm font-semibold tracking-tight truncate">
              {language === 'vi' ? 'Âm thanh & Equalizer' : 'Audio & Equalizer'}
            </h2>
            <span
              className={`hidden sm:inline-flex items-center gap-1.5 text-[11px] font-medium px-2 py-0.5 rounded-full ${
                isLight ? 'bg-slate-200/80 text-slate-700' : 'bg-white/[0.06] text-zinc-300'
              }`}
            >
              <span
                className={`w-1.5 h-1.5 rounded-full ${
                  eqState.enabled ? 'bg-emerald-400' : 'bg-zinc-500'
                }`}
              />
              <span>
                {eqState.enabled
                  ? language === 'vi'
                    ? 'Đang bật'
                    : 'Active'
                  : language === 'vi'
                  ? 'Đã tắt'
                  : 'Bypassed'}
              </span>
            </span>
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              onClick={handleToggleEnable}
              title={eqState.enabled ? (language === 'vi' ? 'Tắt bộ lọc EQ' : 'Disable EQ') : (language === 'vi' ? 'Bật bộ lọc EQ' : 'Enable EQ')}
              className={`px-3 py-1.5 rounded-lg text-xs font-semibold transition-colors cursor-pointer ${
                eqState.enabled ? segActive : segIdle
              }`}
            >
              {eqState.enabled
                ? language === 'vi'
                  ? 'EQ: Bật'
                  : 'EQ: On'
                : language === 'vi'
                ? 'EQ: Tắt'
                : 'EQ: Off'}
            </button>

            <button
              type="button"
              onClick={handleResetToFlat}
              title={language === 'vi' ? 'Đặt lại về mặc định (0 dB)' : 'Reset to Flat (0 dB)'}
              className={`px-2.5 py-1.5 rounded-lg text-xs font-medium flex items-center gap-1.5 transition-colors cursor-pointer ${
                isLight
                  ? 'text-slate-600 hover:text-slate-900 hover:bg-slate-200/70'
                  : 'text-zinc-400 hover:text-white hover:bg-white/[0.07]'
              }`}
            >
              <RotateCcw className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">{language === 'vi' ? 'Đặt lại' : 'Reset'}</span>
            </button>

            <button
              type="button"
              onClick={onClose}
              aria-label={language === 'vi' ? 'Đóng' : 'Close'}
              className={`w-8 h-8 rounded-lg flex items-center justify-center transition-colors cursor-pointer ${
                isLight
                  ? 'text-slate-500 hover:text-slate-900 hover:bg-slate-200/70'
                  : 'text-zinc-400 hover:text-white hover:bg-white/[0.07]'
              }`}
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        {/* Balanced 2-Column Studio Body */}
        <div className="p-4 sm:p-5 grid grid-cols-1 lg:grid-cols-12 gap-4 items-stretch flex-1 min-h-0 overflow-y-auto overscroll-contain">
          {/* LEFT COLUMN (5/12): Source Status, Presets & Playback Controls */}
          <div className="col-span-1 lg:col-span-5 flex flex-col gap-3">
            {/* Compact Source Status Line */}
            <div className={`px-3 py-2 rounded-xl border flex items-center gap-2 text-xs ${surfaceCard}`}>
              <span
                className={`w-1.5 h-1.5 rounded-full shrink-0 ${
                  isYoutubeSource
                    ? 'bg-amber-400'
                    : isDirectAudioSource
                    ? 'bg-emerald-400'
                    : 'bg-zinc-500'
                }`}
              />
              <span className={`truncate ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                {isYoutubeSource
                  ? language === 'vi'
                    ? 'YouTube Iframe không hỗ trợ EQ — phát Audius hoặc nhạc máy để dùng EQ.'
                    : 'YouTube iframe bypasses Web Audio — play Audius or local audio for EQ.'
                  : isDirectAudioSource
                  ? language === 'vi'
                    ? `Đang xử lý âm thanh trực tiếp: ${currentTrack?.title}`
                    : `Realtime DSP active: ${currentTrack?.title}`
                  : language === 'vi'
                  ? 'Chọn bài từ thư viện máy hoặc Audius để nghe rõ hiệu ứng EQ.'
                  : 'Play local or Audius tracks to hear live EQ filtering.'}
              </span>
            </div>

            {/* Presets Card */}
            <div
              onWheel={e => e.stopPropagation()}
              className={`p-3 rounded-xl border space-y-2.5 ${surfaceCard}`}
            >
              <div className="flex items-center justify-between gap-2">
                <span className="text-xs font-semibold whitespace-nowrap">
                  {language === 'vi' ? 'Cấu hình âm thanh' : 'Sound Presets'}
                </span>
                <div className="flex items-center gap-1 shrink-0">
                  <button
                    type="button"
                    onClick={() => scrollPresets('left')}
                    title={language === 'vi' ? 'Cuộn trái' : 'Scroll left'}
                    className={`w-6 h-6 rounded-md flex items-center justify-center transition-colors cursor-pointer ${
                      isLight ? 'text-slate-500 hover:bg-slate-200' : 'text-zinc-400 hover:text-white hover:bg-white/[0.08]'
                    }`}
                  >
                    <ChevronLeft className="w-3.5 h-3.5" />
                  </button>
                  <button
                    type="button"
                    onClick={() => scrollPresets('right')}
                    title={language === 'vi' ? 'Cuộn phải' : 'Scroll right'}
                    className={`w-6 h-6 rounded-md flex items-center justify-center transition-colors cursor-pointer ${
                      isLight ? 'text-slate-500 hover:bg-slate-200' : 'text-zinc-400 hover:text-white hover:bg-white/[0.08]'
                    }`}
                  >
                    <ChevronRight className="w-3.5 h-3.5" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setIsSavingPreset(p => !p)}
                    className={`ml-1 px-2.5 py-1 rounded-md text-xs font-medium whitespace-nowrap transition-colors cursor-pointer ${
                      isSavingPreset ? segActive : segIdle
                    }`}
                  >
                    {language === 'vi' ? 'Lưu mới' : 'Save'}
                  </button>
                </div>
              </div>

              {isSavingPreset && (
                <form
                  onSubmit={handleSaveCustom}
                  className={`flex items-center gap-1.5 p-1.5 rounded-lg border ${
                    isLight ? 'bg-white border-slate-300' : 'bg-[#121218] border-white/[0.09]'
                  }`}
                >
                  <input
                    type="text"
                    autoFocus
                    value={newPresetName}
                    onChange={e => setNewPresetName(e.target.value)}
                    placeholder={language === 'vi' ? 'Tên cấu hình...' : 'Preset name...'}
                    className={`flex-1 text-xs px-2 py-1 bg-transparent outline-none ${
                      isLight ? 'text-slate-900 placeholder-slate-400' : 'text-white placeholder-zinc-500'
                    }`}
                  />
                  <button
                    type="submit"
                    disabled={!newPresetName.trim()}
                    className={`px-2.5 py-1 rounded-md text-xs font-semibold transition-opacity disabled:opacity-35 cursor-pointer ${segActive}`}
                  >
                    {language === 'vi' ? 'Lưu' : 'Save'}
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setIsSavingPreset(false);
                      setNewPresetName('');
                    }}
                    className={`px-2 py-1 text-xs cursor-pointer ${subLabel}`}
                  >
                    {language === 'vi' ? 'Hủy' : 'Cancel'}
                  </button>
                </form>
              )}

              <div
                ref={presetsScrollRef}
                className="flex items-center gap-1.5 overflow-x-auto no-scrollbar py-0.5 scroll-smooth cursor-grab active:cursor-grabbing select-none"
                style={{
                  scrollbarWidth: 'none',
                  msOverflowStyle: 'none',
                  overscrollBehavior: 'contain',
                }}
                onWheel={e => {
                  e.preventDefault();
                  e.stopPropagation();
                  if (presetsScrollRef.current) {
                    presetsScrollRef.current.scrollLeft += e.deltaY * 1.5 || e.deltaX;
                  }
                }}
                onMouseDown={e => {
                  if (!presetsScrollRef.current) return;
                  isMouseDownRef.current = true;
                  startXRef.current = e.pageX - presetsScrollRef.current.offsetLeft;
                  scrollLeftRef.current = presetsScrollRef.current.scrollLeft;
                }}
                onMouseLeave={() => {
                  isMouseDownRef.current = false;
                }}
                onMouseUp={() => {
                  isMouseDownRef.current = false;
                }}
                onMouseMove={e => {
                  if (!isMouseDownRef.current || !presetsScrollRef.current) return;
                  e.preventDefault();
                  const x = e.pageX - presetsScrollRef.current.offsetLeft;
                  const walk = (x - startXRef.current) * 1.5;
                  presetsScrollRef.current.scrollLeft = scrollLeftRef.current - walk;
                }}
              >
                {customPresets.map(preset => {
                  const isSelected = eqState.presetId === preset.id;
                  return (
                    <div
                      key={preset.id}
                      onClick={() => handleSelectCustomPreset(preset)}
                      className={`group px-2.5 py-1 rounded-lg text-xs whitespace-nowrap shrink-0 transition-colors cursor-pointer flex items-center gap-1.5 ${
                        isSelected ? segActive : segIdle
                      }`}
                    >
                      {isSelected && <Check className="w-3 h-3 shrink-0" />}
                      <span>{preset.name}</span>
                      <button
                        type="button"
                        onClick={e => handleDeleteCustom(preset.id, e)}
                        title={language === 'vi' ? 'Xóa cấu hình này' : 'Delete preset'}
                        className="p-0.5 rounded hover:bg-red-500/20 text-zinc-400 hover:text-red-400 transition-colors"
                      >
                        <Trash2 className="w-3 h-3" />
                      </button>
                    </div>
                  );
                })}

                {EQ_PRESETS.map(preset => {
                  const isSelected = eqState.presetId === preset.id;
                  const label = preset.name[language] || preset.name['en-US'] || preset.id;
                  return (
                    <button
                      key={preset.id}
                      type="button"
                      onClick={() => handleSelectPreset(preset.id)}
                      className={`px-2.5 py-1 rounded-lg text-xs whitespace-nowrap shrink-0 transition-colors cursor-pointer flex items-center gap-1 ${
                        isSelected ? segActive : segIdle
                      }`}
                    >
                      {isSelected && <Check className="w-3 h-3 shrink-0" />}
                      <span>{label}</span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Crossfade & Visualizer Card */}
            <div className={`p-3 rounded-xl border space-y-3 ${surfaceCard}`}>
              <div className="space-y-2">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-semibold">
                    {language === 'vi' ? 'Chuyển bài mượt' : 'Crossfade'}
                  </span>
                  <span className={`text-xs font-medium tabular-nums ${subLabel}`}>
                    {crossfadeDuration > 0 ? `${crossfadeDuration}s` : language === 'vi' ? 'Tắt' : 'Off'}
                  </span>
                </div>
                <div className="grid grid-cols-5 gap-1.5">
                  {[
                    { sec: 0, label: language === 'vi' ? 'Tắt' : 'Off' },
                    { sec: 3, label: '3s' },
                    { sec: 5, label: '5s' },
                    { sec: 8, label: '8s' },
                    { sec: 12, label: '12s' },
                  ].map(opt => {
                    const isSelected = crossfadeDuration === opt.sec;
                    return (
                      <button
                        key={opt.sec}
                        type="button"
                        onClick={() => onUpdateCrossfadeDuration?.(opt.sec)}
                        className={`py-1.5 rounded-lg text-xs tabular-nums transition-colors cursor-pointer text-center ${
                          isSelected ? segActive : segIdle
                        }`}
                      >
                        {opt.label}
                      </button>
                    );
                  })}
                </div>
              </div>

              <div className={`pt-2.5 border-t flex items-center justify-between ${isLight ? 'border-slate-200' : 'border-white/[0.06]'}`}>
                <div>
                  <p className="text-xs font-semibold">
                    {language === 'vi' ? 'Sóng nhạc động' : 'Visualizer'}
                  </p>
                  <p className={`text-[11px] ${subLabel}`}>
                    {language === 'vi' ? 'Hiển thị trên thanh phát nhạc' : 'Waveform on player bar'}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={onToggleVisualizer}
                  aria-label="Toggle visualizer"
                  className={`w-9 h-5 rounded-full transition-colors relative cursor-pointer shrink-0 ${
                    showVisualizer
                      ? isLight
                        ? 'bg-slate-900'
                        : 'bg-white'
                      : isLight
                      ? 'bg-slate-300'
                      : 'bg-white/[0.14]'
                  }`}
                >
                  <div
                    className={`w-3.5 h-3.5 rounded-full absolute top-[3px] transition-transform ${
                      showVisualizer
                        ? isLight
                          ? 'translate-x-4.5 bg-white'
                          : 'translate-x-4.5 bg-zinc-950'
                        : 'translate-x-1 bg-white'
                    }`}
                  />
                </button>
              </div>
            </div>

            {/* Sleep Timer Card */}
            {onSetSleepTimer && (
              <div className={`p-3 rounded-xl border space-y-2 ${surfaceCard}`}>
                <div className="flex items-center justify-between">
                  <span className="text-xs font-semibold">
                    {language === 'vi' ? 'Hẹn giờ tắt nhạc' : 'Sleep Timer'}
                  </span>
                  <span className={`text-xs font-medium tabular-nums ${subLabel}`}>
                    {sleepTimerMinutes === 0
                      ? language === 'vi'
                        ? 'Hết bài'
                        : 'End of track'
                      : sleepTimerRemainingSecs !== null && sleepTimerRemainingSecs > 0
                      ? `${Math.floor(sleepTimerRemainingSecs / 60)}:${(sleepTimerRemainingSecs % 60)
                          .toString()
                          .padStart(2, '0')}`
                      : language === 'vi'
                      ? 'Tắt'
                      : 'Off'}
                  </span>
                </div>
                <div className="grid grid-cols-6 gap-1">
                  {[
                    { mins: null, label: language === 'vi' ? 'Tắt' : 'Off' },
                    { mins: 15, label: '15m' },
                    { mins: 30, label: '30m' },
                    { mins: 45, label: '45m' },
                    { mins: 60, label: '60m' },
                    { mins: 0, label: language === 'vi' ? 'Hết bài' : 'End' },
                  ].map(opt => {
                    const isSelected =
                      opt.mins === null ? sleepTimerMinutes === null : sleepTimerMinutes === opt.mins;
                    return (
                      <button
                        key={String(opt.mins)}
                        type="button"
                        onClick={() => onSetSleepTimer(opt.mins)}
                        className={`py-1.5 rounded-lg text-[11px] tabular-nums transition-colors cursor-pointer text-center ${
                          isSelected ? segActive : segIdle
                        }`}
                      >
                        {opt.label}
                      </button>
                    );
                  })}
                </div>
              </div>
            )}

            {/* Playback Speed & Sound FX Card */}
            <div className={`p-3 rounded-xl border space-y-2.5 mt-auto ${surfaceCard}`}>
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold">
                  {language === 'vi' ? 'Tốc độ phát' : 'Playback Speed'}
                </span>
                <span className={`text-xs font-medium tabular-nums ${subLabel}`}>
                  {playbackRate.toFixed(2)}x ·{' '}
                  {audioFxPreset === 'nightcore'
                    ? 'Nightcore'
                    : audioFxPreset === 'slowed'
                    ? 'Slowed'
                    : language === 'vi'
                    ? 'Chuẩn'
                    : 'Normal'}
                </span>
              </div>

              <div className="grid grid-cols-3 gap-1.5">
                <button
                  type="button"
                  onClick={() => {
                    onUpdatePlaybackRate?.(1.0);
                    onUpdateAudioFxPreset?.('normal');
                  }}
                  className={`py-1.5 rounded-lg text-xs transition-colors cursor-pointer text-center ${
                    audioFxPreset === 'normal' && playbackRate === 1.0 ? segActive : segIdle
                  }`}
                >
                  {language === 'vi' ? 'Chuẩn 1.0x' : 'Normal 1.0x'}
                </button>

                <button
                  type="button"
                  onClick={() => {
                    onUpdatePlaybackRate?.(1.2);
                    onUpdateAudioFxPreset?.('nightcore');
                  }}
                  className={`py-1.5 rounded-lg text-xs transition-colors cursor-pointer text-center ${
                    audioFxPreset === 'nightcore' ? segActive : segIdle
                  }`}
                >
                  Nightcore 1.2x
                </button>

                <button
                  type="button"
                  onClick={() => {
                    onUpdatePlaybackRate?.(0.85);
                    onUpdateAudioFxPreset?.('slowed');
                  }}
                  className={`py-1.5 rounded-lg text-xs transition-colors cursor-pointer text-center ${
                    audioFxPreset === 'slowed' ? segActive : segIdle
                  }`}
                >
                  Slowed 0.85x
                </button>
              </div>

              <div className="flex items-center gap-2.5 pt-0.5">
                <span className={`text-[11px] tabular-nums shrink-0 ${subLabel}`}>0.75x</span>
                <input
                  type="range"
                  min="0.75"
                  max="1.50"
                  step="0.05"
                  value={playbackRate}
                  onChange={e => {
                    const val = parseFloat(e.target.value);
                    onUpdatePlaybackRate?.(val);
                    if (val === 1.0) onUpdateAudioFxPreset?.('normal');
                    else if (val > 1.0) onUpdateAudioFxPreset?.('nightcore');
                    else onUpdateAudioFxPreset?.('slowed');
                  }}
                  className="w-full h-1 rounded-full appearance-none cursor-pointer outline-none touch-none"
                  style={{
                    accentColor: isLight ? '#0f172a' : '#ffffff',
                    backgroundColor: isLight ? '#cbd5e1' : 'rgba(255,255,255,0.14)',
                  }}
                />
                <span className={`text-[11px] tabular-nums shrink-0 ${subLabel}`}>1.50x</span>
              </div>
            </div>
          </div>

          {/* RIGHT COLUMN (7/12): Studio Mastering Console (Curve + 10 Tall Faders + Master Output Strip) */}
          <div className="col-span-1 lg:col-span-7 flex flex-col gap-3">
            {/* Frequency Response Curve */}
            <div
              className={`relative rounded-xl border p-2 overflow-hidden ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-[#08080b] border-white/[0.07]'
              }`}
            >
              <div className="flex items-center justify-between px-1.5 pb-1">
                <span className={`text-[11px] font-medium ${subLabel}`}>
                  {language === 'vi' ? 'Đáp tuyến tần số' : 'Frequency Response'}
                </span>
                <span className={`text-[11px] font-medium ${subLabel}`}>{activePresetTitle}</span>
              </div>
              <div className="relative">
                <canvas
                  ref={canvasRef}
                  width={640}
                  height={116}
                  className="w-full h-[108px] sm:h-[116px] block"
                />
                <span className={`absolute top-1 left-1.5 text-[10px] tabular-nums pointer-events-none ${subLabel}`}>
                  +15 dB
                </span>
                <span className={`absolute bottom-1 left-1.5 text-[10px] tabular-nums pointer-events-none ${subLabel}`}>
                  -15 dB
                </span>
              </div>
            </div>

            {/* 10 Tall Vertical Faders — fills the console gracefully with zero dead void */}
            <div
              className={`flex-1 flex flex-col justify-center p-3 sm:p-4 rounded-xl border ${
                isLight ? 'bg-slate-50/70 border-slate-200' : 'bg-[#0e0e14] border-white/[0.07]'
              }`}
            >
              <div className="grid grid-cols-10 gap-1 sm:gap-2">
                {EQ_FREQUENCIES.map((freq, index) => {
                  const gain = eqState.gains[index] ?? 0;
                  const label = EQ_LABELS[index];
                  const topPercent = ((15 - gain) / 30) * 100;
                  const fillTop = gain >= 0 ? topPercent : 50;
                  const fillHeight = gain >= 0 ? 50 - topPercent : topPercent - 50;

                  return (
                    <div key={freq} className="flex flex-col items-center gap-2 touch-none select-none">
                      <span
                        className={`text-[11px] font-medium tabular-nums ${
                          gain === 0
                            ? isLight
                              ? 'text-slate-400'
                              : 'text-zinc-500'
                            : isLight
                            ? 'text-slate-900'
                            : 'text-zinc-100'
                        }`}
                      >
                        {gain > 0 ? `+${gain}` : `${gain}`}
                      </span>

                      <div
                        role="slider"
                        tabIndex={0}
                        aria-label={label}
                        aria-valuemin={-15}
                        aria-valuemax={15}
                        aria-valuenow={gain}
                        onKeyDown={e => {
                          if (e.key === 'ArrowUp' || e.key === 'ArrowRight') {
                            e.preventDefault();
                            handleBandGainChange(index, Math.min(15, gain + 0.5));
                          } else if (e.key === 'ArrowDown' || e.key === 'ArrowLeft') {
                            e.preventDefault();
                            handleBandGainChange(index, Math.max(-15, gain - 0.5));
                          }
                        }}
                        onPointerDown={e => {
                          e.stopPropagation();
                          draggingBandRef.current = index;
                          try {
                            e.currentTarget.setPointerCapture(e.pointerId);
                          } catch {}
                          updateBandFromPointer(index, e.clientY, e.currentTarget.getBoundingClientRect());
                        }}
                        onPointerMove={e => {
                          if (draggingBandRef.current !== index) return;
                          e.stopPropagation();
                          updateBandFromPointer(index, e.clientY, e.currentTarget.getBoundingClientRect());
                        }}
                        onPointerUp={e => {
                          if (draggingBandRef.current === index) {
                            draggingBandRef.current = null;
                            try {
                              e.currentTarget.releasePointerCapture(e.pointerId);
                            } catch {}
                          }
                        }}
                        onPointerCancel={() => {
                          if (draggingBandRef.current === index) draggingBandRef.current = null;
                        }}
                        onWheel={e => e.stopPropagation()}
                        className="relative w-full h-36 sm:h-44 flex items-center justify-center touch-none select-none cursor-ns-resize py-1"
                        style={{ touchAction: 'none' }}
                      >
                        <div
                          className={`relative w-[3px] h-full rounded-full ${
                            isLight ? 'bg-slate-200' : 'bg-white/[0.12]'
                          }`}
                        >
                          <div
                            className={`absolute -left-1 -right-1 top-1/2 -translate-y-1/2 h-[1px] ${
                              isLight ? 'bg-slate-400/50' : 'bg-white/25'
                            }`}
                          />

                          <div
                            className="absolute left-0 right-0 rounded-full transition-colors"
                            style={{
                              top: `${fillTop}%`,
                              height: `${fillHeight}%`,
                              backgroundColor: eqState.enabled ? effectiveAccent : '#64748b',
                              opacity: eqState.enabled ? 0.9 : 0.4,
                            }}
                          />

                          <div
                            className={`absolute left-1/2 -translate-x-1/2 -translate-y-1/2 w-3.5 h-3.5 rounded-full border shadow-sm transition-colors ${
                              isLight ? 'bg-white border-slate-400' : 'bg-white border-black/30'
                            }`}
                            style={{ top: `${topPercent}%` }}
                          />
                        </div>
                      </div>

                      <span className={`text-[10px] tabular-nums font-medium ${subLabel}`}>
                        <span className="sm:hidden">{label.replace('Hz', '')}</span>
                        <span className="hidden sm:inline">{label}</span>
                      </span>
                    </div>
                  );
                })}
              </div>
            </div>

            {/* Master Output Controls (Preamp, Bass Boost, 3D Surround) */}
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
              {/* Preamp */}
              <div className={`p-3 rounded-xl border space-y-2 ${surfaceCard}`}>
                <div className="flex items-center justify-between">
                  <span className="text-xs font-medium">Preamp</span>
                  <span className={`text-xs font-medium tabular-nums ${subLabel}`}>
                    {eqState.preamp > 0 ? `+${eqState.preamp}` : `${eqState.preamp}`} dB
                  </span>
                </div>
                <input
                  type="range"
                  min="-15"
                  max="15"
                  step="0.5"
                  value={eqState.preamp}
                  onChange={e => handlePreampChange(parseFloat(e.target.value))}
                  onWheel={e => (e.target as HTMLElement).blur()}
                  className="w-full h-1 rounded-full appearance-none cursor-pointer outline-none touch-none"
                  style={{
                    accentColor: isLight ? '#0f172a' : '#ffffff',
                    backgroundColor: isLight ? '#cbd5e1' : 'rgba(255,255,255,0.14)',
                    touchAction: 'none',
                  }}
                />
              </div>

              {/* Bass Boost */}
              <div className={`p-3 rounded-xl border space-y-2 ${surfaceCard}`}>
                <div className="flex items-center justify-between">
                  <span className="text-xs font-medium">
                    {language === 'vi' ? 'Tăng âm trầm' : 'Bass Boost'}
                  </span>
                  <span className={`text-xs font-medium tabular-nums ${subLabel}`}>
                    {eqState.bassBoost}%
                  </span>
                </div>
                <input
                  type="range"
                  min="0"
                  max="100"
                  step="5"
                  value={eqState.bassBoost}
                  onChange={e => handleBassBoostChange(parseInt(e.target.value, 10))}
                  onWheel={e => (e.target as HTMLElement).blur()}
                  className="w-full h-1 rounded-full appearance-none cursor-pointer outline-none touch-none"
                  style={{
                    accentColor: isLight ? '#0f172a' : '#ffffff',
                    backgroundColor: isLight ? '#cbd5e1' : 'rgba(255,255,255,0.14)',
                    touchAction: 'none',
                  }}
                />
              </div>

              {/* 3D Surround Audio */}
              <div className={`p-3 rounded-xl border flex items-center justify-between gap-2 ${surfaceCard}`}>
                <div className="min-w-0">
                  <p className="text-xs font-medium truncate">
                    {language === 'vi' ? 'Âm thanh 3D' : '3D Audio'}
                  </p>
                  <p className={`text-[11px] truncate ${subLabel}`}>
                    {language === 'vi' ? 'Không gian vòm' : 'Spatial surround'}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={handleToggleSpatial}
                  aria-label="Toggle 3D Audio"
                  className={`w-9 h-5 rounded-full transition-colors relative cursor-pointer shrink-0 ${
                    eqState.spatial3D
                      ? isLight
                        ? 'bg-slate-900'
                        : 'bg-white'
                      : isLight
                      ? 'bg-slate-300'
                      : 'bg-white/[0.14]'
                  }`}
                >
                  <div
                    className={`w-3.5 h-3.5 rounded-full absolute top-[3px] transition-transform ${
                      eqState.spatial3D
                        ? isLight
                          ? 'translate-x-4.5 bg-white'
                          : 'translate-x-4.5 bg-zinc-950'
                        : 'translate-x-1 bg-white'
                    }`}
                  />
                </button>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
};
