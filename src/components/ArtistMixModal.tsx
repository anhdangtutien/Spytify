import React, { useEffect } from 'react';
import {
  Play,
  Shuffle,
  X,
  Heart,
  Clock,
  FolderPlus,
  FolderCheck,
  Library,
} from 'lucide-react';
import { ArtistMix, SearchResult, Track } from '../types';
import { LanguageCode, getTranslation } from '../locales/i18n';
import {
  DEFAULT_COVER_FALLBACK,
  getContrastTextColor,
  handleImageError,
} from '../utils/trackUtils';

export interface ArtistMixModalProps {
  mix: ArtistMix;
  onClose: () => void;
  language: LanguageCode;
  accentColor: string;
  currentTrack?: Track | null;
  isPlaying?: boolean;
  favorites?: Set<string>;
  albums?: { title: string }[];
  onPlayArtistMix?: (mix: ArtistMix, startTrackOrIndex: SearchResult | number) => void;
  onPlaySearchResult?: (result: SearchResult, allResults?: SearchResult[]) => void;
  onSaveArtistMixAsAlbum?: (mix: ArtistMix) => void;
  onNavigateToAlbums?: () => void;
  onAddToAlbum?: (track: Track) => void;
  onToggleFavorite?: (trackId: string) => void;
}

function formatTrackDuration(secs: number): string {
  const safe = Math.max(0, Math.floor(Number(secs) || 0));
  const h = Math.floor(safe / 3600);
  const m = Math.floor((safe % 3600) / 60);
  const s = safe % 60;
  if (h > 0) {
    return `${h}:${m.toString().padStart(2, '0')}:${s.toString().padStart(2, '0')}`;
  }
  return `${m}:${s.toString().padStart(2, '0')}`;
}

function formatTotalDuration(totalSecs: number, language: LanguageCode): string {
  const safe = Math.max(0, Math.floor(totalSecs || 0));
  if (safe <= 0) return '';
  const hours = Math.floor(safe / 3600);
  const minutes = Math.round((safe % 3600) / 60);
  if (hours > 0) {
    return language === 'vi' ? `${hours} giờ ${minutes} phút` : `${hours} hr ${minutes} min`;
  }
  return language === 'vi' ? `${minutes} phút` : `${minutes} min`;
}

export const ArtistMixModal: React.FC<ArtistMixModalProps> = ({
  mix,
  onClose,
  language,
  accentColor,
  currentTrack,
  isPlaying = false,
  favorites,
  albums,
  onPlayArtistMix,
  onPlaySearchResult,
  onSaveArtistMixAsAlbum,
  onNavigateToAlbums,
  onAddToAlbum,
  onToggleFavorite,
}) => {
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        onClose();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onClose]);

  const isArtistMixSaved = Boolean(
    albums &&
      albums.some(
        (a) =>
          a.title.trim().toLowerCase() ===
            (mix.title || `${mix.artist} Album Mix`).trim().toLowerCase() ||
          a.title.trim().toLowerCase() === `${mix.artist} Mix`.toLowerCase()
      )
  );

  const totalSecs = mix.tracks.reduce((acc, t) => acc + (Number(t.duration_secs) || 0), 0);
  const totalDurationLabel = formatTotalDuration(totalSecs, language);

  const handlePlayAll = () => {
    if (onPlayArtistMix) {
      onPlayArtistMix(mix, 0);
    } else if (onPlaySearchResult && mix.tracks.length > 0) {
      onPlaySearchResult(mix.tracks[0], mix.tracks);
    }
  };

  const handleShuffle = () => {
    if (mix.tracks.length === 0) return;
    const shuffledTracks = [...mix.tracks].sort(() => Math.random() - 0.5);
    const shuffledMix: ArtistMix = { ...mix, tracks: shuffledTracks };
    if (onPlayArtistMix) {
      onPlayArtistMix(shuffledMix, 0);
    } else if (onPlaySearchResult) {
      onPlaySearchResult(shuffledTracks[0], shuffledTracks);
    }
  };

  return (
    <div
      onClick={onClose}
      className="fixed inset-0 z-50 flex items-center justify-center p-2.5 sm:p-5 bg-black/75 backdrop-blur-md animate-in fade-in duration-150"
    >
      <div
        onClick={(e) => e.stopPropagation()}
        className="w-full max-w-3xl max-h-[88dvh] sm:max-h-[86vh] bg-[#0a0a0d] border border-white/[0.08] rounded-2xl shadow-[0_24px_80px_rgba(0,0,0,0.85)] flex flex-col relative overflow-hidden animate-in zoom-in-95 duration-150"
      >
        {/* Editorial Hero Header */}
        <div className="px-4 pt-4 pb-4 sm:px-6 sm:pt-6 sm:pb-5 border-b border-white/[0.06] bg-gradient-to-b from-white/[0.03] to-transparent relative">
          <button
            type="button"
            onClick={(e) => {
              e.preventDefault();
              e.stopPropagation();
              onClose();
            }}
            className="absolute top-3.5 right-3.5 sm:top-4 sm:right-4 w-8 h-8 flex items-center justify-center rounded-lg text-zinc-400 hover:text-white hover:bg-white/[0.07] transition-colors cursor-pointer"
            title={getTranslation(language, 'home.close')}
          >
            <X className="w-4 h-4" />
          </button>

          <div className="flex flex-row items-center sm:items-end gap-3.5 sm:gap-5 pr-9">
            <div className="w-20 h-20 sm:w-32 sm:h-32 rounded-xl overflow-hidden bg-zinc-900 border border-white/[0.08] shadow-xl flex-shrink-0">
              <img
                src={mix.cover_art || DEFAULT_COVER_FALLBACK}
                alt={mix.artist}
                referrerPolicy="no-referrer"
                onError={(e) => handleImageError(e, mix.cover_art || undefined)}
                className="w-full h-full object-cover"
              />
            </div>

            <div className="flex-1 min-w-0 text-left">
              <p className="text-[11px] font-medium uppercase tracking-[0.14em] text-zinc-500">
                Album Mix
              </p>
              <h2 className="text-xl sm:text-3xl font-bold text-white tracking-tight truncate mt-0.5">
                {mix.title}
              </h2>
              {mix.description && (
                <p className="hidden sm:block text-[13px] text-zinc-400 truncate mt-1">
                  {mix.description}
                </p>
              )}
              <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-zinc-400 tabular-nums mt-1.5 sm:mt-2">
                <span className="text-zinc-200 font-medium truncate max-w-[160px] sm:max-w-none">
                  {mix.artist}
                </span>
                <span className="text-zinc-600">·</span>
                <span>
                  {mix.track_count} {getTranslation(language, 'home.tracks')}
                </span>
                {totalDurationLabel && (
                  <>
                    <span className="text-zinc-600 hidden sm:inline">·</span>
                    <span className="hidden sm:inline text-zinc-500">{totalDurationLabel}</span>
                  </>
                )}
              </div>
            </div>
          </div>

          {/* Unified Action Row */}
          <div className="flex flex-wrap items-center gap-2 mt-4">
            <button
              type="button"
              onClick={handlePlayAll}
              className="h-9 px-4 rounded-lg font-semibold text-xs flex items-center gap-2 cursor-pointer transition-opacity hover:opacity-90"
              style={{
                backgroundColor: accentColor,
                color: getContrastTextColor(accentColor),
              }}
            >
              <Play className="w-3.5 h-3.5 fill-current" />
              <span>{getTranslation(language, 'home.playAllMix')}</span>
            </button>

            <button
              type="button"
              onClick={handleShuffle}
              className="h-9 px-3.5 rounded-lg bg-white/[0.05] hover:bg-white/[0.09] border border-white/[0.08] text-zinc-200 hover:text-white font-medium text-xs transition-colors cursor-pointer flex items-center gap-2"
            >
              <Shuffle className="w-3.5 h-3.5" />
              <span>{getTranslation(language, 'home.shuffle')}</span>
            </button>

            {onSaveArtistMixAsAlbum && (
              <button
                type="button"
                onClick={() => onSaveArtistMixAsAlbum(mix)}
                className={`h-9 px-3.5 rounded-lg font-medium text-xs transition-colors cursor-pointer border flex items-center gap-2 ${
                  isArtistMixSaved
                    ? 'bg-white/[0.07] border-white/[0.12] text-white hover:bg-white/[0.1]'
                    : 'bg-white/[0.05] border-white/[0.08] text-zinc-200 hover:text-white hover:bg-white/[0.09]'
                }`}
                title={
                  isArtistMixSaved
                    ? getTranslation(language, 'home.inAlbums')
                    : getTranslation(language, 'home.addToAlbums')
                }
              >
                {isArtistMixSaved ? (
                  <>
                    <FolderCheck className="w-3.5 h-3.5" style={{ color: accentColor }} />
                    <span>{getTranslation(language, 'home.inAlbums')}</span>
                  </>
                ) : (
                  <>
                    <FolderPlus className="w-3.5 h-3.5 text-zinc-400" />
                    <span>{getTranslation(language, 'home.addToAlbums')}</span>
                  </>
                )}
              </button>
            )}

            {isArtistMixSaved && onNavigateToAlbums && (
              <button
                type="button"
                onClick={() => {
                  onClose();
                  onNavigateToAlbums();
                }}
                className="h-9 px-3 rounded-lg text-zinc-400 hover:text-white hover:bg-white/[0.06] font-medium text-xs flex items-center gap-1.5 cursor-pointer transition-colors"
                title={
                  language === 'vi'
                    ? 'Mở thư mục Album để nghe hoặc chỉnh sửa'
                    : 'Open Albums folder to play or edit'
                }
              >
                <Library className="w-3.5 h-3.5" />
                <span>{getTranslation(language, 'home.viewInAlbums')}</span>
              </button>
            )}
          </div>
        </div>

        {/* Studio Tracklist Column Header */}
        <div className="px-5 sm:px-7 py-2 border-b border-white/[0.05] flex items-center justify-between text-[10px] font-medium uppercase tracking-wider text-zinc-500 select-none">
          <div className="flex items-center gap-3 min-w-0">
            <span className="w-6 text-center">#</span>
            <span>{language === 'vi' ? 'Tiêu đề' : 'Title'}</span>
          </div>
          <Clock className="w-3.5 h-3.5 mr-1" />
        </div>

        {/* Tracklist Rows */}
        <div className="flex-1 min-h-0 overflow-y-auto px-2 sm:px-3 py-1.5 no-scrollbar">
          {mix.tracks.map((track, idx) => {
            const isThisPlaying =
              currentTrack?.path_or_url === track.url_or_id ||
              currentTrack?.title === track.title;
            const isFav = Boolean(favorites?.has(track.url_or_id));

            return (
              <div
                key={`${track.url_or_id}_${idx}`}
                onClick={() => {
                  if (onPlayArtistMix) {
                    onPlayArtistMix(mix, track);
                  } else if (onPlaySearchResult) {
                    onPlaySearchResult(track, mix.tracks);
                  }
                }}
                className={`px-3 py-2 rounded-lg flex items-center justify-between gap-3 group transition-colors cursor-pointer ${
                  isThisPlaying
                    ? 'bg-white/[0.07]'
                    : 'hover:bg-white/[0.04]'
                }`}
              >
                <div className="flex items-center gap-3 min-w-0 flex-1">
                  {/* Index / Hover Play / Playing Equalizer */}
                  <div className="w-6 flex items-center justify-center flex-shrink-0">
                    {isThisPlaying && isPlaying ? (
                      <div className="flex items-end justify-center gap-0.5 h-3.5">
                        <span
                          className="w-0.5 h-full rounded-full animate-pulse"
                          style={{ backgroundColor: accentColor }}
                        />
                        <span
                          className="w-0.5 h-2/3 rounded-full animate-pulse delay-75"
                          style={{ backgroundColor: accentColor }}
                        />
                        <span
                          className="w-0.5 h-4/5 rounded-full animate-pulse delay-150"
                          style={{ backgroundColor: accentColor }}
                        />
                      </div>
                    ) : (
                      <>
                        <span
                          className={`text-xs font-mono tabular-nums group-hover:hidden ${
                            isThisPlaying ? 'font-semibold' : 'text-zinc-500'
                          }`}
                          style={isThisPlaying ? { color: accentColor } : undefined}
                        >
                          {(idx + 1).toString().padStart(2, '0')}
                        </span>
                        <Play className="w-3.5 h-3.5 hidden group-hover:block fill-white text-white" />
                      </>
                    )}
                  </div>

                  {/* Track Thumbnail */}
                  <div className="w-9 h-9 rounded-md overflow-hidden bg-zinc-900 flex-shrink-0 border border-white/[0.06]">
                    <img
                      src={track.thumbnail || mix.cover_art || DEFAULT_COVER_FALLBACK}
                      alt={track.title}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e, track.url_or_id)}
                      className="w-full h-full object-cover"
                    />
                  </div>

                  {/* Title & Artist */}
                  <div className="min-w-0 flex-1">
                    <p
                      className={`text-[13px] font-medium truncate transition-colors ${
                        isThisPlaying ? '' : 'text-zinc-100 group-hover:text-white'
                      }`}
                      style={isThisPlaying ? { color: accentColor } : undefined}
                    >
                      {track.title}
                    </p>
                    <p className="text-[11px] text-zinc-500 truncate mt-0.5">
                      {track.artist}
                    </p>
                  </div>
                </div>

                {/* Actions & Duration */}
                <div className="flex items-center gap-1 sm:gap-2 flex-shrink-0">
                  {onAddToAlbum && (
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        onAddToAlbum({
                          id: track.url_or_id,
                          title: track.title,
                          artist: track.artist,
                          album: track.album || 'Spytify',
                          duration_secs: track.duration_secs,
                          path_or_url: track.url_or_id,
                          cover_art: track.thumbnail,
                          source: 'youtube',
                        });
                      }}
                      className="p-1.5 rounded-md text-zinc-500 hover:text-white hover:bg-white/[0.07] opacity-0 group-hover:opacity-100 transition-all cursor-pointer"
                      title={language === 'vi' ? 'Thêm bài hát vào Album' : 'Add to Album'}
                    >
                      <FolderPlus className="w-3.5 h-3.5" />
                    </button>
                  )}

                  {onToggleFavorite && (
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        onToggleFavorite(track.url_or_id);
                      }}
                      className={`p-1.5 rounded-md transition-all cursor-pointer hover:bg-white/[0.07] ${
                        isFav
                          ? 'text-rose-500 hover:text-rose-400 opacity-100'
                          : 'text-zinc-500 hover:text-white opacity-0 group-hover:opacity-100'
                      }`}
                    >
                      <Heart className={`w-3.5 h-3.5 ${isFav ? 'fill-current' : ''}`} />
                    </button>
                  )}

                  <span className="text-xs font-mono tabular-nums text-zinc-500 w-11 text-right">
                    {formatTrackDuration(track.duration_secs)}
                  </span>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
};
