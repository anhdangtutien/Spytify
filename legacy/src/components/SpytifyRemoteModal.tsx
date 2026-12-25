import React, { useEffect, useState } from 'react';
import { usePlaybackClock } from '../state/usePlaybackClock';
import {
  Laptop,
  Play,
  Pause,
  SkipBack,
  SkipForward,
  Volume2,
  VolumeX,
  X,
  RefreshCw,
  Music,
  ListMusic,
  LogIn,
  Trash2,
  Wifi,
  WifiOff,
  Search,
  Layers,
  Disc,
  Plus,
  Loader2,
  ArrowLeft,
  Check,
  FolderPlus,
} from 'lucide-react';
import { SearchResult, Track, User, UserAlbum } from '../types';
import { LanguageCode } from '../locales/i18n';
import { MarqueeText } from './MarqueeText';
import { getContrastTextColor, optimizeThumbnailUrl, handleImageError } from '../utils/trackUtils';

interface SpytifyRemoteModalProps {
  isOpen: boolean;
  onClose: () => void;
  currentUser: User | null;
  onOpenAuth: () => void;
  isHostOnline: boolean;
  hostName: string;
  isClientConnected: boolean;
  onReconnect: () => void;
  currentTrack: Track | null;
  isPlaying: boolean;
  currentTime?: number;
  duration: number;
  volume: number;
  remoteQueue: Track[];
  albums: UserAlbum[];
  onSearchOnline: (query: string, source: string) => Promise<SearchResult[]>;
  onPlaySearchResult: (result: SearchResult, allResults?: SearchResult[]) => void;
  onAddSearchResultToQueue: (result: SearchResult) => void;
  onAddToAlbum?: (track: Track) => void;
  onCreateAlbum?: (title: string) => void;
  onRemoveTrackFromAlbum?: (albumId: string, trackId: string) => void;
  onPlayAlbumTrack: (track: Track, albumTracks: Track[], albumTitle: string) => void;
  onTogglePlay: () => void;
  onPrev: () => void;
  onNext: () => void;
  onSeek: (time: number) => void;
  onVolumeChange: (volume: number) => void;
  onPlayTrack: (track: Track) => void;
  onRemoveFromQueue: (trackId: string) => void;
  accentColor: string;
  themeMode: 'dark' | 'light';
  language: LanguageCode;
}

function formatTime(secs: number): string {
  if (!secs || isNaN(secs) || secs < 0) return '0:00';
  const m = Math.floor(secs / 60);
  const s = Math.floor(secs % 60);
  return `${m}:${s.toString().padStart(2, '0')}`;
}

export const SpytifyRemoteModal: React.FC<SpytifyRemoteModalProps> = ({
  isOpen,
  onClose,
  currentUser,
  onOpenAuth,
  isHostOnline,
  hostName,
  isClientConnected,
  onReconnect,
  currentTrack,
  isPlaying,
  currentTime,
  duration,
  volume,
  remoteQueue,
  albums,
  onSearchOnline,
  onPlaySearchResult,
  onAddSearchResultToQueue,
  onAddToAlbum,
  onCreateAlbum,
  onRemoveTrackFromAlbum,
  onPlayAlbumTrack,
  onTogglePlay,
  onPrev,
  onNext,
  onSeek,
  onVolumeChange,
  onPlayTrack,
  onRemoveFromQueue,
  accentColor,
  themeMode,
  language,
}) => {
  const clockTime = usePlaybackClock();
  const resolvedCurrentTime = typeof currentTime === 'number' ? currentTime : clockTime;
  const isLight = themeMode === 'light';
  const isVi = language === 'vi';

  const [activeTab, setActiveTab] = useState<'player' | 'search' | 'albums'>('player');
  const [isSeeking, setIsSeeking] = useState(false);
  const [seekPreview, setSeekPreview] = useState(0);
  const [lastNonZeroVol, setLastNonZeroVol] = useState(0.8);

  // Search tab states
  const [searchQuery, setSearchQuery] = useState('');
  const [searchSource, setSearchSource] = useState<'all' | 'youtube' | 'soundcloud' | 'audius'>('all');
  const [searchResults, setSearchResults] = useState<SearchResult[]>([]);
  const [isSearching, setIsSearching] = useState(false);
  const [hasSearched, setHasSearched] = useState(false);
  const [addedResultKey, setAddedResultKey] = useState<string | null>(null);

  // Albums tab state
  const [selectedAlbumId, setSelectedAlbumId] = useState<string | null>(null);
  const [isCreatingAlbum, setIsCreatingAlbum] = useState(false);
  const [newAlbumName, setNewAlbumName] = useState('');
  const [isReconnecting, setIsReconnecting] = useState(false);

  const handleReconnectClick = () => {
    setIsReconnecting(true);
    onReconnect();
    setTimeout(() => setIsReconnecting(false), 1500);
  };

  useEffect(() => {
    if (!isOpen) return;
    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [isOpen, onClose]);

  useEffect(() => {
    if (volume > 0.02) {
      setLastNonZeroVol(volume);
    }
  }, [volume]);

  if (!isOpen) return null;

  const effectiveDuration =
    duration && duration > 0 ? duration : currentTrack?.duration_secs || 0;
  const displayTime = isSeeking ? seekPreview : Math.min(resolvedCurrentTime || 0, effectiveDuration || resolvedCurrentTime || 0);
  const progressPercent =
    effectiveDuration > 0 ? Math.min(100, Math.max(0, (displayTime / effectiveDuration) * 100)) : 0;
  const safeVolume = Math.max(0, Math.min(1, typeof volume === 'number' && !isNaN(volume) ? volume : 0.8));

  const sourceLabel = (src?: string) => {
    switch (src) {
      case 'youtube':
        return 'YT';
      case 'soundcloud':
        return 'SC';
      case 'audius':
        return 'AUDIUS';
      case 'local':
        return 'LOCAL';
      default:
        return (src || 'PC').toUpperCase();
    }
  };

  const runSearch = async (queryText: string, src: 'all' | 'youtube' | 'soundcloud' | 'audius') => {
    const clean = queryText.trim();
    if (!clean) return;
    setIsSearching(true);
    setHasSearched(true);
    try {
      const results = await onSearchOnline(clean, src);
      setSearchResults(Array.isArray(results) ? results : []);
    } catch {
      setSearchResults([]);
    } finally {
      setIsSearching(false);
    }
  };

  const handleSearchSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    runSearch(searchQuery, searchSource);
  };

  const searchResultToTrack = (res: SearchResult): Track => ({
    id: `${res.source}_${res.url_or_id}`,
    title: res.title,
    artist: res.artist,
    album: res.album || 'Spytify',
    duration_secs: res.duration_secs || 200,
    path_or_url: res.url_or_id,
    cover_art: res.thumbnail || null,
    source: res.source,
  });

  const selectedAlbum = selectedAlbumId
    ? albums.find((a) => a.id === selectedAlbumId) || null
    : null;

  const canShowTabs = Boolean(currentUser);

  return (
    <div
      className="fixed inset-0 z-[120] flex items-end sm:items-center justify-center p-0 sm:p-4 bg-black/80 backdrop-blur-md animate-in fade-in duration-200 select-none"
      onClick={onClose}
    >
      <div
        className={`w-full sm:max-w-lg rounded-t-3xl sm:rounded-2xl shadow-2xl border overflow-hidden flex flex-col max-h-[90dvh] ${
          isLight
            ? 'bg-white text-slate-900 border-slate-200'
            : 'bg-[#0a0a0a] text-white border-white/10'
        }`}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div
          className={`px-5 py-3.5 border-b flex items-center justify-between gap-2 shrink-0 ${
            isLight ? 'border-slate-200 bg-slate-50/80' : 'border-white/10 bg-[#08090e]'
          }`}
        >
          <div className="flex items-center gap-2.5 min-w-0">
            <div
              className="w-8 h-8 rounded-xl flex items-center justify-center shrink-0 border"
              style={{
                backgroundColor: isHostOnline ? 'rgba(16,185,129,0.14)' : `${accentColor}18`,
                borderColor: isHostOnline ? 'rgba(16,185,129,0.4)' : `${accentColor}40`,
                color: isHostOnline ? '#10b981' : accentColor,
              }}
            >
              <Laptop className="w-4 h-4" />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <h3 className="text-xs font-black tracking-wider uppercase">SPYTIFY REMOTE</h3>
                {isHostOnline ? (
                  <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[10px] font-mono font-bold bg-emerald-500/15 text-emerald-400 border border-emerald-500/30">
                    <span className="w-1.5 h-1.5 rounded-full bg-emerald-400 animate-pulse" />
                    <span className="truncate max-w-[130px]">{hostName || 'Spytify Desktop'}</span>
                  </span>
                ) : (
                  <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[10px] font-mono font-semibold bg-zinc-500/15 text-zinc-400 border border-zinc-500/25">
                    {isVi ? 'Ngoại tuyến' : 'Offline'}
                  </span>
                )}
              </div>
              <p className="text-[11px] text-zinc-400 truncate">
                {isHostOnline
                  ? (isVi ? 'Đã liên kết • Phát & điều khiển nhạc trên máy tính' : 'Linked • Play & control desktop audio remotely')
                  : (isVi ? 'Điều khiển phát nhạc máy tính từ điện thoại / web' : 'Control desktop music playback from phone / web')}
              </p>
            </div>
          </div>

          <div className="flex items-center gap-1 shrink-0">
            <button
              type="button"
              onClick={handleReconnectClick}
              title={isVi ? 'Làm mới kết nối' : 'Reconnect'}
              className={`p-1.5 rounded-full transition-colors cursor-pointer ${
                isLight ? 'text-slate-500 hover:text-slate-900 hover:bg-slate-200' : 'text-zinc-400 hover:text-white hover:bg-white/10'
              }`}
            >
              <RefreshCw className={`w-4 h-4 ${isReconnecting || (isClientConnected && !isHostOnline) ? 'animate-spin' : ''}`} />
            </button>
            <button
              type="button"
              onClick={onClose}
              title={isVi ? 'Đóng' : 'Close'}
              className={`p-1.5 rounded-full transition-colors cursor-pointer ${
                isLight ? 'text-slate-500 hover:text-slate-900 hover:bg-slate-200' : 'text-zinc-400 hover:text-white hover:bg-white/10'
              }`}
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        {/* 3-Tab Segmented Bar when Connected */}
        {canShowTabs && (
          <div
            className={`px-4 py-2 border-b flex items-center gap-1.5 shrink-0 ${
              isLight ? 'border-slate-200 bg-slate-50/60' : 'border-white/10 bg-[#0a0a0a]'
            }`}
          >
            {[
              { key: 'player' as const, label: isVi ? 'Điều khiển' : 'Control', icon: Disc },
              { key: 'search' as const, label: isVi ? 'Tìm nhạc' : 'Search', icon: Search },
              { key: 'albums' as const, label: isVi ? `Album (${albums.length})` : `Albums (${albums.length})`, icon: Layers },
            ].map((tab) => {
              const Icon = tab.icon;
              const isActive = activeTab === tab.key;
              return (
                <button
                  key={tab.key}
                  type="button"
                  onClick={() => setActiveTab(tab.key)}
                  className={`flex-1 py-1.5 px-2.5 rounded-xl text-xs font-bold flex items-center justify-center gap-1.5 transition-all cursor-pointer border ${
                    isActive
                      ? 'shadow-sm'
                      : isLight
                      ? 'border-transparent text-slate-500 hover:text-slate-800 hover:bg-slate-200/70'
                      : 'border-transparent text-zinc-400 hover:text-white hover:bg-white/5'
                  }`}
                  style={
                    isActive
                      ? {
                          backgroundColor: `${accentColor}1c`,
                          borderColor: `${accentColor}55`,
                          color: accentColor,
                        }
                      : undefined
                  }
                >
                  <Icon className="w-3.5 h-3.5" />
                  <span>{tab.label}</span>
                </button>
              );
            })}
          </div>
        )}

        {/* Body */}
        <div className="p-4 sm:p-5 overflow-y-auto space-y-4 flex-1">
          {!currentUser ? (
            <div className="py-6 text-center space-y-4">
              <div
                className="w-14 h-14 rounded-2xl mx-auto flex items-center justify-center border"
                style={{
                  backgroundColor: `${accentColor}15`,
                  borderColor: `${accentColor}40`,
                  color: accentColor,
                }}
              >
                <Wifi className="w-7 h-7" />
              </div>
              <div className="space-y-1.5">
                <h4 className="text-sm font-bold">
                  {isVi ? 'Đăng nhập để liên kết Spytify Remote' : 'Sign in to link Spytify Remote'}
                </h4>
                <p className="text-xs text-zinc-400 leading-relaxed max-w-xs mx-auto">
                  {isVi
                    ? 'Remote tự động ghép nối điện thoại với ứng dụng Spytify trên máy tính qua cùng tài khoản của bạn.'
                    : 'Remote automatically pairs your phone with your Spytify Desktop app using the same account.'}
                </p>
              </div>
              <button
                type="button"
                onClick={onOpenAuth}
                style={{
                  backgroundColor: accentColor,
                  color: getContrastTextColor(accentColor),
                }}
                className="px-5 py-2.5 rounded-xl text-xs font-bold inline-flex items-center gap-2 cursor-pointer hover:opacity-95 transition-opacity shadow-lg"
              >
                <LogIn className="w-4 h-4" />
                <span>{isVi ? 'Đăng nhập ngay' : 'Sign In Now'}</span>
              </button>
            </div>
          ) : (activeTab === 'player' && !isHostOnline) ? (
            <div className="py-4 text-center space-y-4">
              <div
                className={`w-14 h-14 rounded-2xl mx-auto flex items-center justify-center border ${
                  isLight ? 'bg-slate-100 border-slate-200 text-slate-500' : 'bg-white/5 border-white/10 text-zinc-400'
                }`}
              >
                <WifiOff className="w-7 h-7" />
              </div>
              <div className="space-y-1">
                <h4 className="text-sm font-bold">
                  {isVi ? 'Chưa tìm thấy máy tính đang phát' : 'Desktop host is offline'}
                </h4>
                <p className="text-xs text-zinc-400">
                  {isVi
                    ? `Đang tìm trạm phát của tài khoản @${currentUser.username}${currentUser.email ? ` (${currentUser.email})` : ''}...`
                    : `Looking for desktop host on @${currentUser.username}${currentUser.email ? ` (${currentUser.email})` : ''}...`}
                </p>
              </div>
              <div
                className={`p-3.5 rounded-xl border text-left text-xs space-y-2 ${
                  isLight ? 'bg-slate-50 border-slate-200 text-slate-700' : 'bg-white/[0.03] border-white/10 text-zinc-300'
                }`}
              >
                <p>
                  <strong className="text-emerald-400">1.</strong>{' '}
                  {isVi
                    ? `Mở Spytify Desktop trên máy tính và đăng nhập đúng tài khoản @${currentUser.username}${currentUser.email ? ` (${currentUser.email})` : ''}.`
                    : `Open Spytify Desktop on your PC and sign in as @${currentUser.username}${currentUser.email ? ` (${currentUser.email})` : ''}.`}
                </p>
                <p>
                  <strong className="text-emerald-400">2.</strong>{' '}
                  {isVi
                    ? 'Đảm bảo biểu tượng Connect (trạm phát) trên thanh phát nhạc máy tính đang bật màu xanh.'
                    : 'Ensure the Connect host icon on the Desktop player bar is active.'}
                </p>
              </div>
              <button
                type="button"
                onClick={handleReconnectClick}
                disabled={isReconnecting}
                style={{
                  backgroundColor: accentColor,
                  color: getContrastTextColor(accentColor),
                }}
                className="w-full py-2.5 rounded-xl text-xs font-bold inline-flex items-center justify-center gap-2 cursor-pointer hover:opacity-95 transition-opacity disabled:opacity-75"
              >
                <RefreshCw className={`w-4 h-4 ${isReconnecting ? 'animate-spin' : ''}`} />
                <span>{isReconnecting ? (isVi ? 'Đang kết nối lại...' : 'Reconnecting...') : (isVi ? 'Thử kết nối lại' : 'Try Reconnecting')}</span>
              </button>
            </div>
          ) : activeTab === 'player' ? (
            <>
              {/* Now Playing Card */}
              <div
                className={`p-3.5 rounded-2xl border flex items-center gap-3.5 ${
                  isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/10'
                }`}
              >
                <div className="w-16 h-16 rounded-xl overflow-hidden bg-black/50 border border-white/10 shrink-0 shadow-md flex items-center justify-center">
                  {currentTrack?.cover_art ? (
                    <img
                      src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                      alt={currentTrack.title}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e, currentTrack.path_or_url || currentTrack.id)}
                      className="w-full h-full object-cover"
                    />
                  ) : (
                    <Music className="w-6 h-6 text-zinc-500" />
                  )}
                </div>

                <div className="min-w-0 flex-1 space-y-1">
                  <div className="flex items-center gap-1.5">
                    <span className="px-1.5 py-0.5 rounded text-[9px] font-mono font-bold bg-emerald-500/15 text-emerald-400 border border-emerald-500/30">
                      PC AUDIO
                    </span>
                    {currentTrack && (
                      <span className="px-1.5 py-0.5 rounded text-[9px] font-mono font-bold bg-white/10 text-zinc-300">
                        {sourceLabel(currentTrack.source)}
                      </span>
                    )}
                  </div>
                  <MarqueeText
                    text={currentTrack?.title || (isVi ? 'Máy tính chưa phát bài nào' : 'No active track on PC')}
                    className={`text-sm font-bold tracking-tight ${isLight ? 'text-slate-900' : 'text-white'}`}
                  />
                  <p className="text-xs text-zinc-400 truncate">
                    {currentTrack?.artist || (isVi ? 'Tìm nhạc hoặc chọn Album để phát lên PC' : 'Search a track or pick an Album to play on PC')}
                  </p>
                </div>

                {currentTrack && onAddToAlbum && (
                  <button
                    type="button"
                    onClick={() => onAddToAlbum(currentTrack)}
                    title={isVi ? 'Thêm vào Album' : 'Add to Album'}
                    className={`p-2 rounded-xl border transition-colors cursor-pointer shrink-0 ${
                      isLight
                        ? 'bg-white border-slate-200 text-slate-600 hover:text-slate-900 hover:bg-slate-100'
                        : 'bg-white/5 border-white/10 text-zinc-300 hover:text-white hover:bg-white/15'
                    }`}
                  >
                    <FolderPlus className="w-4 h-4" style={{ color: accentColor }} />
                  </button>
                )}
              </div>

              {/* Interactive Seekbar */}
              <div className="space-y-1.5">
                <div className="relative h-5 flex items-center group cursor-pointer">
                  <div
                    className={`w-full h-1.5 rounded-full overflow-hidden ${
                      isLight ? 'bg-slate-200' : 'bg-white/10'
                    }`}
                  >
                    <div
                      className="h-full rounded-full transition-all duration-150"
                      style={{ width: `${progressPercent}%`, backgroundColor: accentColor }}
                    />
                  </div>
                  <input
                    type="range"
                    min={0}
                    max={effectiveDuration || 100}
                    step={0.5}
                    disabled={!currentTrack || effectiveDuration <= 0}
                    value={displayTime}
                    onMouseDown={() => {
                      setIsSeeking(true);
                      setSeekPreview(displayTime);
                    }}
                    onTouchStart={() => {
                      setIsSeeking(true);
                      setSeekPreview(displayTime);
                    }}
                    onChange={(e) => setSeekPreview(parseFloat(e.target.value))}
                    onMouseUp={(e) => {
                      const target = parseFloat((e.target as HTMLInputElement).value);
                      setIsSeeking(false);
                      onSeek(target);
                    }}
                    onTouchEnd={(e) => {
                      const target = parseFloat((e.target as HTMLInputElement).value);
                      setIsSeeking(false);
                      onSeek(target);
                    }}
                    className="absolute inset-0 w-full h-full opacity-0 cursor-pointer disabled:cursor-not-allowed"
                  />
                </div>
                <div className="flex items-center justify-between text-[11px] font-mono text-zinc-400">
                  <span>{formatTime(displayTime)}</span>
                  <span>{formatTime(effectiveDuration)}</span>
                </div>
              </div>

              {/* Playback Controls */}
              <div className="flex items-center justify-center gap-5">
                <button
                  type="button"
                  onClick={onPrev}
                  className={`w-11 h-11 rounded-full flex items-center justify-center transition-colors cursor-pointer ${
                    isLight ? 'hover:bg-slate-100 text-slate-700' : 'hover:bg-white/10 text-zinc-300 hover:text-white'
                  }`}
                  title={isVi ? 'Bài trước' : 'Previous'}
                >
                  <SkipBack className="w-5 h-5 fill-current" />
                </button>

                <button
                  type="button"
                  onClick={onTogglePlay}
                  style={{
                    backgroundColor: accentColor,
                    color: getContrastTextColor(accentColor),
                    boxShadow: `0 0 24px ${accentColor}45`,
                  }}
                  className="w-14 h-14 rounded-full flex items-center justify-center hover:scale-105 active:scale-95 transition-transform cursor-pointer shadow-xl"
                  title={isPlaying ? (isVi ? 'Tạm dừng' : 'Pause') : (isVi ? 'Phát' : 'Play')}
                >
                  {isPlaying ? (
                    <Pause className="w-6 h-6 fill-current" />
                  ) : (
                    <Play className="w-6 h-6 fill-current ml-0.5" />
                  )}
                </button>

                <button
                  type="button"
                  onClick={onNext}
                  className={`w-11 h-11 rounded-full flex items-center justify-center transition-colors cursor-pointer ${
                    isLight ? 'hover:bg-slate-100 text-slate-700' : 'hover:bg-white/10 text-zinc-300 hover:text-white'
                  }`}
                  title={isVi ? 'Bài tiếp theo' : 'Next'}
                >
                  <SkipForward className="w-5 h-5 fill-current" />
                </button>
              </div>

              {/* Desktop Volume Bar */}
              <div
                className={`px-3.5 py-2.5 rounded-xl border flex items-center gap-3 ${
                  isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/10'
                }`}
              >
                <button
                  type="button"
                  onClick={() => onVolumeChange(safeVolume === 0 ? lastNonZeroVol : 0)}
                  className="text-zinc-400 hover:text-white transition-colors cursor-pointer shrink-0"
                  title={safeVolume === 0 ? (isVi ? 'Bật tiếng' : 'Unmute') : (isVi ? 'Tắt tiếng' : 'Mute')}
                >
                  {safeVolume === 0 ? (
                    <VolumeX className="w-4 h-4" style={{ color: accentColor }} />
                  ) : (
                    <Volume2 className="w-4 h-4" />
                  )}
                </button>

                <div className="relative flex-1 h-5 flex items-center cursor-pointer">
                  <div
                    className={`w-full h-1.5 rounded-full overflow-hidden ${
                      isLight ? 'bg-slate-200' : 'bg-white/10'
                    }`}
                  >
                    <div
                      className="h-full rounded-full"
                      style={{ width: `${safeVolume * 100}%`, backgroundColor: accentColor }}
                    />
                  </div>
                  <input
                    type="range"
                    min={0}
                    max={1}
                    step={0.01}
                    value={safeVolume}
                    onChange={(e) => onVolumeChange(parseFloat(e.target.value))}
                    className="absolute inset-0 w-full h-full opacity-0 cursor-pointer"
                  />
                </div>

                <span className="w-9 text-right text-[11px] font-mono text-zinc-400 shrink-0">
                  {Math.round(safeVolume * 100)}%
                </span>
              </div>

              {/* Desktop Queue */}
              <div className="space-y-2">
                <div className="flex items-center justify-between">
                  <span className="text-[11px] font-mono font-bold uppercase tracking-wider text-zinc-400 flex items-center gap-1.5">
                    <ListMusic className="w-3.5 h-3.5" style={{ color: accentColor }} />
                    <span>{isVi ? 'Hàng đợi trên máy tính' : 'Desktop Queue'}</span>
                  </span>
                  <span className="text-[10px] font-mono text-zinc-500">
                    {remoteQueue.length} {isVi ? 'bài' : 'tracks'}
                  </span>
                </div>

                {remoteQueue.length === 0 ? (
                  <div
                    className={`p-4 rounded-xl border text-center text-xs text-zinc-500 ${
                      isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.02] border-white/5'
                    }`}
                  >
                    {isVi ? 'Hàng đợi trên máy tính đang trống.' : 'Desktop queue is empty.'}
                  </div>
                ) : (
                  <div className="max-h-52 overflow-y-auto space-y-1 pr-1">
                    {remoteQueue.slice(0, 50).map((t, idx) => {
                      const isCurrent = currentTrack?.id === t.id;
                      return (
                        <div
                          key={`${t.id}_${idx}`}
                          onClick={() => onPlayTrack(t)}
                          className={`p-2 rounded-xl border flex items-center gap-2.5 cursor-pointer transition-colors group ${
                            isCurrent
                              ? isLight
                                ? 'bg-slate-100 border-slate-300'
                                : 'bg-white/10 border-white/20'
                              : isLight
                              ? 'border-transparent hover:bg-slate-100'
                              : 'border-transparent hover:bg-white/[0.05]'
                          }`}
                        >
                          <div className="w-9 h-9 rounded-lg overflow-hidden bg-black/40 border border-white/10 shrink-0 flex items-center justify-center">
                            {t.cover_art ? (
                              <img
                                src={optimizeThumbnailUrl(t.cover_art, t.path_or_url || t.id)}
                                alt={t.title}
                                referrerPolicy="no-referrer"
                                onError={(e) => handleImageError(e, t.path_or_url || t.id)}
                                className="w-full h-full object-cover"
                              />
                            ) : (
                              <Music className="w-4 h-4 text-zinc-500" />
                            )}
                          </div>
                          <div className="min-w-0 flex-1">
                            <p
                              className="text-xs font-semibold truncate"
                              style={{ color: isCurrent ? accentColor : undefined }}
                            >
                              {t.title}
                            </p>
                            <p className="text-[10px] text-zinc-400 truncate">{t.artist}</p>
                          </div>
                          {onAddToAlbum && (
                            <button
                              type="button"
                              onClick={(e) => {
                                e.stopPropagation();
                                onAddToAlbum(t);
                              }}
                              title={isVi ? 'Thêm vào Album' : 'Add to Album'}
                              className="p-1.5 rounded-lg text-zinc-500 hover:text-white hover:bg-white/10 opacity-70 sm:opacity-0 group-hover:opacity-100 transition-all cursor-pointer shrink-0"
                            >
                              <FolderPlus className="w-3.5 h-3.5" />
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              onRemoveFromQueue(t.id);
                            }}
                            title={isVi ? 'Xoá khỏi hàng đợi' : 'Remove from queue'}
                            className="p-1.5 rounded-lg text-zinc-500 hover:text-rose-400 hover:bg-rose-500/10 opacity-70 sm:opacity-0 group-hover:opacity-100 transition-all cursor-pointer shrink-0"
                          >
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
                        </div>
                      );
                    })}
                  </div>
                )}
              </div>
            </>
          ) : activeTab === 'search' ? (
            /* ──────── TAB 2: TÌM NHẠC PHÁT LÊN PC ──────── */
            <div className="space-y-3">
              <form onSubmit={handleSearchSubmit} className="flex items-center gap-2">
                <div className="relative flex-1">
                  <Search className="w-4 h-4 text-zinc-400 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                  <input
                    type="text"
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                    placeholder={
                      isVi
                        ? 'Tìm bài hát, nghệ sĩ hoặc dán link YT/SC...'
                        : 'Search songs, artists or paste YT/SC link...'
                    }
                    className={`w-full pl-9 pr-8 py-2.5 rounded-xl border text-xs outline-none transition-colors ${
                      isLight
                        ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                        : 'bg-[#121212] border-white/10 text-white placeholder-zinc-500 focus:border-white/30'
                    }`}
                  />
                  {searchQuery && (
                    <button
                      type="button"
                      onClick={() => {
                        setSearchQuery('');
                        setSearchResults([]);
                        setHasSearched(false);
                      }}
                      className="absolute right-2.5 top-1/2 -translate-y-1/2 text-zinc-400 hover:text-white cursor-pointer"
                    >
                      <X className="w-3.5 h-3.5" />
                    </button>
                  )}
                </div>
                <button
                  type="submit"
                  disabled={isSearching || !searchQuery.trim()}
                  style={{
                    backgroundColor: accentColor,
                    color: getContrastTextColor(accentColor),
                  }}
                  className="px-4 py-2.5 rounded-xl text-xs font-bold shrink-0 cursor-pointer hover:opacity-95 disabled:opacity-50 transition-opacity"
                >
                  {isSearching ? <Loader2 className="w-4 h-4 animate-spin" /> : (isVi ? 'Tìm' : 'Go')}
                </button>
              </form>

              {/* Source Filter Pills */}
              <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar">
                {[
                  { key: 'all' as const, label: isVi ? 'Tất cả' : 'All' },
                  { key: 'youtube' as const, label: 'YouTube' },
                  { key: 'soundcloud' as const, label: 'SoundCloud' },
                  { key: 'audius' as const, label: 'Audius' },
                ].map((src) => {
                  const isActive = searchSource === src.key;
                  return (
                    <button
                      key={src.key}
                      type="button"
                      onClick={() => {
                        setSearchSource(src.key);
                        if (searchQuery.trim()) {
                          runSearch(searchQuery, src.key);
                        }
                      }}
                      className={`px-3 py-1 rounded-full text-[11px] font-semibold border transition-all cursor-pointer shrink-0 ${
                        isActive
                          ? 'text-white'
                          : isLight
                          ? 'bg-slate-100 border-slate-200 text-slate-600 hover:text-slate-900'
                          : 'bg-white/[0.04] border-white/10 text-zinc-400 hover:text-white'
                      }`}
                      style={
                        isActive
                          ? {
                              backgroundColor: `${accentColor}25`,
                              borderColor: accentColor,
                              color: accentColor,
                            }
                          : undefined
                      }
                    >
                      {src.label}
                    </button>
                  );
                })}
              </div>

              {/* Results */}
              {isSearching ? (
                <div className="py-10 flex flex-col items-center justify-center gap-2 text-xs text-zinc-400">
                  <Loader2 className="w-6 h-6 animate-spin" style={{ color: accentColor }} />
                  <span>{isVi ? 'Đang tìm kiếm bài hát...' : 'Searching tracks...'}</span>
                </div>
              ) : searchResults.length === 0 ? (
                <div
                  className={`p-6 rounded-2xl border text-center space-y-1.5 ${
                    isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.02] border-white/5'
                  }`}
                >
                  <Music className="w-6 h-6 text-zinc-500 mx-auto" />
                  <p className="text-xs font-semibold text-zinc-400">
                    {hasSearched
                      ? (isVi ? 'Không tìm thấy bài hát nào phù hợp.' : 'No matching tracks found.')
                      : (isVi ? 'Nhập tên bài hát để tìm và phát trực tiếp lên máy tính' : 'Search for a track to play directly on your PC')}
                  </p>
                </div>
              ) : (
                <div className="max-h-[48vh] overflow-y-auto space-y-1.5 pr-1">
                  {searchResults.map((res, idx) => {
                    const key = `${res.source}_${res.url_or_id}_${idx}`;
                    const isAdded = addedResultKey === key;
                    return (
                      <div
                        key={key}
                        onClick={() => {
                          if (isHostOnline) {
                            onPlaySearchResult(res, searchResults);
                          } else if (onAddToAlbum) {
                            onAddToAlbum(searchResultToTrack(res));
                          }
                        }}
                        className={`p-2 rounded-xl border flex items-center gap-2.5 cursor-pointer transition-colors group ${
                          isLight
                            ? 'bg-slate-50/70 hover:bg-slate-100 border-slate-200/80'
                            : 'bg-white/[0.02] hover:bg-white/[0.07] border-white/5'
                        }`}
                      >
                        <div className="w-10 h-10 rounded-lg overflow-hidden bg-black/50 border border-white/10 shrink-0 relative flex items-center justify-center">
                          {res.thumbnail ? (
                            <img
                              src={optimizeThumbnailUrl(res.thumbnail, res.url_or_id)}
                              alt={res.title}
                              referrerPolicy="no-referrer"
                              onError={(e) => handleImageError(e, res.url_or_id)}
                              className="w-full h-full object-cover"
                            />
                          ) : (
                            <Music className="w-4 h-4 text-zinc-500" />
                          )}
                          <div className="absolute inset-0 bg-black/45 flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity">
                            <Play className="w-3.5 h-3.5 fill-current text-white" />
                          </div>
                        </div>

                        <div className="min-w-0 flex-1">
                          <p className="text-xs font-bold truncate">{res.title}</p>
                          <div className="flex items-center gap-1.5 text-[10px] text-zinc-400 truncate mt-0.5">
                            <span className="px-1 py-0.2 rounded bg-white/10 font-mono text-[9px] font-bold text-zinc-300 shrink-0">
                              {sourceLabel(res.source)}
                            </span>
                            <span className="truncate">{res.artist}</span>
                            {res.duration_secs > 0 && (
                              <span className="shrink-0 font-mono">• {formatTime(res.duration_secs)}</span>
                            )}
                          </div>
                        </div>

                        {onAddToAlbum && (
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              onAddToAlbum(searchResultToTrack(res));
                            }}
                            title={isVi ? 'Thêm vào Album' : 'Add to Album'}
                            className={`p-2 rounded-lg border transition-colors cursor-pointer shrink-0 ${
                              isLight
                                ? 'bg-white border-slate-200 text-slate-600 hover:text-slate-900'
                                : 'bg-white/5 border-white/10 text-zinc-300 hover:text-white hover:bg-white/15'
                            }`}
                          >
                            <FolderPlus className="w-3.5 h-3.5" style={{ color: accentColor }} />
                          </button>
                        )}

                        {isHostOnline && (
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              onAddSearchResultToQueue(res);
                              setAddedResultKey(key);
                              setTimeout(() => setAddedResultKey((prev) => (prev === key ? null : prev)), 1500);
                            }}
                            title={isVi ? 'Thêm vào hàng đợi PC' : 'Add to PC queue'}
                            className={`p-2 rounded-lg border transition-colors cursor-pointer shrink-0 ${
                              isAdded
                                ? 'bg-emerald-500/20 border-emerald-500/40 text-emerald-400'
                                : isLight
                                ? 'bg-white border-slate-200 text-slate-600 hover:text-slate-900'
                                : 'bg-white/5 border-white/10 text-zinc-300 hover:text-white hover:bg-white/15'
                            }`}
                          >
                            {isAdded ? <Check className="w-3.5 h-3.5" /> : <Plus className="w-3.5 h-3.5" />}
                          </button>
                        )}
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          ) : (
            /* ──────── TAB 3: ALBUMS ĐÃ ĐỒNG BỘ ──────── */
            <div className="space-y-3">
              {selectedAlbum ? (
                <>
                  <div className="flex items-center justify-between gap-2">
                    <button
                      type="button"
                      onClick={() => setSelectedAlbumId(null)}
                      className={`px-2.5 py-1.5 rounded-xl border text-xs font-semibold flex items-center gap-1.5 cursor-pointer transition-colors ${
                        isLight
                          ? 'bg-slate-100 hover:bg-slate-200 border-slate-300 text-slate-700'
                          : 'bg-white/5 hover:bg-white/10 border-white/10 text-zinc-300 hover:text-white'
                      }`}
                    >
                      <ArrowLeft className="w-3.5 h-3.5" />
                      <span>{isVi ? 'Tất cả Album' : 'All Albums'}</span>
                    </button>

                    {isHostOnline && selectedAlbum.tracks.length > 0 && (
                      <button
                        type="button"
                        onClick={() =>
                          onPlayAlbumTrack(selectedAlbum.tracks[0], selectedAlbum.tracks, selectedAlbum.title)
                        }
                        style={{
                          backgroundColor: accentColor,
                          color: getContrastTextColor(accentColor),
                        }}
                        className="px-3.5 py-1.5 rounded-xl text-xs font-bold flex items-center gap-1.5 cursor-pointer hover:opacity-95 transition-opacity shadow-md"
                      >
                        <Play className="w-3.5 h-3.5 fill-current" />
                        <span>{isVi ? 'Phát tất cả lên PC' : 'Play all on PC'}</span>
                      </button>
                    )}
                  </div>

                  <div
                    className={`p-3 rounded-xl border flex items-center gap-3 ${
                      isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/10'
                    }`}
                  >
                    <div className="w-12 h-12 rounded-xl overflow-hidden bg-black/50 border border-white/10 shrink-0 flex items-center justify-center">
                      {selectedAlbum.cover_art || selectedAlbum.tracks[0]?.cover_art ? (
                        <img
                          src={selectedAlbum.cover_art || selectedAlbum.tracks[0]?.cover_art || ''}
                          alt={selectedAlbum.title}
                          referrerPolicy="no-referrer"
                          className="w-full h-full object-cover"
                        />
                      ) : (
                        <Layers className="w-5 h-5 text-zinc-500" />
                      )}
                    </div>
                    <div className="min-w-0 flex-1">
                      <h4 className="text-sm font-bold truncate">{selectedAlbum.title}</h4>
                      <p className="text-[11px] text-zinc-400">
                        {selectedAlbum.tracks.length} {isVi ? 'bài hát' : 'tracks'}
                      </p>
                    </div>
                  </div>

                  {selectedAlbum.tracks.length === 0 ? (
                    <div className="p-5 text-center text-xs text-zinc-500">
                      {isVi ? 'Album này chưa có bài hát nào.' : 'This album has no tracks yet.'}
                    </div>
                  ) : (
                    <div className="max-h-[42vh] overflow-y-auto space-y-1 pr-1">
                      {selectedAlbum.tracks.map((track, idx) => {
                        const isCurrent = currentTrack?.id === track.id;
                        return (
                          <div
                            key={`${track.id}_${idx}`}
                            onClick={() => {
                              if (isHostOnline) {
                                onPlayAlbumTrack(track, selectedAlbum.tracks, selectedAlbum.title);
                              }
                            }}
                            className={`p-2 rounded-xl border flex items-center gap-2.5 ${isHostOnline ? 'cursor-pointer' : ''} transition-colors group ${
                              isCurrent
                                ? isLight
                                  ? 'bg-slate-100 border-slate-300'
                                  : 'bg-white/10 border-white/20'
                                : isLight
                                ? 'border-transparent hover:bg-slate-100'
                                : 'border-transparent hover:bg-white/[0.05]'
                            }`}
                          >
                            <span className="w-5 text-center text-[10px] font-mono text-zinc-500 shrink-0">
                              {idx + 1}
                            </span>
                            <div className="w-9 h-9 rounded-lg overflow-hidden bg-black/40 border border-white/10 shrink-0 flex items-center justify-center">
                              {track.cover_art ? (
                                <img
                                  src={optimizeThumbnailUrl(track.cover_art, track.path_or_url || track.id)}
                                  alt={track.title}
                                  referrerPolicy="no-referrer"
                                  onError={(e) => handleImageError(e, track.path_or_url || track.id)}
                                  className="w-full h-full object-cover"
                                />
                              ) : (
                                <Music className="w-4 h-4 text-zinc-500" />
                              )}
                            </div>
                            <div className="min-w-0 flex-1">
                              <p
                                className="text-xs font-semibold truncate"
                                style={{ color: isCurrent ? accentColor : undefined }}
                              >
                                {track.title}
                              </p>
                              <p className="text-[10px] text-zinc-400 truncate">{track.artist}</p>
                            </div>
                            {onRemoveTrackFromAlbum && (
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  onRemoveTrackFromAlbum(selectedAlbum.id, track.id);
                                }}
                                title={isVi ? 'Xoá khỏi Album' : 'Remove from Album'}
                                className="p-1.5 rounded-lg text-zinc-500 hover:text-rose-400 hover:bg-rose-500/10 opacity-75 sm:opacity-0 group-hover:opacity-100 transition-all cursor-pointer shrink-0"
                              >
                                <Trash2 className="w-3.5 h-3.5" />
                              </button>
                            )}
                            {isHostOnline && (
                              <Play className="w-3.5 h-3.5 text-zinc-400 opacity-0 group-hover:opacity-100 transition-opacity shrink-0" />
                            )}
                          </div>
                        );
                      })}
                    </div>
                  )}
                </>
              ) : (
                <>
                  {onCreateAlbum && (
                    isCreatingAlbum ? (
                      <form
                        onSubmit={(e) => {
                          e.preventDefault();
                          const clean = newAlbumName.trim();
                          if (!clean) return;
                          onCreateAlbum(clean);
                          setNewAlbumName('');
                          setIsCreatingAlbum(false);
                        }}
                        className="flex items-center gap-2"
                      >
                        <input
                          type="text"
                          value={newAlbumName}
                          onChange={(e) => setNewAlbumName(e.target.value)}
                          placeholder={isVi ? 'Nhập tên Album mới...' : 'New album name...'}
                          autoFocus
                          className={`flex-1 px-3 py-2 rounded-xl border text-xs outline-none ${
                            isLight
                              ? 'bg-slate-50 border-slate-300 text-slate-900'
                              : 'bg-[#121212] border-white/15 text-white placeholder-zinc-500'
                          }`}
                        />
                        <button
                          type="submit"
                          disabled={!newAlbumName.trim()}
                          style={{
                            backgroundColor: accentColor,
                            color: getContrastTextColor(accentColor),
                          }}
                          className="px-3.5 py-2 rounded-xl text-xs font-bold cursor-pointer disabled:opacity-50 shrink-0"
                        >
                          {isVi ? 'Tạo' : 'Create'}
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            setIsCreatingAlbum(false);
                            setNewAlbumName('');
                          }}
                          className="p-2 rounded-xl text-zinc-400 hover:text-white cursor-pointer shrink-0"
                        >
                          <X className="w-4 h-4" />
                        </button>
                      </form>
                    ) : (
                      <button
                        type="button"
                        onClick={() => setIsCreatingAlbum(true)}
                        style={{ borderColor: `${accentColor}45` }}
                        className={`w-full py-2 px-3 rounded-xl border border-dashed text-xs font-bold flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
                          isLight ? 'hover:bg-slate-100 text-slate-800' : 'hover:bg-white/5 text-white'
                        }`}
                      >
                        <Plus className="w-3.5 h-3.5" style={{ color: accentColor }} />
                        <span style={{ color: accentColor }}>{isVi ? 'Tạo Album mới' : 'Create New Album'}</span>
                      </button>
                    )
                  )}

                  {albums.length === 0 ? (
                    <div
                      className={`p-6 rounded-2xl border text-center space-y-1.5 ${
                        isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.02] border-white/5'
                      }`}
                    >
                      <Layers className="w-6 h-6 text-zinc-500 mx-auto" />
                      <p className="text-xs font-semibold text-zinc-400">
                        {isVi
                          ? 'Chưa có Album nào được đồng bộ từ tài khoản của bạn.'
                          : 'No synced albums found on your account.'}
                      </p>
                    </div>
                  ) : (
                    <div className="max-h-[48vh] overflow-y-auto space-y-2 pr-1">
                      {albums.map((album) => {
                        const thumb = album.cover_art || album.tracks[0]?.cover_art || '';
                        return (
                          <div
                            key={album.id}
                            onClick={() => setSelectedAlbumId(album.id)}
                            className={`p-2.5 rounded-2xl border flex items-center gap-3 cursor-pointer transition-colors group ${
                              isLight
                                ? 'bg-slate-50 hover:bg-slate-100 border-slate-200'
                                : 'bg-white/[0.03] hover:bg-white/[0.07] border-white/10'
                            }`}
                          >
                            <div className="w-12 h-12 rounded-xl overflow-hidden bg-black/50 border border-white/10 shrink-0 flex items-center justify-center">
                              {thumb ? (
                                <img
                                  src={thumb}
                                  alt={album.title}
                                  referrerPolicy="no-referrer"
                                  className="w-full h-full object-cover"
                                />
                              ) : (
                                <Layers className="w-5 h-5 text-zinc-500" />
                              )}
                            </div>
                            <div className="min-w-0 flex-1">
                              <p className="text-xs font-bold truncate">{album.title}</p>
                              <p className="text-[10px] text-zinc-400 truncate mt-0.5">
                                {album.tracks.length} {isVi ? 'bài hát' : 'tracks'}
                              </p>
                            </div>
                            {isHostOnline && album.tracks.length > 0 && (
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  onPlayAlbumTrack(album.tracks[0], album.tracks, album.title);
                                }}
                                style={{
                                  backgroundColor: accentColor,
                                  color: getContrastTextColor(accentColor),
                                }}
                                title={isVi ? 'Phát album lên PC' : 'Play album on PC'}
                                className="w-8 h-8 rounded-full flex items-center justify-center shrink-0 cursor-pointer hover:scale-105 transition-transform shadow-md"
                              >
                                <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                              </button>
                            )}
                          </div>
                        );
                      })}
                    </div>
                  )}
                </>
              )}
            </div>
          )}
        </div>

        {/* Compact Now-Playing Bar when browsing Search / Albums tabs */}
        {canShowTabs && isHostOnline && activeTab !== 'player' && currentTrack && (
          <div
            className={`px-4 py-2.5 border-t flex items-center gap-2.5 shrink-0 ${
              isLight ? 'border-slate-200 bg-slate-50' : 'border-white/10 bg-[#08090e]'
            }`}
          >
            <div
              onClick={() => setActiveTab('player')}
              className="flex items-center gap-2.5 min-w-0 flex-1 cursor-pointer"
              title={isVi ? 'Quay lại bảng điều khiển' : 'Back to Controls'}
            >
              <div className="w-9 h-9 rounded-lg overflow-hidden bg-black/50 border border-white/10 shrink-0 flex items-center justify-center">
                {currentTrack.cover_art ? (
                  <img
                    src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                    alt={currentTrack.title}
                    referrerPolicy="no-referrer"
                    onError={(e) => handleImageError(e, currentTrack.path_or_url || currentTrack.id)}
                    className="w-full h-full object-cover"
                  />
                ) : (
                  <Music className="w-4 h-4 text-zinc-500" />
                )}
              </div>
              <div className="min-w-0 flex-1">
                <p className="text-xs font-bold truncate">{currentTrack.title}</p>
                <p className="text-[10px] text-zinc-400 truncate">{currentTrack.artist}</p>
              </div>
            </div>

            <div className="flex items-center gap-1 shrink-0">
              {onAddToAlbum && (
                <button
                  type="button"
                  onClick={() => onAddToAlbum(currentTrack)}
                  title={isVi ? 'Thêm vào Album' : 'Add to Album'}
                  className={`w-8 h-8 rounded-full flex items-center justify-center cursor-pointer transition-colors ${
                    isLight ? 'hover:bg-slate-200 text-slate-700' : 'hover:bg-white/10 text-zinc-300 hover:text-white'
                  }`}
                >
                  <FolderPlus className="w-3.5 h-3.5" style={{ color: accentColor }} />
                </button>
              )}
              <button
                type="button"
                onClick={onTogglePlay}
                style={{
                  backgroundColor: accentColor,
                  color: getContrastTextColor(accentColor),
                }}
                className="w-8 h-8 rounded-full flex items-center justify-center cursor-pointer hover:scale-105 transition-transform"
              >
                {isPlaying ? (
                  <Pause className="w-3.5 h-3.5 fill-current" />
                ) : (
                  <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                )}
              </button>
              <button
                type="button"
                onClick={onNext}
                className={`w-8 h-8 rounded-full flex items-center justify-center cursor-pointer transition-colors ${
                  isLight ? 'hover:bg-slate-200 text-slate-700' : 'hover:bg-white/10 text-zinc-300 hover:text-white'
                }`}
              >
                <SkipForward className="w-4 h-4 fill-current" />
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
};
