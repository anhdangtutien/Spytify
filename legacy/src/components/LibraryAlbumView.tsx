import React, { useEffect, useMemo, useState } from 'react';
import {
  ArrowUpRight,
  FileAudio,
  FolderOpen,
  FolderPlus,
  HardDrive,
  Heart,
  Pause,
  Play,
  RefreshCw,
  Search,
  Shuffle,
  TrendingUp,
  X,
} from 'lucide-react';
import { Track, User } from '../types';
import { TrackTable } from './TrackTable';
import { AudiusIcon, SoundCloudIcon, YoutubeIcon } from './Icons';
import { LanguageCode, getTranslation, pickLang } from '../locales/i18n';
import { getContrastTextColor, handleImageError, optimizeThumbnailUrl } from '../utils/trackUtils';
import { PlatformQuickTag } from '../utils/platformQuickTags';

export type LibraryAlbumViewKey = 'local' | 'youtube' | 'soundcloud' | 'audius' | 'favorites';

interface LibraryAlbumViewProps {
  viewKey: LibraryAlbumViewKey;
  badge: string;
  title: string;
  subtitle?: string;
  folderPath?: string | null;
  sourceTintColor: string;
  tracks: Track[];
  localTracks?: Track[];
  currentTrack: Track | null;
  isPlaying: boolean;
  favorites: Set<string>;
  volume: number;
  onVolumeChange: (vol: number) => void;
  recommendMode: 'fresh' | 'mix' | 'off';
  onCycleRecommendMode: () => void;
  onTrackSelect: (track: Track, customQueue?: Track[], customContextLabel?: string) => void;
  onTogglePlay: () => void;
  onToggleFavorite: (trackId: string) => void;
  onAddToAlbum?: (track: Track) => void;
  onDownloadTrack?: (track: Track) => void;
  onRenameTrack?: (track: Track) => void;
  downloadingTrackIds?: Set<string>;
  onOpenMobilePlayer?: () => void;
  onToggleMv?: () => void;
  showMv?: boolean;
  onReorderTracks?: (newTracks: Track[]) => void;
  accentColor: string;
  themeMode?: 'dark' | 'light';
  seasonalTheme?: 'none' | 'christmas';
  language: LanguageCode;
  currentUser?: User | null;
  onSelectFolder?: () => void;
  onSelectAudioFiles?: () => void;
  onRescanLocalFolders?: () => void;
  onCreateAlbumFromDownloaded?: () => void;
  onOpenSearch?: () => void;
  quickQueries?: Array<string | PlatformQuickTag>;
  onRunQuickQuery?: (item: PlatformQuickTag) => void;
}

export const LibraryAlbumView: React.FC<LibraryAlbumViewProps> = ({
  viewKey,
  badge,
  title,
  subtitle,
  folderPath,
  sourceTintColor,
  tracks,
  localTracks,
  currentTrack,
  isPlaying,
  favorites,
  volume,
  onVolumeChange,
  recommendMode,
  onCycleRecommendMode,
  onTrackSelect,
  onTogglePlay,
  onToggleFavorite,
  onAddToAlbum,
  onDownloadTrack,
  onRenameTrack,
  downloadingTrackIds,
  onOpenMobilePlayer,
  onToggleMv,
  showMv,
  onReorderTracks,
  accentColor,
  themeMode = 'dark',
  seasonalTheme = 'none',
  language,
  currentUser,
  onSelectFolder,
  onSelectAudioFiles,
  onRescanLocalFolders,
  onCreateAlbumFromDownloaded,
  onOpenSearch,
  quickQueries,
  onRunQuickQuery,
}) => {
  const [filterQuery, setFilterQuery] = useState('');
  const [isCoverHovered, setIsCoverHovered] = useState(false);

  useEffect(() => {
    setFilterQuery('');
    setIsCoverHovered(false);
  }, [viewKey]);

  const isLight = themeMode === 'light';
  const isChristmas = seasonalTheme === 'christmas';
  const isChristmasLight = isLight && isChristmas;
  const isChristmasDark = !isLight && isChristmas;

  const covers = useMemo(() => {
    const seen = new Set<string>();
    const list: string[] = [];
    for (const track of tracks) {
      const raw = track.cover_art?.trim();
      if (!raw) continue;
      const optimized = optimizeThumbnailUrl(raw) || raw;
      if (seen.has(optimized)) continue;
      seen.add(optimized);
      list.push(optimized);
      if (list.length >= 4) break;
    }
    return list;
  }, [tracks]);

  const heroCoverUrl = covers[0] || '';
  const layer2CoverUrl = covers[1] || covers[0] || '';
  const layer3CoverUrl = covers[2] || covers[1] || covers[0] || '';

  const isViewPlaying = Boolean(
    isPlaying &&
      currentTrack &&
      tracks.some(
        (t) =>
          t.id === currentTrack.id ||
          (Boolean(t.path_or_url) && t.path_or_url === currentTrack.path_or_url)
      )
  );

  const handlePlayAll = () => {
    if (tracks.length === 0) return;
    if (isViewPlaying) {
      onTogglePlay();
    } else {
      onTrackSelect(tracks[0], tracks, title);
    }
  };

  const handleShufflePlay = () => {
    if (tracks.length === 0) return;
    const shuffled = [...tracks];
    for (let i = shuffled.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [shuffled[i], shuffled[j]] = [shuffled[j], shuffled[i]];
    }
    onTrackSelect(shuffled[0], shuffled, title);
  };

  const formatTotalTime = (list: Track[]) => {
    const totalSecs = list.reduce((acc, t) => acc + (t.duration_secs || 0), 0);
    const mins = Math.floor(totalSecs / 60);
    if (mins >= 60) {
      const hrs = Math.floor(mins / 60);
      const remMins = mins % 60;
      return remMins > 0
        ? pickLang(language, {
            vi: `${hrs} giờ ${remMins} phút`,
            en: `${hrs} hr ${remMins} min`,
            ja: `${hrs}時間${remMins}分`,
            zh: `${hrs}小时${remMins}分钟`,
            ko: `${hrs}시간 ${remMins}분`,
          })
        : pickLang(language, {
            vi: `${hrs} giờ`,
            en: `${hrs} hr`,
            ja: `${hrs}時間`,
            zh: `${hrs}小时`,
            ko: `${hrs}시간`,
          });
    }
    return getTranslation(language, 'album.minutes', { mins });
  };

  const renderSourceEmblem = (sizeClass: string) => {
    switch (viewKey) {
      case 'youtube':
        return <YoutubeIcon className={`${sizeClass} text-red-400`} />;
      case 'soundcloud':
        return <SoundCloudIcon className={`${sizeClass} text-orange-400`} />;
      case 'audius':
        return <AudiusIcon className={sizeClass} style={{ color: sourceTintColor }} />;
      case 'favorites':
        return <Heart className={`${sizeClass} text-rose-400 fill-rose-400`} />;
      case 'local':
      default:
        return <HardDrive className={sizeClass} style={{ color: sourceTintColor }} />;
    }
  };

  const pillActionClass = isChristmasLight
    ? 'bg-white/85 border-[#ccd9e7] hover:border-[#7da0c4] text-slate-700 hover:text-slate-950 hover:bg-white shadow-sm'
    : isLight
    ? 'bg-white/80 border-slate-900/12 hover:border-slate-900/30 text-slate-700 hover:text-slate-950 hover:bg-white shadow-sm'
    : isChristmasDark
    ? 'border-[#1e4232] hover:border-emerald-400/45 text-emerald-50/85 hover:text-white hover:bg-[#143024]'
    : 'border-white/15 hover:border-white/35 text-zinc-200 hover:text-white hover:bg-white/[0.06]';

  return (
    <div
      className={`relative rounded-2xl overflow-visible border transition-colors select-none ${
        isCoverHovered ? 'z-30' : 'z-10'
      } ${
        isChristmasLight
          ? 'bg-[#f7fafd] border-[#ccd9e7] shadow-[0_14px_40px_rgba(20,34,44,0.08)]'
          : isLight
          ? 'bg-[#f6f4ef] border-slate-900/[0.08] shadow-[0_14px_40px_rgba(15,23,42,0.08)]'
          : isChristmasDark
          ? 'bg-[#091712]/80 backdrop-blur-2xl border-[#173025] shadow-[0_20px_60px_rgba(0,0,0,0.58)]'
          : 'bg-[#07070a]/80 backdrop-blur-2xl border-white/[0.06] shadow-[0_20px_60px_rgba(0,0,0,0.65)]'
      }`}
    >
      {/* Hero Header with Ambient Backdrop (matching AlbumsView detail layout) */}
      <div className="relative overflow-visible px-5 sm:px-7 pt-14 sm:pt-16 lg:pt-20 pb-6">
        {/* Ambient Gradient Layer */}
        <div className="absolute inset-0 pointer-events-none overflow-hidden rounded-t-2xl">
          {heroCoverUrl ? (
            <img
              src={heroCoverUrl}
              alt=""
              referrerPolicy="no-referrer"
              aria-hidden="true"
              className={`w-full h-full object-cover scale-125 blur-3xl ${
                isLight ? 'opacity-30 saturate-125' : 'opacity-25 saturate-125'
              }`}
            />
          ) : (
            <div
              className="w-full h-full"
              style={{
                background: isChristmasLight
                  ? `linear-gradient(180deg, ${sourceTintColor}28 0%, #f7fafd 100%)`
                  : isLight
                  ? `linear-gradient(180deg, ${sourceTintColor}28 0%, #f6f4ef 100%)`
                  : isChristmasDark
                  ? `linear-gradient(180deg, ${sourceTintColor}38 0%, #091712 100%)`
                  : `linear-gradient(180deg, ${sourceTintColor}24 0%, #07070a 100%)`,
              }}
            />
          )}
          <div
            className={`absolute inset-0 ${
              isChristmasLight
                ? 'bg-gradient-to-b from-[#f7fafd]/45 via-[#f7fafd]/80 to-[#f7fafd]'
                : isLight
                ? 'bg-gradient-to-b from-[#f6f4ef]/45 via-[#f6f4ef]/80 to-[#f6f4ef]'
                : isChristmasDark
                ? 'bg-gradient-to-b from-[#06110d]/35 via-[#091712]/68 to-[#091712]'
                : 'bg-gradient-to-b from-[#050508]/55 via-[#07070a]/82 to-[#07070a]'
            }`}
          />
        </div>

        {/* Main Hero Content: Square Cover with 3-Layer Vinyl Hover + Metadata */}
        <div className="relative z-10 flex flex-col sm:flex-row items-center sm:items-end gap-6 sm:gap-8">
          <div
            data-keep-dark="true"
            onMouseEnter={() => setIsCoverHovered(true)}
            onMouseLeave={() => setIsCoverHovered(false)}
            className="relative w-40 h-40 sm:w-48 sm:h-48 lg:w-[228px] lg:h-[228px] shrink-0 group/cover"
          >
            {/* Layer 3 (Back-most tilted obsidian sleeve on hover) */}
            <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#181820] border border-white/[0.14] shadow-[0_10px_24px_rgba(0,0,0,0.45)] pointer-events-none z-[1] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.96] transition-all duration-300 ease-out group-hover/cover:opacity-100 group-hover/cover:translate-x-4 group-hover/cover:-translate-y-3 group-hover/cover:rotate-[4.5deg] group-hover/cover:scale-100">
              {layer3CoverUrl && (
                <img
                  src={layer3CoverUrl}
                  alt=""
                  aria-hidden="true"
                  referrerPolicy="no-referrer"
                  className="w-full h-full object-cover object-center opacity-45 brightness-75"
                />
              )}
              <div className="absolute inset-0 bg-gradient-to-b from-black/20 to-black/75" />
            </div>

            {/* Layer 2 (Middle tilted obsidian sleeve on hover) */}
            <div className="absolute inset-0 rounded-2xl overflow-hidden bg-[#121219] border border-white/[0.16] shadow-[0_12px_28px_rgba(0,0,0,0.55)] pointer-events-none z-[2] opacity-0 translate-x-0 translate-y-0 rotate-0 scale-[0.98] transition-all duration-300 ease-out group-hover/cover:opacity-100 group-hover/cover:translate-x-2 group-hover/cover:-translate-y-1.5 group-hover/cover:rotate-[2.2deg] group-hover/cover:scale-100">
              {layer2CoverUrl && (
                <img
                  src={layer2CoverUrl}
                  alt=""
                  aria-hidden="true"
                  referrerPolicy="no-referrer"
                  className="w-full h-full object-cover object-center opacity-70 brightness-90"
                />
              )}
              <div className="absolute inset-0 bg-gradient-to-b from-black/10 to-black/65" />
            </div>

            {/* Peeking Spinning Glossy Black Vinyl Record Disc */}
            <div className="absolute top-0 left-1/2 -translate-x-1/2 w-[88%] aspect-square rounded-full pointer-events-none z-[5] opacity-0 translate-y-2 scale-90 transition-all duration-500 ease-out group-hover/cover:opacity-100 group-hover/cover:-translate-y-[36%] group-hover/cover:scale-100 shadow-[0_12px_32px_rgba(0,0,0,0.92)]">
              <div
                className="spytify-vinyl-disc relative w-full h-full rounded-full overflow-hidden flex items-center justify-center"
                style={{ backgroundColor: '#08080c' }}
              >
                {heroCoverUrl && (
                  <img
                    src={heroCoverUrl}
                    alt=""
                    aria-hidden="true"
                    referrerPolicy="no-referrer"
                    className="absolute inset-0 w-full h-full object-cover object-center opacity-[0.2] saturate-125 scale-105"
                  />
                )}
                <div
                  className="absolute inset-0 rounded-full pointer-events-none"
                  style={{
                    background:
                      'repeating-radial-gradient(circle at center, rgba(6,6,10,0.92) 0px, rgba(6,6,10,0.92) 1.5px, rgba(34,34,46,0.72) 2.5px, rgba(8,8,12,0.94) 4px)',
                  }}
                />
                <div className="absolute inset-[14%] rounded-full border border-white/[0.12] pointer-events-none" />
                <div
                  className="w-[54%] h-[54%] rounded-full overflow-hidden relative flex items-center justify-center shadow-[0_0_0_2px_rgba(0,0,0,0.88),0_0_0_3px_rgba(255,255,255,0.22)]"
                  style={{
                    background: `radial-gradient(circle at 35% 30%, ${sourceTintColor}, #14141c 88%)`,
                  }}
                >
                  {heroCoverUrl && (
                    <img
                      src={heroCoverUrl}
                      alt=""
                      aria-hidden="true"
                      referrerPolicy="no-referrer"
                      className="absolute inset-0 w-full h-full object-cover object-center"
                    />
                  )}
                  <span className="absolute inset-[7%] rounded-full border border-white/25 pointer-events-none" />
                  <span
                    className="w-[16%] h-[16%] rounded-full ring-1 ring-white/35 shadow-inner z-10"
                    style={{ backgroundColor: '#09090c' }}
                  />
                </div>
              </div>
              <div
                className="absolute inset-0 rounded-full pointer-events-none ring-1 ring-white/20"
                style={{
                  background:
                    'conic-gradient(from 35deg, transparent 0deg, rgba(255,255,255,0.24) 28deg, transparent 62deg, transparent 195deg, rgba(255,255,255,0.14) 225deg, transparent 262deg)',
                }}
              />
            </div>

            {/* Layer 1 (Front Square Outer Sleeve: 2x2 Mosaic / Single Cover / Branded Fallback) */}
            <div
              className="absolute inset-0 rounded-2xl overflow-hidden bg-[#0e0e14] border border-white/[0.14] z-10 shadow-[0_18px_48px_rgba(0,0,0,0.7)] transition-all duration-300 ease-out group-hover/cover:-translate-x-1 group-hover/cover:translate-y-0.5 group-hover/cover:scale-[1.01] flex items-center justify-center"
              style={
                covers.length === 0
                  ? {
                      background: `linear-gradient(135deg, ${sourceTintColor}45 0%, #14141d 100%)`,
                    }
                  : undefined
              }
            >
              {covers.length >= 4 ? (
                <div className="grid grid-cols-2 grid-rows-2 w-full h-full">
                  {covers.slice(0, 4).map((src, idx) => (
                    <img
                      key={`${src}-${idx}`}
                      src={src}
                      alt={`${title} ${idx + 1}`}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e)}
                      className="w-full h-full object-cover object-center"
                    />
                  ))}
                </div>
              ) : heroCoverUrl ? (
                <img
                  src={heroCoverUrl}
                  alt={title}
                  referrerPolicy="no-referrer"
                  onError={(e) => handleImageError(e)}
                  className="w-full h-full object-cover object-center"
                />
              ) : (
                <div className="flex flex-col items-center justify-center gap-2">
                  {renderSourceEmblem('w-14 h-14 sm:w-16 sm:h-16')}
                </div>
              )}

              {/* Subtle corner source badge when artwork covers are shown */}
              {covers.length > 0 && (
                <div className="absolute bottom-2.5 right-2.5 w-8 h-8 rounded-xl bg-black/65 backdrop-blur-md border border-white/15 flex items-center justify-center shadow-lg pointer-events-none">
                  {renderSourceEmblem('w-4 h-4')}
                </div>
              )}
            </div>
          </div>

          <div className="flex-1 min-w-0 w-full space-y-2 text-center sm:text-left">
            <p className={`text-xs font-semibold ${isLight ? 'text-slate-600' : 'text-white/85'}`}>
              {badge}
            </p>
            <h1
              className={`${
                title.length > 28
                  ? 'text-2xl sm:text-4xl'
                  : 'text-3xl sm:text-5xl lg:text-[48px]'
              } font-black tracking-tight leading-[1.06] break-words ${
                isLight
                  ? 'text-slate-900'
                  : 'text-white drop-shadow-[0_2px_14px_rgba(0,0,0,0.45)]'
              }`}
            >
              {title}
            </h1>
            {subtitle && (
              <p
                className={`text-xs sm:text-sm max-w-2xl line-clamp-2 mx-auto sm:mx-0 ${
                  isLight ? 'text-slate-600' : 'text-white/70'
                }`}
              >
                {subtitle}
              </p>
            )}
            {folderPath && (
              <p
                className={`text-[11px] truncate max-w-xl mx-auto sm:mx-0 ${
                  isLight ? 'text-slate-500' : 'text-zinc-400'
                }`}
                title={folderPath}
              >
                {pickLang(language, {
                  vi: 'Thư mục:',
                  en: 'Folder:',
                  ja: 'フォルダ:',
                  zh: '文件夹:',
                  ko: '폴더:',
                })}{' '}
                <span className={isLight ? 'text-slate-800 font-medium' : 'text-zinc-200 font-medium'}>
                  {folderPath}
                </span>
              </p>
            )}
            <div
              className={`flex flex-wrap items-center justify-center sm:justify-start gap-x-2 gap-y-1 text-xs pt-1 ${
                isLight ? 'text-slate-600' : 'text-white/75'
              }`}
            >
              {currentUser && (
                <>
                  <span className="inline-flex items-center gap-1.5">
                    {currentUser.avatar ? (
                      <img
                        src={currentUser.avatar}
                        alt={currentUser.display_name || currentUser.username}
                        className={`w-5 h-5 rounded-full object-cover ring-1 ${
                          isLight ? 'ring-slate-900/15' : 'ring-white/20'
                        }`}
                      />
                    ) : (
                      <span
                        className={`w-5 h-5 rounded-full inline-flex items-center justify-center text-[10px] font-bold ring-1 ${
                          isLight ? 'ring-slate-900/15' : 'ring-white/20'
                        }`}
                        style={{
                          backgroundColor: `${accentColor}40`,
                          color: '#ffffff',
                        }}
                      >
                        {(currentUser.display_name || currentUser.username || 'U').charAt(0).toUpperCase()}
                      </span>
                    )}
                    <span className={`font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {currentUser.display_name || currentUser.username}
                    </span>
                  </span>
                  <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
                </>
              )}
              <span>{getTranslation(language, 'album.trackCount', { count: tracks.length })}</span>
              <span className={isLight ? 'text-slate-400' : 'text-white/45'}>•</span>
              <span>{formatTotalTime(tracks)}</span>
            </div>
          </div>
        </div>
      </div>

      {/* Action Bar (Play Circle + Shuffle + Source Actions + Inline Search) */}
      <div className="px-5 sm:px-7 py-4 flex items-center justify-between gap-3 flex-wrap bg-transparent">
        <div className="flex items-center gap-2.5 sm:gap-3.5 flex-wrap">
          {/* Primary Circular Play/Pause Button */}
          <button
            type="button"
            onClick={handlePlayAll}
            disabled={tracks.length === 0}
            style={{
              backgroundColor: accentColor,
              color: getContrastTextColor(accentColor),
            }}
            title={
              isViewPlaying
                ? pickLang(language, {
                    vi: 'Tạm dừng',
                    en: 'Pause',
                    ja: '一時停止',
                    zh: '暂停',
                    ko: '일시정지',
                  })
                : getTranslation(language, 'album.playAll')
            }
            className={`w-12 h-12 sm:w-14 sm:h-14 rounded-full flex items-center justify-center hover:scale-105 active:scale-95 transition-transform cursor-pointer disabled:opacity-40 disabled:hover:scale-100 ${
              isLight
                ? 'shadow-[0_8px_22px_rgba(15,23,42,0.16)]'
                : 'shadow-[0_8px_24px_rgba(0,0,0,0.45)]'
            }`}
          >
            {isViewPlaying ? (
              <Pause className="w-5 h-5 sm:w-6 sm:h-6 fill-current" />
            ) : (
              <Play className="w-5 h-5 sm:w-6 sm:h-6 fill-current ml-0.5" />
            )}
          </button>

          {/* Shuffle Play */}
          <button
            type="button"
            onClick={handleShufflePlay}
            disabled={tracks.length === 0}
            title={pickLang(language, {
              vi: 'Phát ngẫu nhiên',
              en: 'Shuffle play',
              ja: 'シャッフル再生',
              zh: '随机播放',
              ko: '셔플 재생',
            })}
            className={`w-10 h-10 rounded-full flex items-center justify-center transition-colors cursor-pointer disabled:opacity-35 ${
              isChristmasLight
                ? 'text-slate-600 hover:text-slate-950 hover:bg-[#e2ebf4]'
                : isLight
                ? 'text-slate-600 hover:text-slate-950 hover:bg-slate-900/[0.06]'
                : isChristmasDark
                ? 'text-emerald-100/70 hover:text-white hover:bg-[#143024]'
                : 'text-zinc-400 hover:text-white hover:bg-white/[0.07]'
            }`}
          >
            <Shuffle className="w-5 h-5" />
          </button>

          {/* Local Folder Picker */}
          {onSelectFolder && (
            <button
              type="button"
              onClick={onSelectFolder}
              className={`h-9 px-3.5 rounded-full border text-xs font-medium inline-flex items-center gap-1.5 transition-colors cursor-pointer ${pillActionClass}`}
              title={pickLang(language, {
                vi: 'Chọn thư mục chứa nhạc — hộp thoại Windows sẽ chỉ hiện thư mục con và tự quét tất cả file .m4a, .mp4, .mp3, .flac bên trong',
                en: 'Select a music folder — OS folder picker hides individual files and scans all .m4a, .mp4, .mp3, .flac tracks inside recursively',
                ja: '音楽フォルダを選択 — OSのフォルダ選択ではファイルは非表示になりますが、中の .m4a・.mp4・.mp3・.flac をすべて自動スキャンします',
                zh: '选择音乐文件夹 — 系统文件夹选择器仅显示子文件夹，选定后会自动扫描其中所有 .m4a、.mp4、.mp3、.flac 音频',
                ko: '음악 폴더 선택 — OS 폴더 선택 창에서는 파일이 숨겨지지만 선택 시 내부의 모든 .m4a, .mp4, .mp3, .flac 파일을 자동 스캔합니다',
              })}
            >
              <FolderOpen className="w-3.5 h-3.5 opacity-85" />
              <span>{pickLang(language, { vi: 'Chọn thư mục', en: 'Select Folder', ja: 'フォルダを選択', zh: '选择文件夹', ko: '폴더 선택' })}</span>
            </button>
          )}

          {/* Direct Audio File Picker (shows .m4a, .mp4, .mp3, .flac directly) */}
          {onSelectAudioFiles && (
            <button
              type="button"
              onClick={onSelectAudioFiles}
              className={`h-9 px-3.5 rounded-full border text-xs font-medium inline-flex items-center gap-1.5 transition-colors cursor-pointer ${pillActionClass}`}
              title={pickLang(language, {
                vi: 'Mở trình chọn từng file để thấy và thêm trực tiếp file .m4a, .mp4, .mp3, .flac, .wav...',
                en: 'Pick individual audio/video files (.m4a, .mp4, .mp3, .flac, .wav...) directly',
                ja: '.m4a / .mp4 / .mp3 / .flac などのファイルを直接選択',
                zh: '直接浏览并添加 .m4a、.mp4、.mp3、.flac 等文件',
                ko: '.m4a, .mp4, .mp3, .flac 등의 파일을 직접 선택',
              })}
            >
              <FileAudio className="w-3.5 h-3.5 opacity-85" />
              <span>{pickLang(language, { vi: 'Thêm file nhạc', en: 'Add Audio Files', ja: '曲ファイル追加', zh: '添加音频文件', ko: '음악 파일 추가' })}</span>
            </button>
          )}

          {/* Manual Rescan All Saved Folders */}
          {onRescanLocalFolders && (
            <button
              type="button"
              onClick={onRescanLocalFolders}
              className={`h-9 px-3.5 rounded-full border text-xs font-medium inline-flex items-center gap-1.5 transition-colors cursor-pointer ${pillActionClass}`}
              title={pickLang(language, {
                vi: 'Quét lại tự động tất cả thư mục đã lưu và các thư mục con (.m4a, .mp4, .mp3, .flac)',
                en: 'Re-scan all saved folders and subfolders recursively',
                ja: '保存済みフォルダとサブフォルダを再スキャン',
                zh: '重新扫描所有已保存文件夹及其子目录',
                ko: '저장된 모든 폴더와 하위 폴더 다시 스캔',
              })}
            >
              <RefreshCw className="w-3.5 h-3.5 opacity-85" />
              <span>{pickLang(language, { vi: 'Quét lại', en: 'Rescan', ja: '再スキャン', zh: '重新扫描', ko: '다시 스캔' })}</span>
            </button>
          )}

          {/* Create Album From Local/Downloaded Tracks */}
          {onCreateAlbumFromDownloaded && tracks.length > 0 && (
            <button
              type="button"
              onClick={onCreateAlbumFromDownloaded}
              className={`h-9 px-3.5 rounded-full border text-xs font-medium inline-flex items-center gap-1.5 transition-colors cursor-pointer ${pillActionClass}`}
              title={pickLang(language, {
                vi: 'Tạo album mới từ tất cả bài hát đã tải về máy',
                en: 'Create new album from downloaded tracks',
                ja: 'ダウンロード済みの曲から新しいアルバムを作成',
                zh: '用已下载歌曲创建新专辑',
                ko: '다운로드한 곡으로 새 앨범 만들기',
              })}
            >
              <FolderPlus className="w-3.5 h-3.5" style={{ color: accentColor }} />
              <span>{pickLang(language, { vi: 'Tạo Album', en: 'Create Album', ja: 'アルバム作成', zh: '创建专辑', ko: '앨범 만들기' })}</span>
            </button>
          )}

          {/* Online Find Song Action */}
          {onOpenSearch && (
            <button
              type="button"
              onClick={onOpenSearch}
              className={`h-9 px-3.5 rounded-full border text-xs font-medium inline-flex items-center gap-1.5 transition-colors cursor-pointer ${pillActionClass}`}
              title={getTranslation(language, 'stream.findSong')}
            >
              <Search className="w-3.5 h-3.5 opacity-85" />
              <span>{getTranslation(language, 'stream.findSong')}</span>
              <ArrowUpRight className="w-3.5 h-3.5 opacity-75" />
            </button>
          )}
        </div>

        {/* Right In-Library Search Box */}
        {tracks.length > 0 && (
          <div className="relative w-44 sm:w-56">
            <Search
              className={`w-3.5 h-3.5 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none ${
                isLight ? 'text-slate-400' : isChristmasDark ? 'text-emerald-200/50' : 'text-zinc-400'
              }`}
            />
            <input
              type="text"
              value={filterQuery}
              onChange={(e) => setFilterQuery(e.target.value)}
              placeholder={pickLang(language, {
                vi: 'Tìm trong danh sách...',
                en: 'Search in list...',
                ja: 'リスト内を検索...',
                zh: '在列表中搜索...',
                ko: '목록에서 검색...',
              })}
              className={`w-full pl-8 pr-7 py-1.5 rounded-full border text-xs outline-none transition-colors ${
                isChristmasLight
                  ? 'bg-white/90 hover:bg-white focus:bg-white border-[#ccd9e7] focus:border-[#7da0c4] text-slate-900 placeholder:text-slate-500 shadow-sm'
                  : isLight
                  ? 'bg-white/85 hover:bg-white focus:bg-white border-slate-900/12 focus:border-slate-900/30 text-slate-900 placeholder:text-slate-500 shadow-sm'
                  : isChristmasDark
                  ? 'bg-[#0e221a]/85 hover:bg-[#132d22] focus:bg-[#153326] border-[#1e4232] focus:border-emerald-400/40 text-white placeholder:text-emerald-100/45'
                  : 'bg-white/[0.06] hover:bg-white/[0.09] focus:bg-white/[0.11] border-white/[0.08] focus:border-white/25 text-white placeholder:text-zinc-500'
              }`}
            />
            {filterQuery && (
              <button
                type="button"
                onClick={() => setFilterQuery('')}
                aria-label={pickLang(language, {
                  vi: 'Xóa tìm kiếm',
                  en: 'Clear search',
                  ja: '検索をクリア',
                  zh: '清除搜索',
                  ko: '검색 지우기',
                })}
                className={`absolute right-2 top-1/2 -translate-y-1/2 p-0.5 cursor-pointer ${
                  isLight ? 'text-slate-400 hover:text-slate-800' : 'text-zinc-400 hover:text-white'
                }`}
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>
        )}
      </div>

      {/* Compact Quick Discovery Chips (for Online Libraries) */}
      {quickQueries && quickQueries.length > 0 && onRunQuickQuery && (
        <div className="px-5 sm:px-7 pb-3 flex flex-wrap items-center gap-1.5">
          {quickQueries.map((item) => {
            const tag: PlatformQuickTag =
              typeof item === 'string' ? { id: item, label: item, query: item } : item;
            return (
              <button
                key={tag.id}
                type="button"
                onClick={() => onRunQuickQuery(tag)}
                style={tag.isTrending ? { borderColor: `${sourceTintColor}45` } : undefined}
                className={`px-3 py-1 rounded-full border text-xs inline-flex items-center gap-1.5 cursor-pointer transition-colors ${
                  tag.isTrending ? 'font-semibold' : ''
                } ${
                  isChristmasLight
                    ? 'bg-white/75 hover:bg-white border-[#ccd9e7] text-slate-700 hover:text-slate-950'
                    : isLight
                    ? 'bg-white/75 hover:bg-white border-slate-900/10 text-slate-700 hover:text-slate-950'
                    : isChristmasDark
                    ? 'bg-[#0d2219]/80 hover:bg-[#143125] border-[#1e4232] text-emerald-100/80 hover:text-white'
                    : 'bg-white/[0.04] hover:bg-white/[0.09] border-white/[0.08] text-zinc-300 hover:text-white'
                }`}
              >
                {renderSourceEmblem('w-3 h-3')}
                {tag.isTrending && <TrendingUp className="w-3 h-3 opacity-85" />}
                <span>{tag.label}</span>
              </button>
            );
          })}
        </div>
      )}

      {/* Borderless Spotify-style Track Table */}
      <div className="px-2 sm:px-5 pb-6">
        <TrackTable
          tracks={tracks}
          localTracks={localTracks}
          currentTrack={currentTrack}
          isPlaying={isPlaying}
          favorites={favorites}
          volume={volume}
          onVolumeChange={onVolumeChange}
          recommendMode={recommendMode}
          onCycleRecommendMode={onCycleRecommendMode}
          onTrackSelect={(track) => onTrackSelect(track)}
          onTogglePlay={onTogglePlay}
          accentColor={accentColor}
          language={language}
          onDownloadTrack={onDownloadTrack}
          onRenameTrack={onRenameTrack}
          downloadingTrackIds={downloadingTrackIds}
          onOpenMobilePlayer={onOpenMobilePlayer}
          onToggleMv={onToggleMv}
          showMv={showMv}
          onAddToAlbum={onAddToAlbum}
          onReorderTracks={onReorderTracks}
          onToggleFavorite={onToggleFavorite}
          externalFilterQuery={filterQuery}
          hideSearchBar
        />
      </div>
    </div>
  );
};
