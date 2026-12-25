import React, { useState, useEffect, useRef, useMemo } from 'react';
import { usePlaybackClock } from '../state/usePlaybackClock';
import { X, Mic2, RefreshCw, Play, Pause, SkipBack, SkipForward, VolumeX, Sparkles } from 'lucide-react';
import { Track } from '../types';
import { fetchLyrics, LyricsData, LyricLine } from '../services/lyricsService';
import { isVocalCutEnabled, setVocalCutEnabled } from '../services/equalizer';
import { getReadableAccentColor, getContrastTextColor } from '../utils/trackUtils';

function formatTime(secs: number): string {
  if (isNaN(secs) || secs < 0) return '0:00';
  const mins = Math.floor(secs / 60);
  const remainingSecs = Math.floor(secs % 60);
  return `${mins}:${remainingSecs.toString().padStart(2, '0')}`;
}

interface KaraokeModalProps {
  isOpen: boolean;
  onClose: () => void;
  currentTrack: Track | null;
  isPlaying?: boolean;
  currentTime?: number;
  duration?: number;
  onTogglePlay?: () => void;
  onPrev?: () => void;
  onNext?: () => void;
  onSeek: (time: number) => void;
  onToggleVocalCut?: (enabled: boolean) => void;
  accentColor?: string;
  language?: string;
  themeMode?: 'dark' | 'light';
}

export const KaraokeModal: React.FC<KaraokeModalProps> = ({
  isOpen,
  onClose,
  currentTrack,
  isPlaying,
  currentTime,
  duration,
  onTogglePlay,
  onPrev,
  onNext,
  onSeek,
  onToggleVocalCut,
  accentColor = '#ff2a55',
  language = 'vi',
  themeMode = 'dark',
}) => {
  const clockTime = usePlaybackClock();
  const resolvedCurrentTime = typeof currentTime === 'number' ? currentTime : clockTime;
  const isLight = themeMode === 'light';
  const effectiveAccent = getReadableAccentColor(accentColor, themeMode);
  const accentForeground = getContrastTextColor(effectiveAccent);
  const [lyricsData, setLyricsData] = useState<LyricsData | null>(null);
  const [isLoading, setIsLoading] = useState(false);
  const [isUserScrolling, setIsUserScrolling] = useState(false);
  const [isVocalCut, setIsVocalCut] = useState(() => isVocalCutEnabled());
  const [syncOffset, setSyncOffset] = useState<number>(0);

  useEffect(() => {
    setIsVocalCut(isVocalCutEnabled());
  }, [isOpen]);

  const handleToggleVocalCut = () => {
    const next = !isVocalCut;
    setIsVocalCut(next);
    setVocalCutEnabled(next);
    if (onToggleVocalCut) {
      onToggleVocalCut(next);
    }
  };
  const scrollTimeoutRef = useRef<any>(null);
  const listContainerRef = useRef<HTMLDivElement>(null);
  const activeLineElRef = useRef<HTMLDivElement | null>(null);

  // Load saved offset for this track
  useEffect(() => {
    if (!currentTrack) {
      setSyncOffset(0);
      return;
    }
    const saved = localStorage.getItem(`spytify_lyrics_offset_${currentTrack.id}`);
    if (saved !== null) {
      const parsed = parseFloat(saved);
      setSyncOffset(isNaN(parsed) ? 0 : parsed);
    } else {
      setSyncOffset(0);
    }
  }, [currentTrack?.id]);

  const handleAdjustOffset = (delta: number) => {
    if (!currentTrack) return;
    const nextOffset = Math.round((syncOffset + delta) * 10) / 10;
    setSyncOffset(nextOffset);
    if (nextOffset === 0) {
      localStorage.removeItem(`spytify_lyrics_offset_${currentTrack.id}`);
    } else {
      localStorage.setItem(`spytify_lyrics_offset_${currentTrack.id}`, String(nextOffset));
    }
  };

  const handleResetOffset = () => {
    if (!currentTrack) return;
    setSyncOffset(0);
    localStorage.removeItem(`spytify_lyrics_offset_${currentTrack.id}`);
  };

  // Fetch lyrics whenever currentTrack changes
  useEffect(() => {
    if (!isOpen || !currentTrack) return;
    let isCancelled = false;
    setIsLoading(true);

    fetchLyrics(currentTrack.title, currentTrack.artist, currentTrack.duration_secs || duration)
      .then((data) => {
        if (!isCancelled) {
          setLyricsData(data);
          setIsLoading(false);
        }
      })
      .catch(() => {
        if (!isCancelled) {
          setLyricsData(null);
          setIsLoading(false);
        }
      });

    return () => {
      isCancelled = true;
    };
  }, [isOpen, currentTrack?.id, currentTrack?.title, currentTrack?.artist]);

  // Determine active lyric line index based on currentTime + syncOffset
  const activeIndex = useMemo(() => {
    if (!lyricsData || !lyricsData.synced || !lyricsData.lines.length) return -1;
    const lines = lyricsData.lines;
    // Current time with sync offset and a tiny 0.15s lead-in for human perception
    const leadTime = resolvedCurrentTime + syncOffset + 0.15;
    for (let i = lines.length - 1; i >= 0; i--) {
      if (leadTime >= lines[i].time) {
        return i;
      }
    }
    // Return -1 if track is still in intro before first lyric
    return -1;
  }, [lyricsData, resolvedCurrentTime, syncOffset]);

  // Auto-scroll active lyric line to center of view when not manually scrolling
  useEffect(() => {
    if (isUserScrolling || activeIndex < 0 || !activeLineElRef.current) return;
    try {
      activeLineElRef.current.scrollIntoView({
        behavior: 'smooth',
        block: 'center',
      });
    } catch {}
  }, [activeIndex, isUserScrolling]);

  const handleContainerScroll = () => {
    setIsUserScrolling(true);
    if (scrollTimeoutRef.current) clearTimeout(scrollTimeoutRef.current);
    // Resume auto-scroll after 2.5 seconds of user inactivity
    scrollTimeoutRef.current = setTimeout(() => {
      setIsUserScrolling(false);
    }, 2500);
  };

  if (!isOpen) return null;

  return (
    <div
      className={`fixed inset-x-0 top-0 bottom-0 md:bottom-[52px] z-[100] flex flex-col select-none animate-fadeIn transition-colors ${
        isLight ? 'bg-[#ece9e2] text-[#1f242d]' : 'bg-[#050508] text-white'
      }`}
    >
      {/* Clean Subtle Ambient Background */}
      {currentTrack?.cover_art && (
        <>
          <div
            className={`absolute inset-0 pointer-events-none filter blur-3xl scale-110 transition-all duration-700 -z-10 ${
              isLight ? 'opacity-[0.14] saturate-125' : 'opacity-10'
            }`}
            style={{
              backgroundImage: `url(${currentTrack.cover_art})`,
              backgroundPosition: 'center',
              backgroundSize: 'cover',
            }}
          />
          {isLight && (
            <div className="absolute inset-0 pointer-events-none bg-[#ece9e2]/75 -z-10" />
          )}
        </>
      )}

      {/* Top Header */}
      <header
        className={`flex items-center justify-between px-4 sm:px-8 py-3 sm:py-4 border-b z-10 shrink-0 transition-colors ${
          isLight
            ? 'border-[#d8d3c8] bg-[#f4f2ec]/95 backdrop-blur-md shadow-[0_2px_10px_rgba(31,36,45,0.06)]'
            : 'border-white/10 bg-[#07070b] shadow-md'
        }`}
      >
        <div className="flex items-center gap-3 min-w-0 pr-2">
          {currentTrack?.cover_art && (
            <img
              src={currentTrack.cover_art}
              alt=""
              className={`w-10 h-10 sm:w-12 sm:h-12 rounded-xl object-cover border shrink-0 ${
                isLight ? 'border-[#d8d3c8] shadow-sm' : 'border-white/10 shadow-lg'
              }`}
            />
          )}
          <div className="min-w-0">
            <h2 className={`text-sm sm:text-base font-bold truncate max-w-[220px] sm:max-w-[400px] ${
              isLight ? 'text-[#1f242d]' : 'text-white'
            }`}>
              {currentTrack?.title || (language === 'vi' ? 'Chưa chọn bài hát' : 'No track selected')}
            </h2>
            <p className={`text-xs truncate max-w-[200px] sm:max-w-[320px] ${
              isLight ? 'text-[#626a78]' : 'text-zinc-400'
            }`}>
              {currentTrack?.artist || '—'}
            </p>
          </div>
        </div>

        <div className="flex items-center gap-2 sm:gap-3">
          {/* Real-time Lyrics Sync Offset Calibration */}
          {lyricsData?.synced && (
            <div
              className={`flex items-center gap-0.5 border rounded-full px-2 py-0.5 text-xs ${
                isLight
                  ? 'bg-[#ebe7df] border-[#cfc9bc] shadow-[inset_0_1px_2px_rgba(31,36,45,0.06)]'
                  : 'bg-[#121212] border-white/15 shadow-inner'
              }`}
              title={language === 'vi' ? 'Hiệu chỉnh độ lệch thời gian lời bài hát (Nhanh/Chậm)' : 'Adjust lyrics synchronization offset'}
            >
              <button
                type="button"
                onClick={() => handleAdjustOffset(-0.5)}
                className={`px-1.5 py-0.5 rounded-full font-mono text-[11px] cursor-pointer transition-colors ${
                  isLight
                    ? 'hover:bg-black/[0.06] text-[#434a56] hover:text-[#1f242d]'
                    : 'hover:bg-white/10 text-zinc-300 hover:text-white'
                }`}
                title={language === 'vi' ? 'Chạy sớm hơn 0.5 giây (-0.5s)' : 'Earlier by 0.5s'}
              >
                -0.5s
              </button>
              <button
                type="button"
                onClick={handleResetOffset}
                className="px-1.5 py-0.5 font-mono text-[11px] font-bold cursor-pointer transition-colors"
                style={{ color: syncOffset !== 0 ? effectiveAccent : (isLight ? '#434a56' : '#a1a1aa') }}
                title={language === 'vi' ? `Độ lệch: ${syncOffset > 0 ? `+${syncOffset.toFixed(1)}s` : `${syncOffset.toFixed(1)}s`} (Nhấn để đặt lại 0s)` : `Offset: ${syncOffset.toFixed(1)}s (Click to reset)`}
              >
                {syncOffset > 0 ? `+${syncOffset.toFixed(1)}s` : `${syncOffset.toFixed(1)}s`}
              </button>
              <button
                type="button"
                onClick={() => handleAdjustOffset(+0.5)}
                className={`px-1.5 py-0.5 rounded-full font-mono text-[11px] cursor-pointer transition-colors ${
                  isLight
                    ? 'hover:bg-black/[0.06] text-[#434a56] hover:text-[#1f242d]'
                    : 'hover:bg-white/10 text-zinc-300 hover:text-white'
                }`}
                title={language === 'vi' ? 'Chạy trễ hơn 0.5 giây (+0.5s)' : 'Later by 0.5s'}
              >
                +0.5s
              </button>
            </div>
          )}

          {/* Real-time Vocal Remover (Karaoke Mode: Tách lời ca sĩ) */}
          <button
            type="button"
            onClick={handleToggleVocalCut}
            style={isVocalCut ? {
              backgroundColor: isLight ? `${effectiveAccent}1a` : `${effectiveAccent}25`,
              borderColor: isLight ? `${effectiveAccent}55` : `${effectiveAccent}70`,
              color: effectiveAccent,
              boxShadow: isLight ? `0 2px 10px ${effectiveAccent}26` : `0 0 16px ${effectiveAccent}40`,
            } : undefined}
            className={`flex items-center gap-1.5 px-3 py-1.5 rounded-full border text-xs font-bold transition-all cursor-pointer ${
              isVocalCut
                ? isLight
                  ? 'border-transparent shadow-sm ring-1 ring-black/5'
                  : 'border-transparent shadow-lg ring-2 ring-white/20'
                : isLight
                ? 'bg-[#fbfaf7] border-[#cfc9bc] text-[#2d3440] hover:text-[#11141a] hover:bg-white shadow-[0_1px_2px_rgba(31,36,45,0.06)]'
                : 'bg-white/5 border-white/15 text-zinc-300 hover:text-white hover:bg-white/10'
            }`}
            title={isVocalCut ? (language === 'vi' ? 'Đang bật chế độ tách giọng ca sĩ (Nhấn để tắt)' : 'Vocal remover active (Click to restore)') : (language === 'vi' ? 'Bật chế độ tách giọng ca sĩ để tự hát Karaoke' : 'Remove vocals to sing Karaoke')}
          >
            <VolumeX className="w-3.5 h-3.5" style={{ color: isVocalCut ? effectiveAccent : undefined }} />
            <span>{isVocalCut ? (language === 'vi' ? 'ĐÃ TÁCH GIỌNG' : 'VOCALS REMOVED') : (language === 'vi' ? 'TÁCH GIỌNG CA SĨ' : 'REMOVE VOCALS')}</span>
            {isVocalCut && <span className={`w-1.5 h-1.5 rounded-full animate-pulse ml-0.5 ${isLight ? 'bg-emerald-600' : 'bg-emerald-400'}`} />}
          </button>

          <div
            className="flex items-center gap-1.5 px-3 py-1 rounded-full border text-xs font-semibold tracking-wider"
            style={{
              backgroundColor: `${effectiveAccent}18`,
              borderColor: `${effectiveAccent}40`,
              color: effectiveAccent,
            }}
          >
            <Mic2 className="w-3.5 h-3.5 animate-pulse" />
            <span>KARAOKE</span>
          </div>

          <button
            type="button"
            onClick={onClose}
            className={`p-2 rounded-full transition-colors cursor-pointer ${
              isLight
                ? 'hover:bg-black/[0.06] text-[#626a78] hover:text-[#1f242d]'
                : 'hover:bg-white/10 text-zinc-400 hover:text-white'
            }`}
            title={language === 'vi' ? 'Đóng' : 'Close'}
          >
            <X className="w-6 h-6" />
          </button>
        </div>
      </header>

      {/* Center Lyrics Canvas */}
      <main
        ref={listContainerRef}
        onScroll={handleContainerScroll}
        className="flex-1 overflow-y-auto px-4 sm:px-12 py-16 flex flex-col items-center scroll-smooth scrollbar-none"
        style={{ scrollbarWidth: 'none' }}
      >
        {isLoading ? (
          <div className={`my-auto flex flex-col items-center gap-3 animate-pulse ${isLight ? 'text-[#626a78]' : 'text-zinc-400'}`}>
            <RefreshCw className="w-8 h-8 animate-spin" style={{ color: effectiveAccent }} />
            <p className="text-sm">
              {language === 'vi' ? 'Đang tải lời bài hát đồng bộ từ LRCLIB...' : 'Loading synced lyrics from LRCLIB...'}
            </p>
          </div>
        ) : !lyricsData || (!lyricsData.synced && !lyricsData.plainText) ? (
          <div className={`my-auto flex flex-col items-center text-center max-w-md gap-3 py-12 ${isLight ? 'text-[#626a78]' : 'text-zinc-400'}`}>
            <div
              className="w-14 h-14 rounded-2xl flex items-center justify-center border"
              style={{
                backgroundColor: `${effectiveAccent}15`,
                borderColor: `${effectiveAccent}30`,
                color: effectiveAccent,
              }}
            >
              <Mic2 className="w-7 h-7" />
            </div>
            <h3 className={`text-base sm:text-lg font-bold ${isLight ? 'text-[#1f242d]' : 'text-white'}`}>
              {language === 'vi' ? 'Chưa có lời đồng bộ' : 'No synced lyrics yet'}
            </h3>
            <p className={`text-xs sm:text-sm leading-relaxed ${isLight ? 'text-[#626a78]' : 'text-zinc-400'}`}>
              {language === 'vi'
                ? 'Bài hát này hiện chưa có dữ liệu thời gian khớp từng câu trên kho mã nguồn mở LRCLIB. Hãy tận hưởng giai điệu tuyệt vời nhé!'
                : 'Synced timestamps for this track are not yet available on LRCLIB. Enjoy the music!'}
            </p>
          </div>
        ) : lyricsData.synced && lyricsData.lines.length > 0 ? (
          <div className="w-full max-w-3xl flex flex-col items-center text-center py-20 space-y-7 sm:space-y-9">
            {lyricsData.lines.map((line, idx) => {
              const isActive = idx === activeIndex;
              const isPast = idx < activeIndex;

              return (
                <div
                  key={`${line.time}_${idx}`}
                  ref={isActive ? (el) => { activeLineElRef.current = el; } : undefined}
                  onClick={() => onSeek(line.time)}
                  className={`group relative transition-all duration-300 cursor-pointer px-4 py-1.5 rounded-xl ${
                    isActive
                      ? 'scale-105 sm:scale-110 font-bold z-10'
                      : isPast
                      ? isLight ? 'opacity-45 hover:opacity-90 scale-95' : 'opacity-35 hover:opacity-80 scale-95'
                      : isLight ? 'opacity-55 hover:opacity-90 scale-95' : 'opacity-40 hover:opacity-80 scale-95'
                  }`}
                >
                  <p
                    className={`leading-relaxed tracking-tight transition-all duration-300 ${
                      isActive
                        ? isLight ? 'text-2xl sm:text-4xl text-[#151922]' : 'text-2xl sm:text-4xl text-white'
                        : isLight ? 'text-lg sm:text-2xl text-[#525a66]' : 'text-lg sm:text-2xl text-zinc-300'
                    }`}
                    style={
                      isActive
                        ? { color: isLight ? '#151922' : '#ffffff' }
                        : undefined
                    }
                  >
                    {line.text}
                  </p>

                  {/* Hover seek indicator badge */}
                  <span className={`hidden group-hover:inline-block absolute right-0 top-1/2 -translate-y-1/2 text-[10px] font-mono px-1.5 py-0.5 rounded ${
                    isLight
                      ? 'bg-[#e5e1d8] text-[#434a56] border border-[#d8d3c8]'
                      : 'bg-white/10 text-zinc-400'
                  }`}>
                    {formatTime(line.time)}
                  </span>
                </div>
              );
            })}
          </div>
        ) : (
          /* Plain text fallback when synced timestamps are unavailable */
          <div className={`w-full max-w-2xl whitespace-pre-wrap text-center py-10 text-base sm:text-lg leading-loose ${
            isLight ? 'text-[#2d3440]' : 'text-zinc-300'
          }`}>
            {lyricsData.plainText}
          </div>
        )}
      </main>

      {/* Mobile-only Bottom Playback Controls Bar */}
      <div className="md:hidden shrink-0 z-20 px-4 pb-[calc(env(safe-area-inset-bottom,0px)+12px)] pt-2">
        <div className={`flex items-center justify-between backdrop-blur-xl border rounded-2xl p-2.5 ${
          isLight
            ? 'bg-[#f4f2ec]/95 border-[#d8d3c8] shadow-[0_8px_24px_rgba(31,36,45,0.12)]'
            : 'bg-[#0e0e0e]/95 border-white/10 shadow-2xl'
        }`}>
          <div className="flex items-center gap-2.5 min-w-0 flex-1 pr-2">
            {currentTrack?.cover_art && (
              <img
                src={currentTrack.cover_art}
                alt=""
                className="w-9 h-9 rounded-lg object-cover shrink-0"
              />
            )}
            <div className="min-w-0 flex-1">
              <p className={`text-xs font-bold truncate ${isLight ? 'text-[#1f242d]' : 'text-white'}`}>
                {currentTrack?.title || 'Spytify'}
              </p>
              <p className={`text-[10px] font-mono ${isLight ? 'text-[#626a78]' : 'text-zinc-400'}`}>
                {formatTime(resolvedCurrentTime)} / {formatTime(duration || currentTrack?.duration_secs || 0)}
              </p>
            </div>
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            {onPrev && (
              <button
                type="button"
                onClick={onPrev}
                className={`p-1.5 cursor-pointer ${isLight ? 'text-[#434a56] hover:text-[#1f242d]' : 'text-zinc-300 hover:text-white'}`}
                title={language === 'vi' ? 'Bài trước' : 'Previous'}
              >
                <SkipBack className="w-5 h-5 fill-current" />
              </button>
            )}
            {onTogglePlay && (
              <button
                type="button"
                onClick={onTogglePlay}
                className="w-10 h-10 rounded-full flex items-center justify-center shadow-lg cursor-pointer active:scale-95 transition-transform"
                style={{
                  backgroundColor: effectiveAccent,
                  color: accentForeground,
                }}
                title={isPlaying ? (language === 'vi' ? 'Tạm dừng' : 'Pause') : (language === 'vi' ? 'Phát' : 'Play')}
              >
                {isPlaying ? <Pause className="w-5 h-5 fill-current" /> : <Play className="w-5 h-5 fill-current ml-0.5" />}
              </button>
            )}
            {onNext && (
              <button
                type="button"
                onClick={onNext}
                className={`p-1.5 cursor-pointer ${isLight ? 'text-[#434a56] hover:text-[#1f242d]' : 'text-zinc-300 hover:text-white'}`}
                title={language === 'vi' ? 'Bài tiếp theo' : 'Next'}
              >
                <SkipForward className="w-5 h-5 fill-current" />
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
