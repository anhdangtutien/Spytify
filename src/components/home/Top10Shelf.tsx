import React from 'react';
import { TrendingUp, Music, ChevronDown, Crown, Play, Loader2, RefreshCw, Check, FolderPlus } from 'lucide-react';
import { SpyJamIcon } from '../Icons';
import { LanguageCode, getTranslation, pickLang } from '../../locales/i18n';
import { applyCoverAutoZoom, getContrastTextColor, handleImageError, optimizeThumbnailUrl, sanitizeTrackTitle } from '../../utils/trackUtils';
import type { SearchResult, Track } from '../../types';
import type { CategoryFilter } from './homeData';

interface Top10ShelfProps {
  accentColor: string;
  language: LanguageCode;
  loading: boolean;
  top10: SearchResult[];
  categories: CategoryFilter[];
  activeCategory: string;
  setActiveCategory: (id: string) => void;
  currentCategoryLabel: string;
  isCategoryMenuOpen: boolean;
  setIsCategoryMenuOpen: (v: boolean) => void;
  dropdownRef: React.RefObject<HTMLDivElement | null>;
  scrollRef: React.RefObject<HTMLDivElement | null>;
  renderHoverArrows: () => React.ReactNode;
  fetchTrending: (...args: any[]) => void;
  formatTime: (secs: number) => string;
  currentTrack: Track | null;
  isPlaying: boolean;
  favorites: Set<string>;
  onToggleFavorite: (id: string) => void;
  onPlaySearchResult: (r: SearchResult, all?: SearchResult[]) => void;
  onAddToAlbum?: (track: Track) => void;
}

const Top10ShelfInner: React.FC<Top10ShelfProps> = ({
  accentColor,
  language,
  loading,
  top10,
  categories,
  activeCategory,
  setActiveCategory,
  currentCategoryLabel,
  isCategoryMenuOpen,
  setIsCategoryMenuOpen,
  dropdownRef,
  scrollRef,
  renderHoverArrows,
  fetchTrending,
  formatTime,
  currentTrack,
  isPlaying,
  favorites,
  onToggleFavorite,
  onPlaySearchResult,
  onAddToAlbum,
}) => {
  return (
    <>
      <div className="space-y-4 pt-1">
        {/* Section Header */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-1 gap-2.5">
          <div className="flex items-center gap-2.5 flex-wrap">
            <div 
              className="w-7 h-7 rounded-lg flex items-center justify-center shadow-md shrink-0"
              style={{
                backgroundColor: `${accentColor}20`,
                color: accentColor,
              }}
            >
              <TrendingUp className="w-4 h-4" />
            </div>
            <div className="flex items-center gap-2">
              <h2 className="text-sm font-bold text-white tracking-wide">
                {getTranslation(language, 'trending.title')}
              </h2>
            </div>

            {/* ─── GENRE / CATEGORY SELECTOR DROPDOWN ─── */}
            <div className="relative" ref={dropdownRef}>
              <button
                type="button"
                onClick={() => setIsCategoryMenuOpen(!isCategoryMenuOpen)}
                className="flex items-center gap-2 px-3 py-1.5 rounded-xl bg-zinc-900/90 hover:bg-zinc-800 text-white border border-white/10 text-xs font-semibold cursor-pointer transition-all shadow-sm hover:border-white/25 active:scale-95"
                title={pickLang(language, {
                  vi: 'Bấm để đổi thể loại',
                  en: 'Click to select genre',
                  ja: 'クリックしてジャンルを選択',
                  zh: '点击切换分类风格',
                  ko: '클릭하여 장르 선택',
                })}
              >
                <Music className="w-3.5 h-3.5 text-zinc-400" />
                <span className="max-w-[140px] sm:max-w-[180px] truncate">
                  {currentCategoryLabel}
                </span>
                <ChevronDown className={`w-3.5 h-3.5 text-zinc-400 transition-transform duration-200 ${isCategoryMenuOpen ? 'rotate-180' : ''}`} />
              </button>

              {/* DROPDOWN MENU */}
              {isCategoryMenuOpen && (
                <div className="absolute left-0 mt-2 w-72 max-h-96 overflow-y-auto py-1.5 rounded-2xl bg-[#0c0c12]/95 backdrop-blur-xl border border-white/15 shadow-2xl z-50 hover-scrollbar animate-in fade-in zoom-in-95 duration-150">
                  <div className="px-3 py-1.5 text-[10px] font-mono font-bold uppercase tracking-wider text-zinc-400 border-b border-white/5 flex items-center justify-between">
                    <span>{pickLang(language, {
                      vi: 'Chọn thể loại Top 10',
                      en: 'Select Top 10 Genre',
                      ja: 'Top 10 ジャンルを選択',
                      zh: '选择 Top 10 分类',
                      ko: 'Top 10 장르 선택',
                    })}</span>
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        fetchTrending(activeCategory, true);
                      }}
                      disabled={loading}
                      title={pickLang(language, {
                        vi: 'Làm mới danh sách',
                        en: 'Refresh',
                        ja: '更新',
                        zh: '刷新列表',
                        ko: '새로고침',
                      })}
                      className="p-1 text-zinc-400 hover:text-white transition-colors cursor-pointer"
                    >
                      <RefreshCw className={`w-3 h-3 ${loading ? 'animate-spin' : ''}`} />
                    </button>
                  </div>

                  <div className="p-1 space-y-0.5">
                    {categories.map((cat, idx) => {
                      const isSel = activeCategory === cat.id;
                      const prevCat = categories[idx - 1];
                      const showGroupHeader = !prevCat || prevCat.group !== cat.group;

                      return (
                        <React.Fragment key={cat.id}>
                          {showGroupHeader && cat.group && (
                            <div className="pt-2 pb-1 px-3 text-[10px] font-mono font-bold uppercase tracking-wider text-zinc-500 border-t border-white/5 first:border-t-0 first:pt-1">
                              {cat.group}
                            </div>
                          )}
                          <button
                            type="button"
                            onClick={() => {
                              setActiveCategory(cat.id);
                              setIsCategoryMenuOpen(false);
                            }}
                            className={`w-full text-left px-3 py-2 rounded-xl text-xs flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                              isSel
                                ? 'bg-white text-zinc-950 font-bold shadow-sm'
                                : 'text-zinc-300 hover:text-white hover:bg-white/10'
                            }`}
                          >
                            <div className="flex items-center gap-2.5 truncate">
                              {cat.icon && <span className="text-sm shrink-0">{cat.icon}</span>}
                              <span className="truncate">{cat.label}</span>
                            </div>
                            {isSel && <Check className="w-3.5 h-3.5 shrink-0 stroke-[2.5]" />}
                          </button>
                        </React.Fragment>
                      );
                    })}
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>

        {/* Horizontal Top 10 Shelf */}
        {loading ? (
          <div className="flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1">
            {Array.from({ length: 6 }).map((_, i) => (
              <div key={i} className="w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-[#09090d] border border-white/[0.06] animate-pulse">
                <div className="aspect-square w-full rounded-xl bg-white/10 mb-2.5" />
                <div className="w-3/4 h-3.5 bg-white/10 rounded mb-1.5" />
                <div className="w-1/2 h-3 bg-white/5 rounded" />
              </div>
            ))}
          </div>
        ) : top10.length === 0 ? null : (
          <div className="relative group/shelf">
            {renderHoverArrows()}
            <div
              ref={scrollRef}
              className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1"
            >
            {top10.map((item, idx) => {
              const rank = idx + 1;
              const isCurrent = currentTrack && (
                item.url_or_id === currentTrack.id ||
                item.url_or_id === currentTrack.path_or_url ||
                item.title.trim().toLowerCase() === currentTrack.title.trim().toLowerCase()
              );

              return (
                <div
                  key={item.url_or_id + idx}
                  onClick={() => onPlaySearchResult(item, top10)}
                  className={`group w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-transparent hover:bg-white/[0.06] border transition-all flex flex-col cursor-pointer relative ${
                    isCurrent ? 'bg-white/[0.05]' : 'border-transparent'
                  }`}
                  style={isCurrent ? { borderColor: `${accentColor}70` } : undefined}
                >
                  {/* Square Track Artwork */}
                  <div
                    data-keep-dark="true"
                    className="relative aspect-square w-full rounded-xl overflow-hidden bg-zinc-900 shadow-md"
                  >
                    {item.thumbnail ? (
                      <img
                        src={optimizeThumbnailUrl(item.thumbnail || undefined, item.url_or_id)}
                        alt={item.title}
                        referrerPolicy="no-referrer"
                        onError={(e) => handleImageError(e, item.url_or_id)}
                        loading="lazy"
                        decoding="async"
                        className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-300"
                      />
                    ) : (
                      <div className="w-full h-full bg-[#141414] flex items-center justify-center text-zinc-500">
                        <Music className="w-8 h-8" />
                      </div>
                    )}

                    <div className="absolute inset-0 bg-gradient-to-t from-black/85 via-black/25 to-black/20" />

                    {/* Top-Left Spytify Logo Badge */}
                    <span className="absolute top-2.5 left-2.5 z-10 w-6 h-6 rounded-full bg-black/70 backdrop-blur-md border border-white/15 flex items-center justify-center shadow-md">
                      <SpyJamIcon className="w-3.5 h-3.5" style={{ backgroundColor: '#ffffff' }} />
                    </span>

                    {/* Top-Right Add to Album Button */}
                    {onAddToAlbum && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onAddToAlbum({
                            id: item.url_or_id,
                            title: item.title,
                            artist: item.artist,
                            album: item.album || 'Spytify Top 10',
                            duration_secs: item.duration_secs || 210,
                            path_or_url: item.url_or_id,
                            cover_art: item.thumbnail,
                            source: item.source || 'youtube',
                          });
                        }}
                        className="absolute top-2 right-2 z-20 p-1.5 rounded-full bg-black/75 backdrop-blur-sm text-zinc-200 hover:text-white border border-white/15 opacity-0 group-hover:opacity-100 transition-opacity cursor-pointer"
                        title={pickLang(language, {
                          vi: 'Thêm vào Album',
                          en: 'Add to Album',
                          ja: 'アルバムに追加',
                          zh: '添加到专辑',
                          ko: '앨범에 추가',
                        })}
                      >
                        <FolderPlus className="w-3.5 h-3.5" />
                      </button>
                    )}

                    {/* Bottom-Left Floating Play Button */}
                    <div
                      className="absolute left-2.5 bottom-11 z-20 w-10 h-10 rounded-full flex items-center justify-center shadow-xl opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 transition-all"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                    >
                      <Play className="w-4 h-4 fill-current ml-0.5" />
                    </div>

                    {/* Bottom Track Title Banner */}
                    <div
                      className="absolute left-2.5 right-[62px] bottom-2.5 z-10 px-2 py-1 rounded-lg bg-black/70 backdrop-blur-md border border-white/15 border-l-[3px] shadow-md"
                      style={{ borderLeftColor: rank === 1 ? '#fbbf24' : accentColor }}
                      title={sanitizeTrackTitle(item.title)}
                    >
                      <p
                        className={`text-[11px] sm:text-xs font-extrabold leading-tight truncate ${
                          isCurrent ? '' : 'text-white'
                        }`}
                        style={isCurrent ? { color: accentColor } : undefined}
                      >
                        {sanitizeTrackTitle(item.title)}
                      </p>
                    </div>

                    {/* Bottom-Right Rank Pill */}
                    <span
                      className={`absolute bottom-2.5 right-2.5 z-10 inline-flex items-center gap-1 backdrop-blur-md text-[11px] font-mono font-black px-2 py-1 rounded-full border shadow-lg ${
                        rank === 1
                          ? 'bg-amber-400/95 text-[#0d0d12] border-amber-200/80'
                          : 'bg-black/75 text-white border-white/15'
                      }`}
                    >
                      {rank === 1 && <Crown className="w-3 h-3 text-[#0d0d12]" />}
                      <span>#{rank}</span>
                    </span>
                  </div>

                  {/* Metadata Below Card */}
                  <p className="mt-2 px-0.5 text-xs font-medium text-zinc-300 truncate">
                    {item.artist}
                  </p>
                  <p className="px-0.5 text-[11px] text-zinc-500 font-mono tabular-nums mt-0.5">
                    {item.duration_secs && item.duration_secs > 0 ? formatTime(item.duration_secs) : 'LIVE'}
                  </p>
                </div>
              );
            })}
            </div>
          </div>
        )}
      </div>
    </>
  );
};

export const Top10Shelf = React.memo(Top10ShelfInner);
Top10Shelf.displayName = 'Top10Shelf';
