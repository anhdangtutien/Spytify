import React, { useState, useRef, useEffect, useMemo, useCallback } from 'react';
import { usePlaybackClock } from '../state/usePlaybackClock';
import { 
  Play, Pause, SkipBack, SkipForward, Shuffle, Repeat,
  Volume2, VolumeX, Heart, Music, Sparkles, FolderPlus, Radio, Cast,
  Download, Check, Loader2, Moon, Clock, Minus, Plus, Eye, EyeOff,
  ChevronDown, ChevronUp, Disc, Activity, Sliders, SlidersHorizontal, Headphones, Tv, Pin,
  Laptop, Smartphone, AudioLines, Mic2, ListMusic, Maximize2
} from 'lucide-react';
import { YoutubeIcon, SoundCloudIcon, AudiusIcon, SpytifyBrandLogo } from './Icons';
import { SourceBadge } from './SourceBadge';
import { Track } from '../types';
import { getContrastTextColor, optimizeThumbnailUrl, handleImageError, adjustVolumeByKey } from '../utils/trackUtils';
import { LanguageCode, getTranslation, pickLang } from '../locales/i18n';
import { MarqueeText } from './MarqueeText';
import { fetchLyrics, LyricsData } from '../services/lyricsService';
import { MAX_CUSTOM_SLEEP_MINUTES, formatSleepTimerRemaining } from '../utils/sleepTimer';
import { isTrackLiveStream } from '../utils/playbackTransition';
import { useSmoothProgress } from '../utils/smoothProgress';

interface PlayerBarProps {
  currentTrack: Track | null;
  upcomingTrack?: Track | null;
  previousTrack?: Track | null;
  upcomingModeLabel?: string;
  isPlaying: boolean;
  currentTime?: number;
  duration: number;
  volume: number;
  isFavorite: boolean;
  repeatMode: 'all' | 'one' | 'off';
  isShuffle: boolean;
  onToggleRepeat: () => void;
  onToggleShuffle: () => void;
  onTogglePlay: () => void;
  onPrev: () => void;
  onNext: () => void;
  onSeek: (seconds: number) => void;
  onVolumeChange: (volume: number) => void;
  onToggleFavorite: () => void;
  onAddToAlbum?: () => void;
  onDownload?: (track: Track) => void;
  isDownloading?: boolean;
  onToggleVisualizer: () => void;
  showVisualizer: boolean;
  accentColor?: string;
  themeMode?: 'dark' | 'light';
  recommendMode?: 'fresh' | 'mix' | 'off';
  onCycleRecommendMode?: () => void;
  autoRecommend?: boolean;
  onToggleAutoRecommend?: () => void;
  sleepTimerMinutes?: number | null;
  sleepTimerRemainingSecs?: number | null;
  onSetSleepTimer?: (minutes: number | null) => void;
  crossfadeDuration?: number;
  onUpdateCrossfadeDuration?: (durationSecs: number) => void;
  isCrossfading?: boolean;
  language?: LanguageCode;
  isCompact?: boolean;
  isMinimized?: boolean;
  onMinimize?: () => void;
  onToggleMinimize?: () => void;
  onOpenEqualizer?: () => void;
  isEqualizerActive?: boolean;
  isBackgroundPlayEnabled?: boolean;
  onToggleBackgroundPlay?: () => void;
  onToggleMv?: () => void;
  showMv?: boolean;
  hasLocalVideo?: boolean;
  hasDownloadedAudio?: boolean;
  hasDownloadedVideo?: boolean;
  isMobilePlayerOpen?: boolean;
  onToggleMobilePlayer?: (isOpen: boolean) => void;
  isConnectHostActive?: boolean;
  onToggleConnectHost?: () => void;
  isConnectClientActive?: boolean;
  isHostOnline?: boolean;
  playbackTarget?: 'desktop';
  onToggleConnectClient?: () => void;
  onOpenConnectModal?: () => void;
  onOpenKaraoke?: () => void;
  isKaraokeOpen?: boolean;
  onOpenQueue?: () => void;
  isQueueOpen?: boolean;
  onToggleMiniWidget?: () => void;
  isPinned?: boolean;
}

export const PlayerBar: React.FC<PlayerBarProps> = ({
  currentTrack, upcomingTrack, previousTrack, upcomingModeLabel, isPlaying, currentTime, duration, volume, isFavorite,
  repeatMode, isShuffle, onToggleRepeat, onToggleShuffle,
  onTogglePlay, onPrev, onNext, onSeek, onVolumeChange,
  onToggleFavorite, onAddToAlbum, onDownload, isDownloading = false, onToggleVisualizer, showVisualizer,
  accentColor = '#ff2a55',
  themeMode = 'dark',
  recommendMode = 'fresh',
  onCycleRecommendMode,
  autoRecommend = true,
  onToggleAutoRecommend,
  sleepTimerMinutes = null,
  sleepTimerRemainingSecs = null,
  onSetSleepTimer,
  crossfadeDuration = 5,
  onUpdateCrossfadeDuration,
  isCrossfading = false,
  language = 'vi',
  isCompact = false,
  isMinimized = false,
  onMinimize,
  onToggleMinimize = onMinimize,
  onOpenEqualizer,
  isEqualizerActive = true,
  isBackgroundPlayEnabled = true,
  onToggleBackgroundPlay,
  onToggleMv,
  showMv = false,
  hasLocalVideo = false,
  hasDownloadedAudio = false,
  hasDownloadedVideo = false,
  isMobilePlayerOpen: externalIsMobilePlayerOpen,
  onToggleMobilePlayer,
  isConnectHostActive = false,
  onToggleConnectHost,
  isConnectClientActive = false,
  isHostOnline = false,
  playbackTarget = 'desktop',
  onToggleConnectClient,
  onOpenConnectModal,
  onOpenKaraoke,
  isKaraokeOpen = false,
  onOpenQueue,
  isQueueOpen = false,
  onToggleMiniWidget,
  isPinned = false,
}) => {
  const clockTime = usePlaybackClock();
  const resolvedCurrentTime = typeof currentTime === 'number' ? currentTime : clockTime;
  const [prevVolume, setPrevVolume] = useState(volume || 0.8);
  const [isDragging, setIsDragging] = useState(false);
  const [dragValue, setDragValue] = useState(0);
  useEffect(() => {
    setIsDragging(false);
    setDragValue(0);
  }, [currentTrack?.id]);
  const [isTransitioningBar, setIsTransitioningBar] = useState(false);
  const prevMinimizedRef = useRef(isMinimized);
  useEffect(() => {
    if (prevMinimizedRef.current === isMinimized) return;
    prevMinimizedRef.current = isMinimized;
    setIsTransitioningBar(true);
    const t = setTimeout(() => setIsTransitioningBar(false), 450);
    return () => clearTimeout(t);
  }, [isMinimized]);
  const [showTimerMenu, setShowTimerMenu] = useState(false);
  const [customMinutesInput, setCustomMinutesInput] = useState('');
  const [isPrevHovered, setIsPrevHovered] = useState(false);
  const [isNextHovered, setIsNextHovered] = useState(false);
  const [timelineHover, setTimelineHover] = useState<{ percent: number; time: number; x: number; y: number } | null>(null);
  const [internalIsMobileSheetOpen, setInternalIsMobileSheetOpen] = useState(false);
  const isMobileSheetOpen = externalIsMobilePlayerOpen !== undefined ? externalIsMobilePlayerOpen : internalIsMobileSheetOpen;
  const setIsMobileSheetOpen = (val: boolean | ((prev: boolean) => boolean)) => {
    const nextVal = typeof val === 'function' ? val(isMobileSheetOpen) : val;
    setInternalIsMobileSheetOpen(nextVal);
    onToggleMobilePlayer?.(nextVal);
  };

  // Mobile Synced Lyrics state & real-time sync
  const [mobileLyrics, setMobileLyrics] = useState<LyricsData | null>(null);
  const [isLoadingMobileLyrics, setIsLoadingMobileLyrics] = useState(false);
  const [lyricsSyncOffset, setLyricsSyncOffset] = useState<number>(0);
  const mobileLyricsContainerRef = useRef<HTMLDivElement | null>(null);
  const mobileActiveLineRef = useRef<HTMLDivElement | null>(null);
  const [isUserScrollingMobileLyrics, setIsUserScrollingMobileLyrics] = useState(false);
  const userScrollTimeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  // Sync lyrics offset from localStorage for currentTrack
  useEffect(() => {
    if (!currentTrack) {
      setLyricsSyncOffset(0);
      return;
    }
    const saved = localStorage.getItem(`spytify_lyrics_offset_${currentTrack.id}`);
    if (saved !== null) {
      const parsed = parseFloat(saved);
      setLyricsSyncOffset(isNaN(parsed) ? 0 : parsed);
    } else {
      setLyricsSyncOffset(0);
    }
  }, [currentTrack?.id]);

  // Fetch lyrics when mobile sheet is open (or opened) and currentTrack changes
  const fetchMobileLyrics = useCallback(async () => {
    if (!currentTrack) {
      setMobileLyrics(null);
      return;
    }
    setIsLoadingMobileLyrics(true);
    try {
      const data = await fetchLyrics(currentTrack.title, currentTrack.artist, currentTrack.duration_secs);
      setMobileLyrics(data);
    } catch (e) {
      console.warn('Failed to fetch mobile lyrics:', e);
      setMobileLyrics(null);
    } finally {
      setIsLoadingMobileLyrics(false);
    }
  }, [currentTrack?.id, currentTrack?.title, currentTrack?.artist, currentTrack?.duration_secs]);

  useEffect(() => {
    if (isMobileSheetOpen && currentTrack) {
      fetchMobileLyrics();
    }
  }, [isMobileSheetOpen, currentTrack?.id, fetchMobileLyrics]);

  // Active lyric line index based on currentTime + lyricsSyncOffset
  const activeMobileLyricIndex = useMemo(() => {
    if (!mobileLyrics || !mobileLyrics.synced || !mobileLyrics.lines.length) return -1;
    const lines = mobileLyrics.lines;
    const leadTime = resolvedCurrentTime + lyricsSyncOffset + 0.15;
    for (let i = lines.length - 1; i >= 0; i--) {
      if (leadTime >= lines[i].time) {
        return i;
      }
    }
    return -1;
  }, [mobileLyrics, resolvedCurrentTime, lyricsSyncOffset]);

  // Auto-scroll active lyric line to center of mobile lyrics container
  useEffect(() => {
    if (isUserScrollingMobileLyrics || activeMobileLyricIndex < 0 || !mobileActiveLineRef.current) return;
    try {
      mobileActiveLineRef.current.scrollIntoView({
        behavior: 'smooth',
        block: 'center',
      });
    } catch {}
  }, [activeMobileLyricIndex, isUserScrollingMobileLyrics]);

  const handleMobileLyricsScroll = () => {
    setIsUserScrollingMobileLyrics(true);
    if (userScrollTimeoutRef.current) {
      clearTimeout(userScrollTimeoutRef.current);
    }
    userScrollTimeoutRef.current = setTimeout(() => {
      setIsUserScrollingMobileLyrics(false);
    }, 2800);
  };

  const handleAdjustLyricsOffset = (delta: number) => {
    if (!currentTrack) return;
    const nextOffset = Math.round((lyricsSyncOffset + delta) * 10) / 10;
    setLyricsSyncOffset(nextOffset);
    if (nextOffset === 0) {
      localStorage.removeItem(`spytify_lyrics_offset_${currentTrack.id}`);
    } else {
      localStorage.setItem(`spytify_lyrics_offset_${currentTrack.id}`, nextOffset.toString());
    }
  };

  const handleResetLyricsOffset = () => {
    if (!currentTrack) return;
    setLyricsSyncOffset(0);
    localStorage.removeItem(`spytify_lyrics_offset_${currentTrack.id}`);
  };

  const formatTimerRemaining = () => {
    if (sleepTimerMinutes === null) return '';
    return formatSleepTimerRemaining(sleepTimerMinutes, sleepTimerRemainingSecs, language, true);
  };

  const handleApplyCustomTimer = () => {
    const mins = parseInt(customMinutesInput.trim(), 10);
    if (!isNaN(mins) && mins > 0 && mins <= MAX_CUSTOM_SLEEP_MINUTES) {
      onSetSleepTimer?.(mins);
      setShowTimerMenu(false);
      setCustomMinutesInput('');
    }
  };

  // Time formatter supporting 10h+ mixes (H:MM:SS) while clamping invalid unix timestamps (>360000s / 100h)
  const formatTime = (secs: number) => {
    if (!secs || isNaN(secs) || secs < 0 || secs > 360000) return '0:00';
    const total = Math.floor(secs);
    const h = Math.floor(total / 3600);
    const m = Math.floor((total % 3600) / 60);
    const s = total % 60;
    if (h > 0) {
      return `${h}:${m < 10 ? '0' : ''}${m}:${s < 10 ? '0' : ''}${s}`;
    }
    return `${m}:${s < 10 ? '0' : ''}${s}`;
  };

  const handleMuteToggle = () => {
    if (volume > 0) {
      setPrevVolume(volume);
      onVolumeChange(0);
    } else {
      onVolumeChange(prevVolume || 0.8);
    }
  };

  const handleVolumeKeyDown = (e: React.KeyboardEvent) => {
    const next = adjustVolumeByKey(volume, e.key, e.shiftKey);
    if (next === null) return;
    e.preventDefault();
    e.stopPropagation();
    onVolumeChange(next);
  };

  // Detect true live broadcast (never for local files, recorded sessions, or uninitialized metadata duration)
  const isLive = isTrackLiveStream({
    source: currentTrack?.source,
    title: currentTrack?.title,
    currentTime: resolvedCurrentTime,
    duration,
    trackDurationSecs: currentTrack?.duration_secs,
  });

  // A YouTube track only counts as fully downloaded once its MP4 exists.
  // An audio-only download must still expose the download action for the video.
  const isCurrentTrackDownloaded =
    currentTrack?.source === 'local' ||
    (currentTrack
      ? currentTrack.source === 'youtube'
        ? hasDownloadedVideo
        : hasDownloadedAudio
      : false);
  const canRedownloadVideo = Boolean(
    currentTrack &&
      !hasDownloadedVideo &&
      !hasLocalVideo &&
      (currentTrack.source === 'youtube' || currentTrack.source === 'local')
  );

  // Effective duration: if duration is 0 or unset, fallback immediately to track metadata duration_secs!
  const effectiveDuration = (duration > 0 && duration < 86400)
    ? duration
    : (currentTrack?.duration_secs && currentTrack.duration_secs > 0 && currentTrack.duration_secs < 86400)
      ? currentTrack.duration_secs
      : 0;

  // Clamp display time: never display epoch timestamps (>86400)
  const safeCurrentTime = resolvedCurrentTime > 86400 ? 0 : resolvedCurrentTime;
  const [pendingSeek, setPendingSeek] = useState<{ value: number; expiresAt: number } | null>(null);

  useEffect(() => {
    setPendingSeek(null);
    setIsDragging(false);
  }, [currentTrack?.id]);

  useEffect(() => {
    if (!pendingSeek) return;
    if (Math.abs(safeCurrentTime - pendingSeek.value) <= 1.5) {
      setPendingSeek(null);
      return;
    }
    const remaining = Math.max(0, pendingSeek.expiresAt - Date.now());
    const timer = window.setTimeout(() => setPendingSeek(null), remaining);
    return () => window.clearTimeout(timer);
  }, [pendingSeek, safeCurrentTime]);

  const effectivePendingSeek =
    pendingSeek && Date.now() < pendingSeek.expiresAt ? pendingSeek.value : null;
  const displayTime = isDragging ? dragValue : (effectivePendingSeek ?? safeCurrentTime);
  const isBuffering = !isLive && effectiveDuration <= 0 && isPlaying;
  const safeDuration = effectiveDuration > 0 ? effectiveDuration : 100;
  const smoothProgress = useSmoothProgress({
    trackId: currentTrack?.id ?? null,
    displayTime,
    duration: effectiveDuration,
    isPlaying,
    isDragging: isDragging || effectivePendingSeek !== null,
    isLive,
  });
  const progressPercent = smoothProgress.percent;

  const lastCommitTimeRef = useRef(0);
  const activeScrubPointerRef = useRef<number | null>(null);
  const commitSeek = (v: number) => {
    const now = Date.now();
    if (now - lastCommitTimeRef.current < 80) return;
    lastCommitTimeRef.current = now;
    const clamped = Math.max(0, Math.min(safeDuration, v));
    setIsDragging(false);
    setDragValue(clamped);
    setPendingSeek({ value: clamped, expiresAt: now + 1800 });
    onSeek(clamped);
  };

  const handleSeekFromEvent = (
    e: React.MouseEvent<HTMLElement> | React.TouchEvent<HTMLElement> | React.PointerEvent<HTMLElement>,
    commit: boolean
  ) => {
    if (safeDuration <= 0) return;
    const target = e.currentTarget as HTMLElement;
    const rect = target.getBoundingClientRect();
    if (rect.width <= 0) return;

    let clientX = 0;
    if ('touches' in e && e.touches.length > 0) {
      clientX = e.touches[0].clientX;
    } else if ('changedTouches' in e && e.changedTouches.length > 0) {
      clientX = e.changedTouches[0].clientX;
    } else if ('clientX' in e) {
      clientX = e.clientX;
    } else {
      return;
    }

    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    const targetTime = ratio * safeDuration;

    if (commit) {
      commitSeek(targetTime);
    } else {
      setIsDragging(true);
      setDragValue(targetTime);
    }
  };

  const updateTimelineHover = (e: React.MouseEvent<HTMLElement> | React.PointerEvent<HTMLElement>) => {
    if (safeDuration <= 0) return;
    const rect = e.currentTarget.getBoundingClientRect();
    if (rect.width <= 0) return;
    const ratio = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
    setTimelineHover({
      percent: ratio * 100,
      time: ratio * effectiveDuration,
      x: Math.max(rect.left + 20, Math.min(rect.right - 20, e.clientX)),
      y: rect.top,
    });
  };

  const scrubBarProps =
    !isLive && effectiveDuration > 0
      ? {
          onPointerDown: (e: React.PointerEvent<HTMLElement>) => {
            if (e.button !== 0 && e.pointerType === 'mouse') return;
            e.preventDefault();
            activeScrubPointerRef.current = e.pointerId;
            try {
              e.currentTarget.setPointerCapture(e.pointerId);
            } catch {}
            handleSeekFromEvent(e, false);
            updateTimelineHover(e);
          },
          onPointerMove: (e: React.PointerEvent<HTMLElement>) => {
            updateTimelineHover(e);
            if (activeScrubPointerRef.current !== e.pointerId) return;
            handleSeekFromEvent(e, false);
          },
          onPointerUp: (e: React.PointerEvent<HTMLElement>) => {
            if (activeScrubPointerRef.current !== e.pointerId) return;
            activeScrubPointerRef.current = null;
            try {
              e.currentTarget.releasePointerCapture(e.pointerId);
            } catch {}
            handleSeekFromEvent(e, true);
          },
          onPointerCancel: (e: React.PointerEvent<HTMLElement>) => {
            if (activeScrubPointerRef.current !== e.pointerId) return;
            activeScrubPointerRef.current = null;
            setIsDragging(false);
          },
        }
      : {
          onPointerMove: updateTimelineHover,
        };

  const getSourceBadge = (source: string) => {
    if (isLive) {
      return (
        <SourceBadge
          kind="live"
          label="LIVE"
          pressed={source === 'youtube' ? showMv : undefined}
          onClick={onToggleMv && source === 'youtube' ? onToggleMv : undefined}
          title={
            onToggleMv && source === 'youtube'
              ? showMv
                ? language === 'vi'
                  ? 'Đang xem live stream • Nhấn để thu nhỏ'
                  : 'Watching live stream • Click to minimize'
                : language === 'vi'
                ? 'Nhấn để xem live stream'
                : 'Click to watch live stream'
              : undefined
          }
        />
      );
    }

    switch (source) {
      case 'youtube':
        return (
          <SourceBadge
            kind="youtube"
            label={showMv ? 'YT • MV' : 'YT STREAM'}
            icon={showMv ? <Tv className="w-2.5 h-2.5" /> : <YoutubeIcon className="w-2.5 h-2.5" />}
            onClick={onToggleMv}
            pressed={showMv}
            title={
              language === 'vi'
                ? showMv
                  ? 'Đang phát Video MV • Nhấn để thu nhỏ'
                  : 'Nguồn YouTube • Nhấn để xem Video MV'
                : showMv
                ? 'Playing Music Video • Click to minimize'
                : 'YouTube Stream • Click to watch Music Video'
            }
          />
        );
      case 'soundcloud':
        return (
          <SourceBadge
            kind="soundcloud"
            label="SOUNDCLOUD"
            icon={<SoundCloudIcon className="w-2.5 h-2.5" />}
          />
        );
      case 'audius':
        return (
          <SourceBadge kind="audius" label="AUDIUS" icon={<AudiusIcon className="w-2.5 h-2.5" />} />
        );
      case 'catalog':
        return (
          <SourceBadge
            kind="spytify"
            label="SPYTIFY"
            icon={
              <SpytifyBrandLogo
                className="w-3 h-3 rounded-[3px]"
                iconClassName="w-full h-full"
                accentColor={accentColor}
                themeMode={themeMode}
              />
            }
            onClick={hasLocalVideo && onToggleMv ? onToggleMv : undefined}
            pressed={showMv}
            title={showMv ? 'Đang phát video Spytify • Nhấn để thu nhỏ' : 'Video Spytify • Nhấn để mở'}
          />
        );
      default:
        return (
          <SourceBadge
            kind="lossless"
            label="LOSSLESS"
            icon={hasLocalVideo ? <Tv className="w-2.5 h-2.5" /> : undefined}
            onClick={hasLocalVideo && onToggleMv ? onToggleMv : undefined}
            pressed={showMv}
            title={
              hasLocalVideo && onToggleMv
                ? showMv
                  ? pickLang(language, {
                      vi: 'Đang phát Video Lossless • Nhấn để thu nhỏ',
                      en: 'Playing Lossless Video • Click to minimize',
                      ja: 'Lossless ビデオ再生中 • クリックで最小化',
                      zh: '正在播放 Lossless 视频 • 点击最小化',
                      ko: 'Lossless 비디오 재생 중 • 클릭하여 최소화',
                    })
                  : pickLang(language, {
                      vi: 'Video Lossless • Nhấn để mở lại khung hình',
                      en: 'Lossless Video • Click to watch video',
                      ja: 'Lossless ビデオ • クリックして映像を表示',
                      zh: 'Lossless 视频 • 点击查看视频画面',
                      ko: 'Lossless 비디오 • 클릭하여 영상 보기',
                    })
                : undefined
            }
          />
        );
    }
  };

  return (
    <>
    <footer
      data-tour="playerbar"
      style={{
        height: isMinimized ? '32px' : isCompact ? '52px' : '88px',
        transition: 'height 420ms cubic-bezier(0.22, 1, 0.36, 1)',
        willChange: 'height',
        // Force the bar into its own compositing layer so embedded video/iframe
        // surfaces can never paint above it (WebKit/WebView video overlay quirk).
        transform: 'translateZ(0)',
        isolation: 'isolate',
      }}
      className={`bg-[#060608] border-t border-[#14141a] select-none z-[110] relative flex-shrink-0 ${
        isMinimized || isTransitioningBar ? 'overflow-hidden' : 'overflow-visible'
      }`}
    >
      {/* Layer 1: Minimized Bar (trượt đẩy dọc mượt khi thu gọn & mở rộng) */}
      <div
        onClick={isMinimized ? onToggleMinimize : undefined}
        style={{
          transform: isMinimized ? 'translateY(0%)' : 'translateY(-100%)',
          opacity: isMinimized ? 1 : 0,
          transition: isMinimized
            ? 'transform 420ms cubic-bezier(0.22, 1, 0.36, 1) 40ms, opacity 240ms ease 80ms, background-color 200ms ease'
            : 'transform 360ms cubic-bezier(0.22, 1, 0.36, 1), opacity 180ms ease, background-color 200ms ease',
          willChange: 'transform, opacity',
        }}
        className={`absolute top-0 inset-x-0 h-8 px-4 flex items-center justify-between cursor-pointer group/minibar hover:bg-[#0c0c12] text-xs ${
          isMinimized ? 'pointer-events-auto z-20' : 'pointer-events-none z-0'
        }`}
      >
        <div className="flex items-center gap-2 max-w-[75%] min-w-0 flex-1">
          <Disc
            className={`w-3.5 h-3.5 flex-shrink-0 ${isPlaying ? 'animate-spin' : 'text-[#666]'}`}
            style={{ color: isPlaying ? accentColor : undefined }}
          />
          <div className="min-w-0 flex-1 overflow-hidden">
            <MarqueeText
              text={currentTrack ? `${currentTrack.title} — ${currentTrack.artist}` : getTranslation(language, 'player.noTrack')}
              className="text-xs font-medium text-zinc-300 group-hover/minibar:text-white"
            />
          </div>
        </div>

        <div className="flex items-center gap-1.5 text-[11px] font-medium text-zinc-400 group-hover/minibar:text-white transition-colors shrink-0">
          <span className="hidden sm:inline">{getTranslation(language, 'player.openBar')}</span>
          <ChevronUp className="w-3.5 h-3.5" />
        </div>
      </div>

      {/* Layer 2: Full Player Bar Controls (đẩy lên từ đáy khi mở, đẩy xuống đáy khi thu gọn) */}
      <div
        style={{
          transform: isMinimized ? 'translateY(100%)' : 'translateY(0%)',
          opacity: isMinimized ? 0 : 1,
          transition: isMinimized
            ? 'transform 420ms cubic-bezier(0.22, 1, 0.36, 1), opacity 240ms ease 60ms'
            : 'transform 420ms cubic-bezier(0.22, 1, 0.36, 1), opacity 240ms ease 40ms',
          willChange: 'transform, opacity',
        }}
        className={`absolute bottom-0 inset-x-0 ${isCompact ? 'h-[52px]' : 'h-[88px]'} flex items-center justify-between gap-2 ${
          isCompact
            ? 'px-2 sm:px-3 min-[1150px]:grid min-[1150px]:grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] min-[1150px]:items-center min-[1150px]:gap-3'
            : 'px-3 sm:px-6 min-[1360px]:grid min-[1360px]:grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] min-[1360px]:items-center min-[1360px]:gap-4'
        } ${
          isMinimized ? 'pointer-events-none' : 'pointer-events-auto'
        }`}
      >
      {/* Sleek Top-Edge Progress Bar in Compact Mode */}
      {isCompact && (
        <div
          {...scrubBarProps}
          onPointerLeave={() => {
            if (activeScrubPointerRef.current === null) setTimelineHover(null);
          }}
          className="absolute -top-1.5 left-0 right-0 h-3.5 pt-1.5 cursor-pointer group/compact-seek z-20 touch-none select-none"
        >
          {timelineHover && (
            <div
              className="fixed -translate-x-1/2 -translate-y-full px-1.5 py-0.5 rounded-md text-[10px] font-mono pointer-events-none z-[999] whitespace-nowrap shadow-lg"
              style={{
                left: timelineHover.x,
                top: timelineHover.y - 4,
                backgroundColor: themeMode === 'light' ? '#0f172a' : '#ffffff',
                color: themeMode === 'light' ? '#ffffff' : '#0f172a',
              }}
            >
              {formatTime(timelineHover.time)}
            </div>
          )}
          <div className="w-full h-[3px] group-hover/compact-seek:h-[6px] transition-[height] duration-150 bg-[#181822] overflow-hidden">
            <div
              className="h-full pointer-events-none"
              style={{
                ...smoothProgress.fillStyle,
                backgroundColor: accentColor,
                boxShadow: `0 0 8px ${accentColor}`,
              }}
            />
          </div>
        </div>
      )}

      {/* Left: Track Info — Spy Minimalist style */}
      <div className="flex items-center gap-1.5 sm:gap-2 flex-1 min-w-[88px] max-w-[180px] sm:max-w-[230px] md:max-w-[270px] lg:max-w-[300px] xl:max-w-[320px] justify-self-start min-[1150px]:w-full z-10 overflow-hidden">
        {currentTrack ? (
          <>
            <div
              onClick={() => {
                if (typeof window !== 'undefined' && window.innerWidth < 640) {
                  setIsMobileSheetOpen(true);
                }
              }}
              className="group/track-info flex items-center gap-1.5 sm:gap-2.5 flex-1 min-w-0 cursor-pointer sm:cursor-default"
            >
              <div className={`${isCompact ? 'w-8 h-8 rounded-md' : 'w-12 h-12 rounded-lg'} overflow-hidden bg-[#101014] flex-shrink-0 border border-[#202028] relative group shadow-sm transition-all`}>
                {currentTrack.cover_art ? (
                  <img
                    src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id, 'thumb')}
                    alt={currentTrack.title}
                    referrerPolicy="no-referrer"
                    onError={(e) => handleImageError(e, currentTrack.path_or_url || currentTrack.id)}
                    decoding="async"
                    className="w-full h-full object-cover"
                  />
                ) : (
                  <div className="w-full h-full flex items-center justify-center bg-[#101014] text-[#666]">
                    <Music className={`${isCompact ? 'w-3.5 h-3.5' : 'w-5 h-5'} text-[var(--accent-color, #ff2a55)]/70`} />
                  </div>
                )}
              </div>
              <div className="flex flex-col justify-center overflow-hidden pr-1 flex-1 min-w-0">
                <MarqueeText
                  text={currentTrack.title}
                  wrapperClassName="leading-none"
                  className={`${isCompact ? 'text-[11px]' : 'text-xs'} font-bold tracking-tight leading-none`}
                  style={{ color: themeMode === 'light' ? '#0f172a' : '#ffffff' }}
                />
                <MarqueeText
                  text={currentTrack.artist}
                  wrapperClassName="leading-none -mt-0.5"
                  className={`${isCompact ? 'text-[10px]' : 'text-[11px]'} leading-none`}
                  style={{ color: themeMode === 'light' ? '#64748b' : '#8e8e9f' }}
                />
              </div>
            </div>
            <div className="flex items-center gap-0.5 sm:gap-1 flex-shrink-0">
              <button
                onClick={onToggleFavorite}
                className={`p-1.5 rounded-full transition-colors cursor-pointer ${
                  isFavorite ? 'text-[var(--accent-color,#ff2a55)]' : 'text-[#555] hover:text-white'
                }`}
                title={isFavorite ? getTranslation(language, 'toast.favoriteRemoved') : getTranslation(language, 'toast.favoriteAdded')}
              >
                <Heart className={`w-3.5 h-3.5 ${isFavorite ? 'fill-current' : ''}`} />
              </button>

              {onAddToAlbum && (
                <button
                  onClick={onAddToAlbum}
                  title={getTranslation(language, 'player.addToAlbum')}
                  className="hidden md:flex p-1.5 rounded-full text-[#555] hover:text-[var(--accent-color, #ff2a55)] hover:bg-[#161620] transition-colors cursor-pointer"
                >
                  <FolderPlus className="w-4 h-4" />
                </button>
              )}

              {onDownload && (
                <button
                  onClick={() => onDownload(currentTrack)}
                  disabled={isDownloading || (isCurrentTrackDownloaded && !canRedownloadVideo)}
                  title={
                    isCurrentTrackDownloaded
                      ? canRedownloadVideo
                        ? pickLang(language, {
                            vi: 'Đã tải âm thanh — Nhấn để tải lại / thêm video MP4',
                            en: 'Audio saved — Click to re-download / add MP4 video',
                            ja: '音声保存済み — クリックしてMP4動画を追加',
                            zh: '已下载音频 — 点击重新下载 / 添加 MP4 视频',
                            ko: '오디오 저장됨 — 클릭하여 MP4 동영상 추가',
                          })
                        : getTranslation(language, 'download.downloaded')
                      : isDownloading
                      ? getTranslation(language, 'download.downloading')
                      : getTranslation(language, 'download.downloadBtn')
                  }
                  className={`hidden md:flex p-1.5 rounded-full transition-all cursor-pointer ${
                    isCurrentTrackDownloaded
                      ? 'text-emerald-400 bg-emerald-500/10 hover:bg-emerald-500/20'
                      : isDownloading
                      ? 'text-[var(--accent-color, #ff2a55)] animate-pulse'
                      : 'text-[#555] hover:text-[var(--accent-color, #ff2a55)] hover:bg-[#161620]'
                  }`}
                >
                  {isDownloading ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : (isCurrentTrackDownloaded) ? (
                    <Check className="w-4 h-4" />
                  ) : (
                    <Download className="w-4 h-4" />
                  )}
                </button>
              )}
            </div>
          </>
        ) : (
          <div className="flex items-center gap-2.5 text-xs text-[#555]">
            <div className={`${isCompact ? 'w-8 h-8 rounded-md' : 'w-12 h-12 rounded-lg'} bg-[#0e0e12] border border-[#181820] flex items-center justify-center flex-shrink-0`}>
              <Music className={`${isCompact ? 'w-3.5 h-3.5' : 'w-5 h-5'} text-[#333]`} />
            </div>
            <span className="text-[11px] truncate">{getTranslation(language, 'player.noTrack')}</span>
          </div>
        )}
      </div>

      {/* Center: Controls + Spy Seekbar (flex flow when compact/narrow; symmetric grid center when spacious) */}
      <div className={`flex items-center justify-center shrink-0 justify-self-center z-20 pointer-events-auto transition-all ${
        isCompact 
          ? 'gap-1.5 sm:gap-2.5 whitespace-nowrap' 
          : 'flex-col gap-1.5 flex-1 max-w-[440px] min-[1360px]:w-[380px] 2xl:w-[440px] px-2'
      }`}>
        <div className={`flex items-center ${isCompact ? 'gap-2 sm:gap-3.5' : 'gap-6'}`}>
          <button
            onClick={onToggleShuffle}
            title={getTranslation(language, 'player.shuffle')}
            style={isShuffle ? { color: accentColor } : undefined}
            className={`hidden sm:inline-flex transition-colors cursor-pointer ${
              isShuffle ? '' : 'text-[#666] hover:text-white'
            }`}
          >
            <Shuffle className="w-3.5 h-3.5" />
          </button>

          {/* Prev Button with Previous Song Pop-up */}
          <div 
            className="hidden sm:flex relative group/prev items-center"
            onMouseEnter={() => setIsPrevHovered(true)}
            onMouseLeave={() => setIsPrevHovered(false)}
          >
            <button 
              onClick={onPrev} 
              className="text-[#888] hover:text-white transition-colors cursor-pointer p-1"
            >
              <SkipBack className="w-4 h-4 fill-current" />
            </button>

            {/* Previous Track Preview Pop-up */}
            <div 
              className={`absolute bottom-full mb-3 left-0 sm:left-1/2 sm:-translate-x-1/2 w-64 p-3 rounded-xl bg-[#0c0c12]/95 backdrop-blur-md border shadow-2xl transition-all duration-200 z-50 flex flex-col gap-2 ${
                isPrevHovered ? 'opacity-100 pointer-events-auto scale-100' : 'opacity-0 pointer-events-none scale-95'
              }`}
              style={{
                borderColor: `${accentColor}40`,
                boxShadow: `0 8px 30px rgba(0,0,0,0.8), 0 0 14px ${accentColor}25`
              }}
            >
              <div className="flex items-center justify-between border-b border-[#1c1c28] pb-1.5">
                <span className="text-[10px] font-mono font-bold uppercase tracking-wider flex items-center gap-1.5" style={{ color: accentColor }}>
                  <SkipBack className="w-3 h-3 fill-current" />
                  {language === 'vi' ? 'Bài trước đó' : 'Previous Track'}
                </span>
                <span className="text-[9px] font-mono px-1.5 py-0.5 rounded bg-[#161622] text-[#88889f]">
                  {language === 'vi' ? 'Lịch sử phát' : 'History'}
                </span>
              </div>

              {previousTrack ? (
                <div className="flex items-center gap-2.5">
                  <div className="w-10 h-10 rounded-lg overflow-hidden bg-[#161620] flex-shrink-0 border border-[#222]">
                    {previousTrack.cover_art ? (
                      <img
                        src={optimizeThumbnailUrl(previousTrack.cover_art, previousTrack.path_or_url || previousTrack.id, 'thumb')}
                        alt={previousTrack.title}
                        referrerPolicy="no-referrer"
                        onError={(e) => handleImageError(e, previousTrack.path_or_url || previousTrack.id)}
                        className="w-full h-full object-cover"
                      />
                    ) : (
                      <div className="w-full h-full flex items-center justify-center text-[#555]">
                        <Music className="w-4 h-4" />
                      </div>
                    )}
                  </div>
                  <div className="overflow-hidden flex-1">
                    <p className="text-xs font-bold text-white truncate" title={previousTrack.title}>
                      {previousTrack.title}
                    </p>
                    <p className="text-[10px] text-[#8e8e9f] truncate">
                      {previousTrack.artist}
                    </p>
                  </div>
                  <button
                    onClick={onPrev}
                    style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                    className="p-1.5 rounded-lg text-white hover:scale-105 transition-transform flex-shrink-0 cursor-pointer"
                    title={language === 'vi' ? 'Phát bài này' : 'Play this track'}
                  >
                    <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                  </button>
                </div>
              ) : (
                <div className="space-y-1">
                  <p className="text-xs font-semibold text-white">
                    {language === 'vi' ? 'Đầu danh sách phát' : 'Start of Playlist'}
                  </p>
                  <p className="text-[11px] text-[#8e8e9f]">
                    {language === 'vi' ? 'Bấm để phát lại từ đầu bài hiện tại' : 'Click to replay current track from start'}
                  </p>
                </div>
              )}
            </div>
          </div>
          <button
            onClick={onTogglePlay}
            disabled={!currentTrack}
            title={isPlaying ? getTranslation(language, 'player.pause') : getTranslation(language, 'player.play')}
            className={`${isCompact ? 'w-8 h-8' : 'w-10 h-10'} rounded-full flex items-center justify-center transition-transform shadow-md ${
              currentTrack
                ? 'spytify-play-btn bg-white text-black hover:scale-105 active:scale-95 cursor-pointer'
                : 'bg-zinc-800 text-zinc-500 cursor-not-allowed opacity-50'
            }`}
          >
            {isPlaying ? (
              <Pause className={`${isCompact ? 'w-3.5 h-3.5' : 'w-4 h-4'} fill-current`} />
            ) : (
              <Play className={`${isCompact ? 'w-3.5 h-3.5' : 'w-4 h-4'} fill-current ml-0.5`} />
            )}
          </button>

          {/* Next Button with Upcoming Song Pop-up */}
          <div 
            className="relative group/next flex items-center"
            onMouseEnter={() => setIsNextHovered(true)}
            onMouseLeave={() => setIsNextHovered(false)}
          >
            <button 
              onClick={onNext} 
              className="text-[#888] hover:text-white transition-colors cursor-pointer p-1"
            >
              <SkipForward className="w-4 h-4 fill-current" />
            </button>

            {/* Next Track Preview Pop-up */}
            <div 
              className={`absolute bottom-full mb-3 left-0 sm:left-1/2 sm:-translate-x-1/2 w-64 p-3 rounded-xl bg-[#0c0c12]/95 backdrop-blur-md border shadow-2xl transition-all duration-200 z-50 flex flex-col gap-2 ${
                isNextHovered ? 'opacity-100 pointer-events-auto scale-100' : 'opacity-0 pointer-events-none scale-95'
              }`}
              style={{
                borderColor: `${accentColor}40`,
                boxShadow: `0 8px 30px rgba(0,0,0,0.8), 0 0 14px ${accentColor}25`
              }}
            >
              <div className="flex items-center justify-between border-b border-[#1c1c28] pb-1.5">
                <span className="text-[10px] font-mono font-bold uppercase tracking-wider flex items-center gap-1.5" style={{ color: accentColor }}>
                  <SkipForward className="w-3 h-3 fill-current" />
                  {getTranslation(language, 'popup.nextTrack')}
                </span>
                <span className="text-[9px] font-mono px-1.5 py-0.5 rounded bg-[#161622] text-[#88889f] truncate max-w-[120px]">
                  {upcomingModeLabel || (recommendMode === 'fresh' ? getTranslation(language, 'player.modeFresh') : recommendMode === 'mix' ? getTranslation(language, 'player.modeRecommend') : getTranslation(language, 'player.modeDefault'))}
                </span>
              </div>

              {upcomingTrack ? (
                <div className="flex items-center gap-2.5">
                  <div className="w-10 h-10 rounded-lg overflow-hidden bg-[#161620] flex-shrink-0 border border-[#222]">
                    {upcomingTrack.cover_art ? (
                      <img
                        src={optimizeThumbnailUrl(upcomingTrack.cover_art, upcomingTrack.path_or_url || upcomingTrack.id, 'thumb')}
                        alt={upcomingTrack.title}
                        referrerPolicy="no-referrer"
                        onError={(e) => handleImageError(e, upcomingTrack.path_or_url || upcomingTrack.id)}
                        className="w-full h-full object-cover"
                      />
                    ) : (
                      <div className="w-full h-full flex items-center justify-center text-[#555]">
                        <Music className="w-4 h-4" />
                      </div>
                    )}
                  </div>
                  <div className="overflow-hidden flex-1">
                    <p className="text-xs font-bold text-white truncate" title={upcomingTrack.title}>
                      {upcomingTrack.title}
                    </p>
                    <p className="text-[10px] text-[#8e8e9f] truncate">
                      {upcomingTrack.artist}
                    </p>
                  </div>
                  <button
                    onClick={onNext}
                    style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                    className="p-1.5 rounded-lg text-white hover:scale-105 transition-transform flex-shrink-0 cursor-pointer"
                    title={getTranslation(language, 'popup.playNow')}
                  >
                    <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                  </button>
                </div>
              ) : (
                <div className="space-y-1">
                  <p className="text-xs font-semibold text-white">{getTranslation(language, 'toast.newDiscovery')}</p>
                  <p className="text-[10px] text-[#8e8e9f] leading-snug">
                    {getTranslation(language, 'toast.findingNewTracks')}
                  </p>
                  <button
                    onClick={onNext}
                    style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                    className="w-full mt-1 py-1 rounded-lg text-[10px] font-bold uppercase tracking-wider transition-transform active:scale-95 cursor-pointer"
                  >
                    {getTranslation(language, 'player.next')}
                  </button>
                </div>
              )}
            </div>
          </div>

          <button
            onClick={onToggleRepeat}
            title={repeatMode === 'all' ? getTranslation(language, 'player.repeatAll') : repeatMode === 'one' ? getTranslation(language, 'player.repeatOne') : getTranslation(language, 'player.repeatOff')}
            style={repeatMode !== 'off' ? { color: accentColor } : undefined}
            className={`hidden sm:flex transition-colors cursor-pointer relative items-center justify-center ${
              repeatMode !== 'off' ? '' : 'text-[#666] hover:text-white'
            }`}
          >
            <Repeat className="w-3.5 h-3.5" />
            {repeatMode === 'one' && (
              <span 
                className="absolute -top-1.5 -right-1.5 text-[8px] font-black font-mono rounded-full px-1 leading-tight"
                style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
              >
                1
              </span>
            )}
          </button>

          {/* Compact Mode Inline Time Display directly beside Repeat Button */}
          {isCompact && (
            <div className="hidden sm:flex items-center gap-1 font-mono text-[10px] text-[#8e8e9f] select-none ml-1.5 sm:ml-2 shrink-0 whitespace-nowrap tabular-nums">
              <span className="font-semibold text-white/90">{formatTime(displayTime)}</span>
              <span className="text-[#555]">/</span>
              <span>{isLive ? 'LIVE' : formatTime(effectiveDuration)}</span>
            </div>
          )}
        </div>

        {/* Seekbar Area — Adapts to Live Stream, Buffering, or Regular Track (standard mode) */}
        {!isCompact && (
          isLive ? (
            <div className="w-full flex items-center gap-3 text-xs font-mono">
              <span className="w-10 text-right font-semibold" style={{ color: accentColor }}>{formatTime(safeCurrentTime)}</span>
              <div 
                className="relative flex-1 h-[4px] rounded-full overflow-hidden flex items-center border border-black/5"
                style={{ backgroundColor: themeMode === 'light' ? '#cbd5e1' : '#1f1f28' }}
              >
                <div 
                  className="h-full w-full rounded-full animate-pulse opacity-90" 
                  style={{ background: `linear-gradient(to right, ${accentColor}, #ffffff, ${accentColor})` }}
                />
              </div>
              <SourceBadge
                kind="live"
                label="LIVE"
                onClick={onToggleMv && currentTrack?.source === 'youtube' ? onToggleMv : undefined}
                pressed={currentTrack?.source === 'youtube' ? showMv : undefined}
                title={
                  currentTrack?.source === 'youtube'
                    ? showMv
                      ? language === 'vi'
                        ? 'Đang xem live stream • Nhấn để thu nhỏ'
                        : 'Watching live stream • Click to minimize'
                      : language === 'vi'
                      ? 'Nhấn để xem live stream'
                      : 'Click to watch live stream'
                    : undefined
                }
              />
            </div>
          ) : isBuffering ? (
            <div className="w-full flex items-center gap-3 text-[11px] font-mono">
              <span className="w-9 text-right font-bold" style={{ color: themeMode === 'light' ? '#0f172a' : '#ffffff' }}>
                {formatTime(safeCurrentTime)}
              </span>
              <div 
                className="relative flex-1 h-[4px] rounded-full overflow-hidden border border-black/5"
                style={{ backgroundColor: themeMode === 'light' ? '#cbd5e1' : '#1f1f28' }}
              >
                <div 
                  className="h-full rounded-full transition-all duration-300" 
                  style={{ width: '0%', backgroundColor: accentColor }}
                />
              </div>
              <span className="w-12 text-[10px] truncate" style={{ color: themeMode === 'light' ? '#64748b' : '#888899' }}>{getTranslation(language, 'search.loading')}</span>
            </div>
          ) : (
            <div className="w-full flex items-center gap-3 text-[11px] font-mono">
              <span className="w-9 text-right font-bold text-xs" style={{ color: themeMode === 'light' ? '#0f172a' : '#ffffff' }}>
                {formatTime(displayTime)}
              </span>
              <div
                className="relative flex-1 flex items-center group h-4 cursor-pointer touch-none select-none"
                {...scrubBarProps}
                onPointerLeave={() => {
                  if (activeScrubPointerRef.current === null) setTimelineHover(null);
                }}
              >
                {timelineHover && (
                  <div
                    className="fixed -translate-x-1/2 -translate-y-full px-1.5 py-0.5 rounded-md text-[10px] font-mono pointer-events-none z-[999] whitespace-nowrap shadow-lg"
                    style={{
                      left: timelineHover.x,
                      top: timelineHover.y - 8,
                      backgroundColor: themeMode === 'light' ? '#0f172a' : '#ffffff',
                      color: themeMode === 'light' ? '#ffffff' : '#0f172a',
                    }}
                  >
                    {formatTime(timelineHover.time)}
                  </div>
                )}
                {/* Background track */}
                <div 
                  className="absolute w-full h-[4px] rounded-full group-hover:h-[6px] transition-all overflow-hidden border border-black/5 pointer-events-none"
                  style={{ backgroundColor: themeMode === 'light' ? '#cbd5e1' : '#1f1f28' }}
                >
                  {/* Progress fill */}
                  <div
                    className="h-full rounded-full"
                    style={{ ...smoothProgress.fillStyle, backgroundColor: accentColor }}
                  />
                </div>

                {/* Thumb handle on hover / drag */}
                <div
                  className={`absolute w-3 h-3 rounded-full pointer-events-none -translate-x-1/2 shadow-md border-2 border-white ${
                    isDragging ? 'opacity-100 scale-110' : 'opacity-0 group-hover:opacity-100'
                  }`}
                  style={{
                    left: `${progressPercent}%`,
                    backgroundColor: accentColor,
                    boxShadow: `0 0 10px ${accentColor}`,
                    transition:
                      smoothProgress.smoothMs && smoothProgress.timingFunction
                        ? `left ${smoothProgress.smoothMs}ms ${smoothProgress.timingFunction}, opacity 150ms ease`
                        : 'opacity 150ms ease',
                  }}
                />
              </div>
              <span className="w-9 font-mono text-xs" style={{ color: themeMode === 'light' ? '#64748b' : '#8e8e9f' }}>
                {formatTime(effectiveDuration)}
              </span>
            </div>
          )
        )}
      </div>

      {/* Right: Volume + Utils */}
      <div className={`flex items-center justify-end shrink-0 justify-self-end z-10 ${isCompact ? 'gap-1 sm:gap-1.5' : 'gap-2 sm:gap-3'}`}>
        {/* Mobile Expand Full-Screen Player Sheet Button */}
        <button
          type="button"
          onClick={() => setIsMobileSheetOpen(true)}
          title={getTranslation(language, 'player.openBar')}
          className="sm:hidden p-1.5 rounded-lg text-[#888] hover:text-white hover:bg-[#161622] transition-colors cursor-pointer flex items-center justify-center shrink-0"
        >
          <ChevronUp className="w-4 h-4" />
        </button>

        {/* Desktop Utils Group */}
        <div className={`hidden sm:flex items-center ${isCompact ? 'gap-1 sm:gap-1.5' : 'gap-2 sm:gap-3.5'}`}>
        {/* Unified Audio Settings (Equalizer, Crossfade, Visualizer & Sleep Timer) */}
        {onOpenEqualizer && (
          <button
            onClick={onOpenEqualizer}
            title={
              sleepTimerMinutes !== null
                ? (language === 'vi' ? `Hẹn giờ: ${formatTimerRemaining()} • Cài đặt âm thanh (EQ, Crossfade)` : `Sleep Timer: ${formatTimerRemaining()} • Audio Settings`)
                : (language === 'vi' ? 'Cài đặt âm thanh (EQ, Crossfade, Sóng nhạc, Hẹn giờ)' : 'Audio Settings (EQ, Crossfade, Visualizer, Timer)')
            }
            style={(isEqualizerActive || crossfadeDuration > 0 || showVisualizer || sleepTimerMinutes !== null) ? {
              color: sleepTimerMinutes !== null ? '#fbbf24' : accentColor,
              backgroundColor: sleepTimerMinutes !== null ? '#fbbf2418' : `${accentColor}18`,
              borderColor: sleepTimerMinutes !== null ? '#fbbf2450' : `${accentColor}50`,
              boxShadow: sleepTimerMinutes !== null ? '0 0 10px rgba(251, 191, 36, 0.3)' : `0 0 10px ${accentColor}30`,
            } : undefined}
            className={`p-1.5 rounded-md transition-all cursor-pointer border flex items-center gap-1.5 relative shrink-0 ${
              (isEqualizerActive || crossfadeDuration > 0 || showVisualizer || sleepTimerMinutes !== null)
                ? ''
                : 'text-[#666] hover:text-white border-transparent'
            }`}
          >
            <SlidersHorizontal className="w-4 h-4" />
            {sleepTimerMinutes !== null ? (
              <span className="text-[10px] font-mono font-bold leading-none text-amber-400 flex items-center gap-0.5">
                <Clock className="w-2.5 h-2.5 animate-pulse" />
                {formatTimerRemaining()}
              </span>
            ) : crossfadeDuration > 0 ? (
              <span className="hidden xl:inline text-[10px] font-mono font-bold leading-none">
                {crossfadeDuration}s
              </span>
            ) : null}
            {showVisualizer && (
              <span 
                className="w-1.5 h-1.5 rounded-full"
                style={{ backgroundColor: accentColor }}
              />
            )}
          </button>
        )}

        {/* Karaoke & Synced Lyrics Mode */}
        {onOpenKaraoke && (
          <button
            type="button"
            onClick={onOpenKaraoke}
            title={language === 'vi' ? 'Karaoke & Lời bài hát đồng bộ' : 'Karaoke & Synced Lyrics'}
            style={isKaraokeOpen ? {
              color: accentColor,
              backgroundColor: `${accentColor}20`,
              borderColor: `${accentColor}50`,
              boxShadow: `0 0 10px ${accentColor}30`,
            } : undefined}
            className={`hidden sm:flex p-1.5 rounded-md transition-all cursor-pointer border items-center justify-center shrink-0 ${
              isKaraokeOpen ? '' : 'text-[#666] hover:text-white hover:bg-white/5 border-transparent'
            }`}
          >
            <Mic2 className="w-4 h-4" />
          </button>
        )}

        {/* Playback Queue (Slide-in Drawer) */}
        {onOpenQueue && (
          <button
            type="button"
            data-tour="playerbar-queue-btn"
            onClick={onOpenQueue}
            title={language === 'vi' ? 'Hàng đợi phát nhạc' : 'Playing Queue'}
            style={isQueueOpen ? {
              color: accentColor,
              backgroundColor: `${accentColor}20`,
              borderColor: `${accentColor}50`,
              boxShadow: `0 0 10px ${accentColor}30`,
            } : undefined}
            className={`p-1.5 rounded-md transition-all cursor-pointer border items-center justify-center shrink-0 ${
              isQueueOpen ? '' : 'text-[#666] hover:text-white hover:bg-white/5 border-transparent'
            }`}
          >
            <ListMusic className="w-4 h-4" />
          </button>
        )}

        {/* Floating Mini Player Widget (Always on Top) */}
        {onToggleMiniWidget && (
          <button
            type="button"
            onClick={onToggleMiniWidget}
            title={language === 'vi' ? 'Mini Player nổi (Luôn ghim trên cùng màn hình)' : 'Floating Mini Player (Always on Top)'}
            style={isPinned ? {
              color: '#f59e0b',
              backgroundColor: '#f59e0b20',
              borderColor: '#f59e0b50',
              boxShadow: '0 0 10px rgba(245, 158, 11, 0.35)',
            } : undefined}
            className={`p-1.5 rounded-md transition-all cursor-pointer border flex items-center justify-center shrink-0 ${
              isPinned ? '' : 'text-zinc-300 hover:text-white hover:bg-white/10 border-transparent'
            }`}
          >
            <Pin className={`w-4 h-4 ${isPinned ? 'text-amber-400 fill-amber-400/20' : 'text-zinc-300'}`} />
          </button>
        )}

        {/* Source Badge (Clicking YT STREAM toggles Desktop MV) */}
        {currentTrack && (
          <div className="hidden xl:inline-flex shrink-0">
            {getSourceBadge(currentTrack.source)}
          </div>
        )}

        {/* Volume Slider */}
        {(() => {
          const safeVolume = Math.max(0, Math.min(1, typeof volume === 'number' && !isNaN(volume) ? volume : 0.8));
          return (
            <div
              data-volume-control="true"
              onKeyDown={handleVolumeKeyDown}
              className="flex items-center gap-1 shrink-0"
            >
              <button
                type="button"
                onClick={handleMuteToggle}
                title={safeVolume === 0 ? (language === 'vi' ? 'Bật âm lượng (↑/↓ để chỉnh)' : 'Unmute (Arrow keys to adjust)') : (language === 'vi' ? `Tắt tiếng • ${Math.round(safeVolume * 100)}% (↑/↓ để chỉnh)` : `Mute • ${Math.round(safeVolume * 100)}% (Arrow keys to adjust)`)}
                className="text-[#777] hover:text-white transition-colors cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-1 focus-visible:ring-white/40 rounded"
              >
                {safeVolume === 0 ? <VolumeX className="w-4 h-4" style={{ color: accentColor }} /> : <Volume2 className="w-4 h-4" />}
              </button>
              <div
                title={`${language === 'vi' ? 'Âm lượng' : 'Volume'}: ${Math.round(safeVolume * 100)}% (${language === 'vi' ? 'Kéo, cuộn chuột hoặc phím mũi tên' : 'Drag, scroll, or arrow keys'})`}
                onWheel={(e) => {
                  e.preventDefault();
                  const delta = safeVolume <= 0.15 ? 0.01 : 0.02;
                  const step = e.deltaY < 0 ? delta : -delta;
                  const next = Math.max(0, Math.min(1, Math.round((safeVolume + step) * 200) / 200));
                  onVolumeChange(next);
                }}
                className={`relative flex items-center ${isCompact ? 'w-12 xl:w-16' : 'w-20 xl:w-24'} h-4 group cursor-pointer transition-all`}
              >
                <div 
                  className="absolute w-full h-[4px] rounded-full group-hover:h-[6px] group-focus-within:h-[6px] transition-all overflow-hidden border border-black/5"
                  style={{ backgroundColor: themeMode === 'light' ? '#cbd5e1' : '#1f1f28' }}
                >
                  <div 
                    className="h-full transition-colors rounded-full" 
                    style={{ width: `${safeVolume * 100}%`, backgroundColor: accentColor }} 
                  />
                </div>
                {/* Thumb handle on hover / keyboard focus */}
                <div
                  className="absolute w-2.5 h-2.5 rounded-full opacity-0 group-hover:opacity-100 group-focus-within:opacity-100 transition-opacity pointer-events-none -translate-x-1/2 shadow-md border border-white"
                  style={{ left: `${safeVolume * 100}%`, backgroundColor: accentColor, boxShadow: `0 0 6px ${accentColor}` }}
                />
                <input
                  type="range"
                  min={0}
                  max={1}
                  step={0.005}
                  value={safeVolume}
                  aria-label={getTranslation(language, 'player.volume')}
                  onKeyDown={handleVolumeKeyDown}
                  onChange={(e) => onVolumeChange(parseFloat(e.target.value))}
                  className="absolute w-full opacity-0 h-full cursor-pointer"
                />
              </div>
            </div>
          );
        })()}

        {/* Minimize Button in any view */}
        {(onToggleMinimize || onMinimize) && (
          <button
            type="button"
            onClick={onToggleMinimize || onMinimize}
            title={getTranslation(language, 'player.minimizeBar')}
            className="p-1 sm:p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer flex items-center justify-center shrink-0 border border-white/10 shadow-sm"
          >
            <ChevronDown className="w-4 h-4 text-zinc-300" />
          </button>
        )}
        </div>
      </div>
      </div>
    </footer>

    {/* Mobile Full-Screen Now Playing Sheet */}
    {isMobileSheetOpen && (
      <div
        className={`sm:hidden fixed inset-0 z-[90] flex flex-col justify-between p-5 pt-[calc(env(safe-area-inset-top,0px)+16px)] pb-[calc(env(safe-area-inset-bottom,0px)+20px)] overflow-y-auto ${
          themeMode === 'light' ? 'bg-slate-50 text-slate-900' : 'bg-[#07080d] text-white'
        }`}
      >
        {/* Sheet Header */}
        <div className="flex items-center justify-between">
          <button
            type="button"
            onClick={() => setIsMobileSheetOpen(false)}
            className="p-2 rounded-full bg-white/5 hover:bg-white/10 text-zinc-300 cursor-pointer"
            aria-label="Close"
          >
            <ChevronDown className="w-5 h-5" />
          </button>
          <div className="flex flex-col items-center">
            <span className="text-[9px] font-mono font-bold uppercase tracking-widest" style={{ color: accentColor }}>
              NOW PLAYING
            </span>
            <div className="mt-0.5">{currentTrack ? getSourceBadge(currentTrack.source) : null}</div>
          </div>
          <div className="flex items-center gap-1.5">
            {(onOpenConnectModal || onToggleConnectClient) && (
              <button
                type="button"
                onClick={onOpenConnectModal || onToggleConnectClient}
                className={`p-2 rounded-full cursor-pointer transition-colors ${
                  isConnectClientActive 
                    ? (playbackTarget === 'desktop'
                        ? 'bg-sky-500/20 text-sky-400 border border-sky-500/40'
                        : 'bg-emerald-500/20 text-emerald-400 border border-emerald-500/40')
                    : (isHostOnline ? 'bg-sky-500/20 text-sky-400 border border-sky-500/40 animate-pulse' : 'bg-white/5 text-zinc-400 hover:text-white')
                }`}
                title="Spytify Connect"
              >
                {playbackTarget === 'desktop' ? <Laptop className="w-4 h-4" /> : <Radio className="w-4 h-4" />}
              </button>
            )}
            {onOpenKaraoke && (
              <button
                type="button"
                onClick={() => {
                  setIsMobileSheetOpen(false);
                  onOpenKaraoke();
                }}
                className="p-2 rounded-full bg-white/5 hover:bg-white/10 text-zinc-300 cursor-pointer"
                title={language === 'vi' ? 'Karaoke & Lời bài hát' : 'Karaoke & Lyrics'}
              >
                <Mic2 className="w-4 h-4" />
              </button>
            )}
            {onOpenEqualizer ? (
              <button
                type="button"
                onClick={() => {
                  setIsMobileSheetOpen(false);
                  onOpenEqualizer();
                }}
                className="p-2 rounded-full bg-white/5 hover:bg-white/10 text-zinc-300 cursor-pointer"
                title="EQ"
              >
                <SlidersHorizontal className="w-4 h-4" style={isEqualizerActive ? { color: accentColor } : undefined} />
              </button>
            ) : (
              <div className="w-9" />
            )}
          </div>
        </div>

        {/* Cover Art & Mobile MV Slot */}
        <div className="my-auto py-2 flex flex-col items-center justify-center gap-3">
          {(() => {
            const hasMobileVideo = currentTrack?.source === 'youtube' || ((currentTrack?.source === 'local' || currentTrack?.source === 'catalog') && hasLocalVideo);
            return (
              <>
          <div
            id="mobile-cover-art-slot"
            className={`${
              showMv && hasMobileVideo
                ? 'w-full max-w-[92vw] aspect-video'
                : 'w-64 h-64 max-w-[72vw] max-h-[72vw]'
            } rounded-3xl overflow-hidden border border-white/15 shadow-2xl bg-black flex items-center justify-center transition-all duration-300 relative`}
            style={{ boxShadow: `0 20px 50px rgba(0,0,0,0.7), 0 0 30px ${accentColor}30` }}
          >
            {currentTrack?.cover_art ? (
              <img
                src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                alt={currentTrack.title}
                referrerPolicy="no-referrer"
                onError={(e) => handleImageError(e, currentTrack.path_or_url || currentTrack.id)}
                className={`w-full h-full object-cover transition-opacity duration-300 ${
                  showMv && hasMobileVideo ? 'opacity-0' : 'opacity-100'
                }`}
              />
            ) : (
              <Music className={`w-16 h-16 text-zinc-600 transition-opacity duration-300 ${
                showMv && hasMobileVideo ? 'opacity-0' : 'opacity-100'
              }`} />
            )}
          </div>

          {/* Option: Toggle between Cover Art & Video MV */}
          {hasMobileVideo && onToggleMv && (
            <div className="inline-flex items-center p-1 rounded-full bg-white/10 border border-white/15 backdrop-blur-md z-10 shadow-lg">
              <button
                type="button"
                onClick={() => {
                  if (showMv) onToggleMv();
                }}
                className={`px-3 py-1 rounded-full text-xs font-semibold transition-all cursor-pointer flex items-center gap-1.5 ${
                  !showMv
                    ? 'bg-white text-zinc-900 shadow-md'
                    : 'text-zinc-400 hover:text-white'
                }`}
              >
                <Music className="w-3.5 h-3.5" />
                <span>{language === 'vi' ? 'Ảnh bìa' : 'Artwork'}</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  if (!showMv) onToggleMv();
                }}
                className={`px-3 py-1 rounded-full text-xs font-semibold transition-all cursor-pointer flex items-center gap-1.5 ${
                  showMv
                    ? hasLocalVideo
                      ? 'bg-emerald-500 text-white shadow-md shadow-emerald-500/30'
                      : 'bg-rose-500 text-white shadow-md shadow-rose-500/30'
                    : 'text-zinc-400 hover:text-white'
                }`}
              >
                <Tv className="w-3.5 h-3.5" />
                <span>{hasLocalVideo ? 'LOSSLESS' : language === 'vi' ? 'Video MV' : 'Music Video'}</span>
              </button>
            </div>
          )}
              </>
            );
          })()}
        </div>

        {/* Title, Favorite & Actions */}
        <div className="space-y-4">
          <div className="flex items-center justify-between gap-3">
            <div className="min-w-0 flex-1 overflow-hidden">
              <MarqueeText
                text={currentTrack ? currentTrack.title : getTranslation(language, 'player.noTrack')}
                className="text-lg font-extrabold"
              />
              <p className="text-xs text-zinc-400 truncate mt-0.5">
                {currentTrack ? currentTrack.artist : 'Spytify Hi-Fi'}
              </p>
            </div>
            <button
              type="button"
              onClick={onToggleFavorite}
              className="p-2 rounded-full cursor-pointer flex-shrink-0"
              style={isFavorite ? { color: accentColor } : undefined}
            >
              <Heart className={`w-6 h-6 ${isFavorite ? 'fill-current' : 'text-zinc-400'}`} />
            </button>
          </div>

          {/* Seekbar */}
          <div className="space-y-1.5">
            {isLive ? (
              <div className="flex items-center justify-between text-xs font-mono">
                <span>{formatTime(safeCurrentTime)}</span>
                <span className="px-2 py-0.5 rounded text-[10px] font-bold" style={{ color: accentColor, backgroundColor: `${accentColor}20` }}>
                  LIVE
                </span>
              </div>
            ) : (
              <>
                <div
                  className="relative flex items-center h-8 cursor-pointer touch-none select-none py-2"
                  onPointerDown={(e) => {
                    try { (e.currentTarget as HTMLElement).setPointerCapture?.(e.pointerId); } catch {}
                    handleSeekFromEvent(e, false);
                  }}
                  onPointerMove={(e) => {
                    updateTimelineHover(e);
                    if (isDragging || e.buttons === 1) {
                      handleSeekFromEvent(e, false);
                    }
                  }}
                  onPointerLeave={() => setTimelineHover(null)}
                  onPointerUp={(e) => {
                    handleSeekFromEvent(e, true);
                  }}
                  onPointerCancel={() => {
                    setIsDragging(false);
                  }}
                  onClick={(e) => {
                    // Prevent duplicate seek if pointerUp already handled commit
                    if (isDragging) {
                      handleSeekFromEvent(e, true);
                    }
                  }}
                >
                  {timelineHover && (
                    <div
                      className="fixed -translate-x-1/2 -translate-y-full px-2 py-1 rounded-md text-[10px] font-mono pointer-events-none z-[999] whitespace-nowrap shadow-lg"
                      style={{
                        left: timelineHover.x,
                        top: timelineHover.y - 10,
                        backgroundColor: themeMode === 'light' ? '#0f172a' : '#ffffff',
                        color: themeMode === 'light' ? '#ffffff' : '#0f172a',
                      }}
                    >
                      {formatTime(timelineHover.time)}
                    </div>
                  )}
                  <div className="w-full h-2 rounded-full bg-white/10 overflow-hidden pointer-events-none relative">
                    <div
                      className="h-full rounded-full"
                      style={{ ...smoothProgress.fillStyle, backgroundColor: accentColor }}
                    />
                  </div>
                  {/* Thumb handle */}
                  <div
                    className="absolute w-4 h-4 rounded-full bg-white shadow-lg pointer-events-none -translate-x-1/2"
                    style={{
                      left: `${progressPercent}%`,
                      transform: `translateX(-50%) scale(${isDragging ? 1.3 : 1})`,
                      boxShadow: `0 0 12px ${accentColor}80`,
                      transition:
                        smoothProgress.smoothMs && smoothProgress.timingFunction
                          ? `left ${smoothProgress.smoothMs}ms ${smoothProgress.timingFunction}, transform 150ms ease`
                          : 'transform 150ms ease',
                    }}
                  />
                </div>
                <div className="flex justify-between text-[10px] font-mono text-zinc-400">
                  <span>{formatTime(displayTime)}</span>
                  <span>{formatTime(effectiveDuration)}</span>
                </div>
              </>
            )}
          </div>

          {/* Main Transport Controls */}
          <div className="flex items-center justify-between px-2">
            <button
              type="button"
              onClick={onToggleShuffle}
              className={`p-2 cursor-pointer ${isShuffle ? '' : 'text-zinc-500'}`}
              style={isShuffle ? { color: accentColor } : undefined}
            >
              <Shuffle className="w-5 h-5" />
            </button>
            <button type="button" onClick={onPrev} className="p-2 text-white cursor-pointer">
              <SkipBack className="w-6 h-6 fill-current" />
            </button>
            <button
              type="button"
              onClick={onTogglePlay}
              disabled={!currentTrack}
              className={`w-16 h-16 rounded-full flex items-center justify-center shadow-xl active:scale-95 transition-transform ${
                currentTrack
                  ? 'spytify-play-btn bg-white text-black hover:scale-105 cursor-pointer'
                  : 'bg-zinc-800 text-zinc-500 cursor-not-allowed opacity-50'
              }`}
            >
              {isPlaying ? <Pause className="w-7 h-7 fill-current" /> : <Play className="w-7 h-7 fill-current ml-0.5" />}
            </button>
            <button type="button" onClick={onNext} className="p-2 text-white cursor-pointer">
              <SkipForward className="w-6 h-6 fill-current" />
            </button>
            <button
              type="button"
              onClick={onToggleRepeat}
              className={`p-2 relative cursor-pointer ${repeatMode !== 'off' ? '' : 'text-zinc-500'}`}
              style={repeatMode !== 'off' ? { color: accentColor } : undefined}
            >
              <Repeat className="w-5 h-5" />
              {repeatMode === 'one' && (
                <span className="absolute top-1 right-1 text-[8px] font-black font-mono rounded-full px-1" style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}>
                  1
                </span>
              )}
            </button>
          </div>

          {/* Volume Slider */}
          <div data-volume-control="true" onKeyDown={handleVolumeKeyDown} className="flex items-center gap-3 px-2">
            <button type="button" onClick={handleMuteToggle} className="text-zinc-400 cursor-pointer focus-visible:outline-none focus-visible:ring-1 focus-visible:ring-white/40 rounded">
              {volume === 0 ? <VolumeX className="w-4 h-4" style={{ color: accentColor }} /> : <Volume2 className="w-4 h-4" />}
            </button>
            <div className="relative flex-1 h-4 flex items-center">
              <div className="w-full h-1 rounded-full bg-white/10 overflow-hidden">
                <div className="h-full rounded-full" style={{ width: `${Math.max(0, Math.min(1, volume)) * 100}%`, backgroundColor: accentColor }} />
              </div>
              <input
                type="range"
                min={0}
                max={1}
                step={0.005}
                value={Math.max(0, Math.min(1, volume))}
                aria-label={getTranslation(language, 'player.volume')}
                onKeyDown={handleVolumeKeyDown}
                onChange={(e) => onVolumeChange(parseFloat(e.target.value))}
                className="absolute inset-0 w-full h-full opacity-0 cursor-pointer"
              />
            </div>
          </div>

          {/* Secondary Utility Row */}
          <div className="flex items-center justify-around pt-2 border-t border-white/10 text-xs">
            {onOpenKaraoke && (
              <button
                type="button"
                onClick={() => {
                  setIsMobileSheetOpen(false);
                  onOpenKaraoke();
                }}
                style={isKaraokeOpen ? { color: accentColor } : undefined}
                className={`flex flex-col items-center gap-1 p-2 rounded-xl cursor-pointer ${
                  isKaraokeOpen ? '' : 'text-zinc-400 hover:text-white'
                }`}
              >
                <Mic2 className="w-4 h-4" />
                <span className="text-[10px]">Karaoke</span>
              </button>
            )}
            {onOpenQueue && (
              <button
                type="button"
                onClick={() => {
                  setIsMobileSheetOpen(false);
                  onOpenQueue();
                }}
                style={isQueueOpen ? { color: accentColor } : undefined}
                className={`flex flex-col items-center gap-1 p-2 rounded-xl cursor-pointer ${
                  isQueueOpen ? '' : 'text-zinc-400 hover:text-white'
                }`}
              >
                <ListMusic className="w-4 h-4" />
                <span className="text-[10px]">{language === 'vi' ? 'Hàng đợi' : 'Queue'}</span>
              </button>
            )}
            {onAddToAlbum && (
              <button
                type="button"
                onClick={() => {
                  setIsMobileSheetOpen(false);
                  onAddToAlbum();
                }}
                className="flex flex-col items-center gap-1 p-2 rounded-xl text-zinc-400 cursor-pointer"
              >
                <FolderPlus className="w-4 h-4" />
                <span className="text-[10px]">Album</span>
              </button>
            )}
            {onToggleBackgroundPlay && (
              <button
                type="button"
                onClick={onToggleBackgroundPlay}
                className="flex flex-col items-center gap-1 p-2 rounded-xl text-zinc-400 cursor-pointer"
                style={isBackgroundPlayEnabled ? { color: accentColor } : undefined}
              >
                <Headphones className="w-4 h-4" />
                <span className="text-[10px] font-mono">
                  {language === 'vi'
                    ? isBackgroundPlayEnabled
                      ? 'Nền: BẬT'
                      : 'Nền: TẮT'
                    : isBackgroundPlayEnabled
                    ? 'BG: ON'
                    : 'BG: OFF'}
                </span>
              </button>
            )}
            {onDownload && currentTrack && (
              <button
                type="button"
                onClick={() => onDownload(currentTrack)}
                disabled={isDownloading || (isCurrentTrackDownloaded && !canRedownloadVideo)}
                className={`flex flex-col items-center gap-1 p-2 rounded-xl cursor-pointer ${
                  isCurrentTrackDownloaded
                    ? 'text-emerald-400'
                    : isDownloading
                    ? 'text-white animate-pulse'
                    : 'text-zinc-400 hover:text-white'
                }`}
              >
                {isDownloading ? (
                  <Loader2 className="w-4 h-4 animate-spin" style={{ color: accentColor }} />
                ) : isCurrentTrackDownloaded ? (
                  <Check className="w-4 h-4" />
                ) : (
                  <Download className="w-4 h-4" />
                )}
                <span className="text-[10px]">
                  {language === 'vi'
                    ? isCurrentTrackDownloaded
                      ? 'Đã tải'
                      : isDownloading
                      ? 'Đang tải...'
                      : 'Tải về'
                    : isCurrentTrackDownloaded
                    ? 'Saved'
                    : isDownloading
                    ? 'Saving...'
                    : 'Download'}
                </span>
              </button>
            )}
            {onSetSleepTimer && (
              <button
                type="button"
                onClick={() => onSetSleepTimer(sleepTimerMinutes === null ? 30 : null)}
                className="flex flex-col items-center gap-1 p-2 rounded-xl text-zinc-400 cursor-pointer"
                style={sleepTimerMinutes !== null ? { color: accentColor } : undefined}
              >
                <Moon className="w-4 h-4" />
                <span className="text-[10px]">{sleepTimerMinutes !== null ? formatTimerRemaining() || `${sleepTimerMinutes}m` : 'Timer'}</span>
              </button>
            )}
          </div>

          {/* Mobile Synced Lyrics Card (Spotify-style real-time synced lyrics) */}
          <div 
            className="w-full rounded-2xl p-4 mt-3 border border-white/10 shadow-xl relative overflow-hidden backdrop-blur-xl transition-all"
            style={{
              background: `linear-gradient(180deg, ${accentColor}22 0%, rgba(18,18,26,0.95) 100%)`,
              boxShadow: `0 8px 30px rgba(0,0,0,0.6), 0 0 20px ${accentColor}15`
            }}
          >
            {/* Lyrics Card Header */}
            <div className="flex items-center justify-between pb-2.5 border-b border-white/10">
              <div className="flex items-center gap-2">
                <Mic2 className="w-4 h-4" style={{ color: accentColor }} />
                <span className="text-xs font-bold uppercase tracking-wider text-white">
                  {language === 'vi' ? 'Lời bài hát' : 'Lyrics'}
                </span>
                {mobileLyrics?.synced && (
                  <span className="text-[9px] font-mono font-bold px-1.5 py-0.5 rounded-full bg-emerald-500/20 text-emerald-400 border border-emerald-500/30">
                    SYNCED
                  </span>
                )}
              </div>

              <div className="flex items-center gap-1.5">
                {/* Micro timing calibration */}
                {mobileLyrics?.synced && (
                  <div className="flex items-center gap-1 bg-black/50 rounded-full px-2 py-0.5 border border-white/10 text-[10px] font-mono text-zinc-300">
                    <button
                      type="button"
                      onClick={() => handleAdjustLyricsOffset(-0.5)}
                      className="text-zinc-400 hover:text-white px-0.5 cursor-pointer active:scale-90"
                      title="-0.5s"
                    >
                      -0.5s
                    </button>
                    <span
                      onClick={handleResetLyricsOffset}
                      className="cursor-pointer font-bold px-1"
                      style={{ color: lyricsSyncOffset !== 0 ? accentColor : '#a1a1aa' }}
                      title={language === 'vi' ? 'Nhấn để đặt lại 0s' : 'Click to reset'}
                    >
                      {lyricsSyncOffset > 0 ? `+${lyricsSyncOffset.toFixed(1)}s` : `${lyricsSyncOffset.toFixed(1)}s`}
                    </span>
                    <button
                      type="button"
                      onClick={() => handleAdjustLyricsOffset(0.5)}
                      className="text-zinc-400 hover:text-white px-0.5 cursor-pointer active:scale-90"
                      title="+0.5s"
                    >
                      +0.5s
                    </button>
                  </div>
                )}

                {/* Expand to Full Karaoke Modal */}
                {onOpenKaraoke && (
                  <button
                    type="button"
                    onClick={() => {
                      setIsMobileSheetOpen(false);
                      onOpenKaraoke();
                    }}
                    className="p-1.5 rounded-full bg-white/10 hover:bg-white/20 text-zinc-300 hover:text-white transition-colors cursor-pointer"
                    title={language === 'vi' ? 'Toàn màn hình Karaoke' : 'Full Karaoke'}
                  >
                    <Maximize2 className="w-3.5 h-3.5" />
                  </button>
                )}
              </div>
            </div>

            {/* Lyrics Viewport */}
            <div
              ref={mobileLyricsContainerRef}
              onScroll={handleMobileLyricsScroll}
              className="max-h-64 sm:max-h-72 overflow-y-auto space-y-3 py-3 pr-1 scroll-smooth select-none"
              style={{ scrollbarWidth: 'none' }}
            >
              {isLoadingMobileLyrics ? (
                <div className="flex flex-col items-center justify-center py-8 text-center text-zinc-400 gap-2">
                  <Loader2 className="w-5 h-5 animate-spin" style={{ color: accentColor }} />
                  <span className="text-xs">{language === 'vi' ? 'Đang tải lời bài hát đồng bộ...' : 'Loading synced lyrics...'}</span>
                </div>
              ) : mobileLyrics && mobileLyrics.synced && mobileLyrics.lines.length > 0 ? (
                mobileLyrics.lines.map((line, idx) => {
                  const isActive = idx === activeMobileLyricIndex;
                  const isPast = idx < activeMobileLyricIndex;

                  return (
                    <div
                      key={idx}
                      ref={isActive ? mobileActiveLineRef : null}
                      onClick={() => onSeek(line.time)}
                      className={`transition-all duration-200 cursor-pointer text-left leading-relaxed ${
                        isActive
                          ? 'text-white font-extrabold text-base sm:text-lg scale-[1.02] origin-left'
                          : isPast
                          ? 'text-white/40 hover:text-white/70 font-semibold text-sm'
                          : 'text-white/25 hover:text-white/60 font-semibold text-sm'
                      }`}
                    >
                      {line.text}
                    </div>
                  );
                })
              ) : mobileLyrics && mobileLyrics.plainText ? (
                <div className="text-xs sm:text-sm text-zinc-300 whitespace-pre-wrap leading-relaxed py-1">
                  {mobileLyrics.plainText}
                </div>
              ) : (
                <div className="flex flex-col items-center justify-center py-6 text-center text-zinc-400 gap-2">
                  <span className="text-xs">
                    {language === 'vi' ? 'Không tìm thấy lời bài hát đồng bộ' : 'No synced lyrics found'}
                  </span>
                  {currentTrack && (
                    <button
                      type="button"
                      onClick={fetchMobileLyrics}
                      className="px-3 py-1 rounded-full text-[11px] font-semibold bg-white/10 hover:bg-white/20 text-white transition-all cursor-pointer"
                    >
                      {language === 'vi' ? 'Thử tìm lại' : 'Retry'}
                    </button>
                  )}
                </div>
              )}
            </div>
          </div>
        </div>
      </div>
    )}
    </>
  );
};
