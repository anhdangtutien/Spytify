import React, { useRef, useState, useEffect, useCallback } from 'react';
import { usePlaybackClock } from '../state/usePlaybackClock';
import { Play, Pause, SkipBack, SkipForward, Maximize2, X, Music, Volume2, Volume1, VolumeX, Phone, PhoneOff, MessageCircle } from 'lucide-react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { Track } from '../types';
import { optimizeThumbnailUrl, handleImageError, adjustVolumeByKey } from '../utils/trackUtils';
import { LanguageCode } from '../locales/i18n';
import { useSmoothProgress } from '../utils/smoothProgress';

function formatTime(secs: number): string {
  if (isNaN(secs) || secs < 0) return '0:00';
  const mins = Math.floor(secs / 60);
  const remainingSecs = Math.floor(secs % 60);
  return `${mins}:${remainingSecs.toString().padStart(2, '0')}`;
}

const HoverMarqueeText: React.FC<{
  text: string;
  className?: string;
  title?: string;
}> = ({ text, className = '', title }) => {
  const containerRef = useRef<HTMLDivElement>(null);
  const textRef = useRef<HTMLSpanElement>(null);
  const [isHovered, setIsHovered] = useState(false);
  const [offset, setOffset] = useState(0);

  const checkOverflow = useCallback(() => {
    if (containerRef.current && textRef.current) {
      const containerW = containerRef.current.clientWidth;
      const textW = textRef.current.scrollWidth;
      const diff = textW - containerW;
      const newOffset = diff > 2 ? Math.ceil(diff + 20) : 0;
      setOffset(newOffset);
    }
  }, []);

  useEffect(() => {
    checkOverflow();
    const t1 = setTimeout(checkOverflow, 80);
    const t2 = setTimeout(checkOverflow, 250);
    const t3 = setTimeout(checkOverflow, 600);

    if (typeof document !== 'undefined' && (document as any).fonts) {
      (document as any).fonts.ready.then(checkOverflow);
    }

    let ro: ResizeObserver | null = null;
    if (typeof ResizeObserver !== 'undefined' && containerRef.current) {
      ro = new ResizeObserver(() => checkOverflow());
      ro.observe(containerRef.current);
    }

    return () => {
      clearTimeout(t1);
      clearTimeout(t2);
      clearTimeout(t3);
      ro?.disconnect();
    };
  }, [text, checkOverflow]);

  const animDuration = Math.max(3.2, (offset / 30) * 1.6);

  return (
    <div
      ref={containerRef}
      onMouseEnter={() => {
        checkOverflow();
        setIsHovered(true);
      }}
      onMouseLeave={() => setIsHovered(false)}
      className={`spytify-marquee-container ${offset > 0 ? 'is-overflowing' : ''} overflow-hidden whitespace-nowrap max-w-full relative group/marquee cursor-pointer no-drag`}
      style={{
        WebkitAppRegion: 'no-drag',
        '--marquee-offset': `-${offset}px`,
        '--marquee-duration': `${animDuration.toFixed(2)}s`,
      } as any}
      title={title || text}
    >
      <span
        ref={textRef}
        className={`spytify-marquee-content inline-block whitespace-nowrap ${offset > 0 ? '' : 'truncate max-w-full'} ${className}`}
        style={
          isHovered && offset > 0
            ? ({
                animation: `marquee-ping-pong ${animDuration.toFixed(2)}s cubic-bezier(0.4, 0, 0.2, 1) infinite`,
              } as React.CSSProperties)
            : undefined
        }
      >
        {text}
      </span>
    </div>
  );
};

interface DesktopMiniBarProps {
  currentTrack: Track | null;
  isPlaying: boolean;
  currentTime?: number;
  duration?: number;
  onTogglePlay: () => void;
  onPrev: () => void;
  onNext: () => void;
  onSeek?: (time: number) => void;
  onRestoreFull: () => void;
  onClose?: () => void;
  accentColor?: string;
  volume?: number;
  onVolumeChange?: (v: number) => void;
  unreadCount?: number;
  incomingVoiceInvite?: {
    fromUserName: string;
    fromUserAvatar?: string | null;
    channelName?: string;
    serverName?: string;
    isDmCall?: boolean;
  } | null;
  onAcceptVoiceInvite?: () => void;
  onDeclineVoiceInvite?: () => void;
  socialToast?: {
    title: string;
    body: string;
    avatar?: string | null;
  } | null;
  onClickSocialToast?: () => void;
  onDismissSocialToast?: () => void;
  language?: LanguageCode;
}

export const DesktopMiniBar: React.FC<DesktopMiniBarProps> = ({
  currentTrack,
  isPlaying,
  currentTime,
  duration,
  onTogglePlay,
  onPrev,
  onNext,
  onSeek,
  onRestoreFull,
  onClose,
  accentColor = '#ff2a55',
  volume = 0.8,
  onVolumeChange,
  unreadCount = 0,
  incomingVoiceInvite,
  onAcceptVoiceInvite,
  onDeclineVoiceInvite,
  socialToast,
  onClickSocialToast,
  onDismissSocialToast,
  language = 'vi',
}) => {
  const clockTime = usePlaybackClock();
  const resolvedCurrentTime = typeof currentTime === 'number' ? currentTime : clockTime;
  const isVi = language === 'vi';
  const rootRef = useRef<HTMLDivElement>(null);
  const [containerWidth, setContainerWidth] = useState<number>(440);

  useEffect(() => {
    if (!rootRef.current) return;
    const updateSize = () => {
      if (rootRef.current) {
        setContainerWidth(rootRef.current.clientWidth);
      }
    };
    updateSize();
    const ro = new ResizeObserver(entries => {
      for (const entry of entries) {
        setContainerWidth(entry.contentRect.width);
      }
    });
    ro.observe(rootRef.current);
    return () => ro.disconnect();
  }, []);

  const isSuperNarrow = containerWidth < 320;

  const effectiveDuration = duration && duration > 0 ? duration : currentTrack?.duration_secs || 0;
  const smoothProgress = useSmoothProgress({
    trackId: currentTrack?.id ?? null,
    displayTime: resolvedCurrentTime,
    duration: effectiveDuration,
    isPlaying,
  });
  const lastVolRef = useRef(0.8);
  const safeVolume = Math.max(0, Math.min(1, typeof volume === 'number' && !isNaN(volume) ? volume : 0.8));

  const handleMuteToggle = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (!onVolumeChange) return;
    if (safeVolume > 0) {
      lastVolRef.current = safeVolume;
      onVolumeChange(0);
    } else {
      onVolumeChange(lastVolRef.current > 0 ? lastVolRef.current : 0.8);
    }
  };

  const handleVolumeSeek = (e: React.MouseEvent<HTMLDivElement>) => {
    e.stopPropagation();
    if (!onVolumeChange) return;
    const rect = e.currentTarget.getBoundingClientRect();
    const ratio = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
    onVolumeChange(Math.round(ratio * 200) / 200);
  };

  const handleVolumeKeyDown = (e: React.KeyboardEvent) => {
    if (!onVolumeChange) return;
    const next = adjustVolumeByKey(safeVolume, e.key, e.shiftKey);
    if (next === null) return;
    e.preventDefault();
    e.stopPropagation();
    onVolumeChange(next);
  };

  const handleStartDragging = (e: React.MouseEvent) => {
    if (e.button !== 0) return;
    const target = e.target as HTMLElement;
    if (target.closest('button, input, [role="button"], a, .no-drag')) return;
    try {
      getCurrentWindow().startDragging();
    } catch {}
  };

  const handleSeekClick = (e: React.MouseEvent<HTMLDivElement>) => {
    if (!onSeek || effectiveDuration <= 0) return;
    const rect = e.currentTarget.getBoundingClientRect();
    const clickX = e.clientX - rect.left;
    const ratio = Math.max(0, Math.min(1, clickX / rect.width));
    onSeek(ratio * effectiveDuration);
  };

  return (
    <div
      ref={rootRef}
      className="w-full h-full min-w-[440px] min-h-[72px] bg-[#07070a] border border-white/15 text-white select-none flex flex-col justify-between overflow-hidden relative shadow-2xl cursor-move"
      data-tauri-drag-region="true"
      onMouseDown={handleStartDragging}
      onDoubleClick={onRestoreFull}
      style={{ WebkitAppRegion: 'drag' } as any}
    >
      {/* Top Edge Progress Seekbar */}
      <div
        className="w-full h-[3px] hover:h-[5px] bg-white/10 overflow-hidden cursor-pointer transition-all relative no-drag z-30 group"
        onClick={handleSeekClick}
        style={{ WebkitAppRegion: 'no-drag' } as any}
        title={`${isVi ? 'Tua nhạc' : 'Seek'}: ${formatTime(resolvedCurrentTime)} / ${formatTime(effectiveDuration)}`}
      >
        <div
          className="h-full"
          style={{ ...smoothProgress.fillStyle, backgroundColor: accentColor }}
        />
      </div>

      {/* Dynamic Island Notification Overlay (Voice Invite / Social Alert while pinned) */}
      {incomingVoiceInvite ? (
        <div
          className="absolute inset-x-0 bottom-0 top-[3px] z-40 bg-[#071610]/95 backdrop-blur-md px-3 flex items-center justify-between gap-2.5 no-drag animate-in fade-in duration-150"
          style={{ WebkitAppRegion: 'no-drag' } as any}
        >
          <div className="flex items-center gap-2.5 min-w-0 flex-1">
            <div className="w-9 h-9 rounded-full bg-emerald-500/20 border-2 border-emerald-400/70 flex items-center justify-center shrink-0 overflow-hidden shadow-[0_0_12px_rgba(16,185,129,0.45)] animate-pulse">
              {incomingVoiceInvite.fromUserAvatar ? (
                <img
                  src={incomingVoiceInvite.fromUserAvatar}
                  alt={incomingVoiceInvite.fromUserName}
                  referrerPolicy="no-referrer"
                  className="w-full h-full object-cover"
                />
              ) : (
                <Phone className="w-4 h-4 text-emerald-400" />
              )}
            </div>
            <div className="min-w-0 flex-1 leading-tight">
              <div className="text-xs font-bold text-white truncate">
                {incomingVoiceInvite.fromUserName}
              </div>
              <div className="text-[10px] text-emerald-300 truncate font-medium mt-0.5">
                {incomingVoiceInvite.isDmCall
                  ? isVi
                    ? 'Đang gọi thoại riêng cho bạn...'
                    : 'Incoming private voice call...'
                  : isVi
                  ? `Mời vào phòng ${incomingVoiceInvite.channelName || 'thoại'}`
                  : `Invited to ${incomingVoiceInvite.channelName || 'voice'}`}
              </div>
            </div>
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              onClick={(e) => {
                e.stopPropagation();
                onAcceptVoiceInvite?.();
              }}
              className="h-8 px-3 rounded-full bg-emerald-500 hover:bg-emerald-400 text-black text-[11px] font-bold flex items-center gap-1 shadow-md cursor-pointer transition-colors"
              title={isVi ? 'Tham gia phòng thoại ngay' : 'Join voice channel'}
            >
              <Phone className="w-3.5 h-3.5" />
              <span>{isVi ? 'Vào' : 'Join'}</span>
            </button>
            <button
              type="button"
              onClick={(e) => {
                e.stopPropagation();
                onDeclineVoiceInvite?.();
              }}
              className="w-8 h-8 rounded-full bg-rose-500/20 hover:bg-rose-500 text-rose-300 hover:text-white border border-rose-500/40 flex items-center justify-center cursor-pointer transition-colors"
              title={isVi ? 'Từ chối' : 'Decline'}
            >
              <PhoneOff className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>
      ) : socialToast ? (
        <div
          onClick={(e) => {
            e.stopPropagation();
            onClickSocialToast?.();
          }}
          className="absolute inset-x-0 bottom-0 top-[3px] z-40 bg-[#0b0d17]/95 backdrop-blur-md px-3 flex items-center justify-between gap-2.5 no-drag cursor-pointer hover:bg-[#111424] transition-colors animate-in fade-in duration-150"
          style={{ WebkitAppRegion: 'no-drag' } as any}
          title={isVi ? 'Bấm để mở Spy Jam' : 'Click to open Spy Jam'}
        >
          <div className="flex items-center gap-2.5 min-w-0 flex-1">
            <div className="w-8 h-8 rounded-full bg-white/[0.08] border border-white/[0.12] flex items-center justify-center shrink-0 overflow-hidden">
              {socialToast.avatar ? (
                <img
                  src={socialToast.avatar}
                  alt={socialToast.title}
                  referrerPolicy="no-referrer"
                  className="w-full h-full object-cover"
                />
              ) : (
                <MessageCircle className="w-4 h-4 text-zinc-200" />
              )}
            </div>
            <div className="min-w-0 flex-1 leading-tight">
              <div className="text-xs font-bold text-white truncate">{socialToast.title}</div>
              <div className="text-[10px] text-zinc-300 truncate mt-0.5">{socialToast.body}</div>
            </div>
          </div>

          <button
            type="button"
            onClick={(e) => {
              e.stopPropagation();
              onDismissSocialToast?.();
            }}
            className="w-6 h-6 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 shrink-0 cursor-pointer"
            title={isVi ? 'Ẩn' : 'Dismiss'}
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      ) : null}

      {/* Main Bar Content Row */}
      <div 
        className="flex items-center justify-between px-3.5 py-1.5 flex-1 min-w-0 gap-3 cursor-move relative"
        data-tauri-drag-region="true"
        style={{ WebkitAppRegion: 'drag' } as any}
        onMouseDown={handleStartDragging}
      >
        {/* Left: Thumbnail + Track Details */}
        <div 
          className="flex items-center gap-2 min-w-[115px] flex-1 overflow-hidden"
          data-tauri-drag-region="true"
          style={{ WebkitAppRegion: 'drag' } as any}
        >
          {/* Cover Thumbnail */}
          <div className="w-10 h-10 rounded-lg overflow-hidden bg-black/60 border border-white/10 shrink-0 shadow relative">
            {currentTrack?.cover_art ? (
              <img
                src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                alt={currentTrack.title}
                referrerPolicy="no-referrer"
                onError={(e) => handleImageError(e, currentTrack.path_or_url || currentTrack.id)}
                className="w-full h-full object-cover"
              />
            ) : (
              <div className="w-full h-full flex items-center justify-center text-zinc-600">
                <Music className="w-5 h-5" />
              </div>
            )}
          </div>

          {/* Title & Artist with Smooth Hover-Only Marquee */}
          <div 
            className="flex flex-col justify-center overflow-hidden min-w-0 flex-1 leading-tight no-drag cursor-pointer"
            style={{ WebkitAppRegion: 'no-drag' } as any}
          >
            <HoverMarqueeText
              text={currentTrack?.title || (isVi ? 'Chưa chọn bài hát' : 'No track selected')}
              className="text-xs font-bold text-white tracking-tight"
            />
            <div className="flex items-center text-[10px] text-zinc-400 mt-0.5 min-w-0 font-mono">
              <span className="truncate min-w-0 flex-1" title={currentTrack?.artist || 'Spytify'}>
                {currentTrack?.artist || 'Spytify'}
              </span>
            </div>
          </div>
        </div>

        {/* Center: Playback Controls (clean flex column so it never collides with volume/actions) */}
        <div 
          className="flex items-center justify-center gap-1.5 shrink-0 no-drag z-10"
          style={{ WebkitAppRegion: 'no-drag' } as any}
        >
          {/* Previous Track */}
          <button
            type="button"
            onClick={onPrev}
            className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
            title={isVi ? 'Bài trước đó' : 'Previous'}
          >
            <SkipBack className="w-3.5 h-3.5 fill-current" />
          </button>

          {/* Play / Pause */}
          <button
            type="button"
            onClick={onTogglePlay}
            className="spytify-play-btn w-8 h-8 rounded-full flex items-center justify-center text-black bg-white hover:scale-105 active:scale-95 transition-transform shadow-md cursor-pointer mx-0.5"
            title={isPlaying ? (isVi ? 'Tạm dừng' : 'Pause') : (isVi ? 'Phát tiếp' : 'Play')}
          >
            {isPlaying ? (
              <Pause className="w-4 h-4 fill-current text-black" />
            ) : (
              <Play className="w-4 h-4 fill-current text-black ml-0.5" />
            )}
          </button>

          {/* Next Track */}
          <button
            type="button"
            onClick={onNext}
            className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
            title={isVi ? 'Bài tiếp theo' : 'Next'}
          >
            <SkipForward className="w-3.5 h-3.5 fill-current" />
          </button>
        </div>

        {/* Right Section: Volume & Window Action Buttons */}
        <div 
          className="flex items-center gap-1.5 shrink-0 ml-auto z-10 no-drag"
          style={{ WebkitAppRegion: 'no-drag' } as any}
        >
          {/* Volume Control & Interactive Slider */}
          {onVolumeChange && (
            <div 
              data-volume-control="true"
              onKeyDown={handleVolumeKeyDown}
              className="flex items-center gap-1 shrink-0 no-drag pr-0.5"
              style={{ WebkitAppRegion: 'no-drag' } as any}
            >
              <button
                type="button"
                onClick={handleMuteToggle}
                onWheel={(e) => {
                  e.stopPropagation();
                  const delta = safeVolume <= 0.15 ? 0.01 : 0.02;
                  const step = e.deltaY < 0 ? delta : -delta;
                  const next = Math.max(0, Math.min(1, Math.round((safeVolume + step) * 200) / 200));
                  onVolumeChange(next);
                }}
                title={
                  safeVolume === 0
                    ? isVi
                      ? 'Bật âm lượng (Cuộn chuột hoặc ↑/↓ để chỉnh)'
                      : 'Unmute (Scroll or arrow keys to adjust)'
                    : isVi
                    ? `Âm lượng: ${Math.round(safeVolume * 100)}% (Cuộn chuột hoặc ↑/↓ để chỉnh)`
                    : `Volume: ${Math.round(safeVolume * 100)}% (Scroll or arrow keys to adjust)`
                }
                className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-1 focus-visible:ring-white/40"
              >
                {safeVolume === 0 ? (
                  <VolumeX className="w-3.5 h-3.5 text-rose-400" />
                ) : safeVolume < 0.5 ? (
                  <Volume1 className="w-3.5 h-3.5" />
                ) : (
                  <Volume2 className="w-3.5 h-3.5" />
                )}
              </button>

              {/* Volume Slider Bar — always visible for quick mouse & keyboard adjusting */}
              {!isSuperNarrow && (
                <div
                  onClick={handleVolumeSeek}
                  onWheel={(e) => {
                    e.stopPropagation();
                    const delta = safeVolume <= 0.15 ? 0.01 : 0.02;
                    const step = e.deltaY < 0 ? delta : -delta;
                    const next = Math.max(0, Math.min(1, Math.round((safeVolume + step) * 200) / 200));
                    onVolumeChange(next);
                  }}
                  title={
                    isVi
                      ? `Âm lượng: ${Math.round(safeVolume * 100)}% (Kéo, cuộn chuột hoặc phím mũi tên)`
                      : `Volume: ${Math.round(safeVolume * 100)}% (Drag, scroll, or arrow keys)`
                  }
                  className="w-16 sm:w-20 h-4 flex items-center cursor-pointer group/vol relative"
                >
                  <div className="w-full h-[3px] group-hover/vol:h-[5px] group-focus-within/vol:h-[5px] bg-white/20 rounded-full overflow-hidden transition-all">
                    <div
                      className="h-full rounded-full transition-all"
                      style={{ width: `${safeVolume * 100}%`, backgroundColor: accentColor }}
                    />
                  </div>
                  <input
                    type="range"
                    min={0}
                    max={1}
                    step={0.005}
                    value={safeVolume}
                    aria-label={isVi ? 'Âm lượng' : 'Volume'}
                    onKeyDown={handleVolumeKeyDown}
                    onChange={(e) => onVolumeChange(parseFloat(e.target.value))}
                    className="absolute inset-0 w-full h-full opacity-0 cursor-pointer no-drag"
                  />
                </div>
              )}
            </div>
          )}

          {/* Window Action Buttons */}
          <div 
            className="flex items-center gap-1 shrink-0 pl-1 border-l border-white/10 no-drag"
            style={{ WebkitAppRegion: 'no-drag' } as any}
          >
            {/* Restore to full desktop view */}
            <button
              type="button"
              onClick={onRestoreFull}
              className="relative w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
              title={
                unreadCount > 0
                  ? isVi
                    ? `Mở rộng cửa sổ Spytify (${unreadCount} thông báo chưa đọc)`
                    : `Expand Spytify (${unreadCount} unread notifications)`
                  : isVi
                  ? 'Mở rộng cửa sổ Spytify'
                  : 'Expand Spytify'
              }
            >
              <Maximize2 className="w-3.5 h-3.5" />
              {unreadCount > 0 && (
                <span className="absolute -top-0.5 -right-0.5 min-w-[14px] h-[14px] px-0.5 rounded-full bg-rose-500 text-white text-[8px] font-bold flex items-center justify-center leading-none shadow">
                  {unreadCount > 9 ? '9+' : unreadCount}
                </span>
              )}
            </button>

            {/* Close / Hide to Tray */}
            {onClose && (
              <button
                type="button"
                onClick={onClose}
                className="w-7 h-7 rounded-full flex items-center justify-center text-zinc-400 hover:text-white hover:bg-rose-500/20 hover:text-rose-400 transition-colors cursor-pointer"
                title={isVi ? 'Đóng cửa sổ' : 'Close window'}
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
