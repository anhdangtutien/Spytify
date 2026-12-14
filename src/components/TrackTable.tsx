import React, { useState, useEffect, useRef } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { Play, Pause, Clock3, Heart, Music, HardDrive, FolderPlus, Download, Loader2, Check, ArrowUpDown, ArrowUp, ArrowDown, Search, GripVertical, AudioLines, Pencil } from 'lucide-react';
import { YoutubeIcon, SoundCloudIcon, AudiusIcon, SpyJamIcon } from './Icons';
import { SourceBadge } from './SourceBadge';
import { isTrackLiveBroadcast } from '../utils/liveTrack';
import { Track } from '../types';
import { HoverMarquee } from './HoverMarquee';
import { optimizeThumbnailUrl, handleImageError } from '../utils/trackUtils';
import { getTrackLocalDownloadState } from '../utils/downloadOptions';
import { LanguageCode, getTranslation, pickLang } from '../locales/i18n';

interface TrackTableProps {
  tracks: Track[];
  localTracks?: Track[];
  currentTrack: Track | null;
  isPlaying: boolean;
  favorites: Set<string>;
  onTrackSelect: (track: Track) => void;
  onTogglePlay: () => void;
  onToggleFavorite: (trackId: string) => void;
  onAddToAlbum?: (track: Track) => void;
  onDownloadTrack?: (track: Track) => void;
  onRenameTrack?: (track: Track) => void;
  downloadingTrackIds?: Set<string>;
  accentColor?: string;
  language?: LanguageCode;
  onReorderTracks?: (newTracks: Track[]) => void;
  onOpenMobilePlayer?: () => void;
  onToggleMv?: () => void;
  showMv?: boolean;
  volume?: number;
  onVolumeChange?: (vol: number) => void;
  recommendMode?: 'fresh' | 'mix' | 'off';
  onCycleRecommendMode?: () => void;
  externalFilterQuery?: string;
  hideSearchBar?: boolean;
}

const ROW_HEIGHT = 54;
const OVERSCAN = 6;

export const TrackTable: React.FC<TrackTableProps> = React.memo(({
  tracks,
  localTracks,
  currentTrack,
  isPlaying,
  favorites,
  onTrackSelect,
  onTogglePlay,
  onToggleFavorite,
  onAddToAlbum,
  onDownloadTrack,
  onRenameTrack,
  downloadingTrackIds,
  accentColor = '#ff2a55',
  language = 'vi',
  onReorderTracks,
  onOpenMobilePlayer,
  recommendMode = 'fresh',
  onCycleRecommendMode,
  externalFilterQuery,
  hideSearchBar = false,
}) => {
  const containerRef = useRef<HTMLDivElement>(null);
  const [scrollTop, setScrollTop] = useState(0);
  const [containerHeight, setContainerHeight] = useState(800);
  const [tableTop, setTableTop] = useState(0);
  const [sortBy, setSortBy] = useState<string>('default');
  const [sortAsc, setSortAsc] = useState<boolean>(true);
  const [filterQuery, setFilterQuery] = useState<string>('');
  const effectiveFilterQuery = externalFilterQuery !== undefined ? externalFilterQuery : filterQuery;
  const [displayList, setDisplayList] = useState<Track[]>(tracks);
  const hasTracks = tracks.length > 0;

  // Drag and drop reordering state via Pointer Events (Rock-solid in Tauri / WebView2)
  const [draggedIdx, setDraggedIdx] = useState<number | null>(null);
  const [dragOverIdx, setDragOverIdx] = useState<number | null>(null);
  const [dropPosition, setDropPosition] = useState<'above' | 'below' | 'swap' | null>(null);

  const dragRef = useRef<{
    startIndex: number;
    startX: number;
    startY: number;
    moved: boolean;
    overIndex: number | null;
    position: 'above' | 'below' | 'swap' | null;
  } | null>(null);
  const suppressClickIdxRef = useRef<number | null>(null);

  const canReorder = Boolean(onReorderTracks && !effectiveFilterQuery.trim() && sortBy === 'default');

  useEffect(() => {
    if (!canReorder) return;

    const handlePointerMove = (e: PointerEvent) => {
      const drag = dragRef.current;
      if (!drag) return;

      const dx = Math.abs(e.clientX - drag.startX);
      const dy = Math.abs(e.clientY - drag.startY);
      if (!drag.moved && dx < 5 && dy < 5) return;

      if (!drag.moved) {
        drag.moved = true;
        setDraggedIdx(drag.startIndex);
      }

      const el = document.elementFromPoint(e.clientX, e.clientY) as HTMLElement | null;
      const rowSlot = el?.closest('[data-track-idx]') as HTMLElement | null;
      const targetIdxAttr = rowSlot?.getAttribute('data-track-idx');

      if (rowSlot && targetIdxAttr !== null && targetIdxAttr !== undefined) {
        const targetIdx = parseInt(targetIdxAttr, 10);
        if (!isNaN(targetIdx) && targetIdx !== drag.startIndex) {
          const rect = rowSlot.getBoundingClientRect();
          const ratio = (e.clientY - rect.top) / rect.height;
          let pos: 'above' | 'below' | 'swap';
          if (ratio < 0.28) {
            pos = 'above';
          } else if (ratio > 0.72) {
            pos = 'below';
          } else {
            pos = 'swap';
          }
          drag.overIndex = targetIdx;
          drag.position = pos;
          setDragOverIdx(targetIdx);
          setDropPosition(pos);
          return;
        }
      }

      drag.overIndex = null;
      drag.position = null;
      setDragOverIdx(null);
      setDropPosition(null);
    };

    const handlePointerUp = () => {
      const drag = dragRef.current;
      if (!drag) return;
      dragRef.current = null;

      if (drag.moved) {
        suppressClickIdxRef.current = drag.startIndex;
        setTimeout(() => {
          suppressClickIdxRef.current = null;
        }, 150);

        if (drag.overIndex !== null && drag.overIndex !== drag.startIndex && onReorderTracks) {
          const from = drag.startIndex;
          const to = drag.overIndex;
          const pos = drag.position || 'swap';

          const currentList = displayList.length > 0 ? [...displayList] : [...tracks];
          if (from >= 0 && from < currentList.length && to >= 0 && to < currentList.length) {
            if (pos === 'swap') {
              const temp = currentList[from];
              currentList[from] = currentList[to];
              currentList[to] = temp;
            } else if (pos === 'above') {
              const [movedItem] = currentList.splice(from, 1);
              const insertIdx = from < to ? to - 1 : to;
              currentList.splice(Math.max(0, Math.min(currentList.length, insertIdx)), 0, movedItem);
            } else if (pos === 'below') {
              const [movedItem] = currentList.splice(from, 1);
              const insertIdx = from < to ? to : to + 1;
              currentList.splice(Math.max(0, Math.min(currentList.length, insertIdx)), 0, movedItem);
            }

            setDisplayList(currentList);
            onReorderTracks(currentList);
          }
        }
      }

      setDraggedIdx(null);
      setDragOverIdx(null);
      setDropPosition(null);
    };

    window.addEventListener('pointermove', handlePointerMove);
    window.addEventListener('pointerup', handlePointerUp);
    window.addEventListener('pointercancel', handlePointerUp);

    return () => {
      window.removeEventListener('pointermove', handlePointerMove);
      window.removeEventListener('pointerup', handlePointerUp);
      window.removeEventListener('pointercancel', handlePointerUp);
    };
  }, [canReorder, displayList, tracks, onReorderTracks]);

  // Native Rust-powered fast filtering and sorting
  useEffect(() => {
    if (!effectiveFilterQuery.trim() && sortBy === 'default') {
      setDisplayList(tracks);
      return;
    }

    let isCancelled = false;

    const processTracks = async () => {
      let current = tracks;
      if (effectiveFilterQuery.trim()) {
        try {
          current = await invoke<Track[]>('rust_filter_tracks', { tracks: current, query: effectiveFilterQuery });
        } catch {
          const q = effectiveFilterQuery.trim().toLowerCase();
          current = current.filter(t => t.title.toLowerCase().includes(q) || t.artist.toLowerCase().includes(q));
        }
      }

      if (sortBy !== 'default') {
        try {
          current = await invoke<Track[]>('rust_sort_tracks', { tracks: current, sortBy, ascending: sortAsc });
        } catch {
          current = [...current].sort((a, b) => {
            let res = 0;
            if (sortBy === 'title') res = a.title.localeCompare(b.title);
            else if (sortBy === 'artist') res = a.artist.localeCompare(b.artist);
            else if (sortBy === 'duration') res = a.duration_secs - b.duration_secs;
            else if (sortBy === 'source') res = a.source.localeCompare(b.source);
            return sortAsc ? res : -res;
          });
        }
      }

      if (!isCancelled) {
        setDisplayList(current);
      }
    };

    processTracks();
    return () => { isCancelled = true; };
  }, [tracks, sortBy, sortAsc, effectiveFilterQuery]);

  const handleSort = (field: string) => {
    if (sortBy === field) {
      if (sortAsc) {
        setSortAsc(false);
      } else {
        setSortBy('default');
        setSortAsc(true);
      }
    } else {
      setSortBy(field);
      setSortAsc(true);
    }
  };

  const renderSortIcon = (field: string) => {
    if (sortBy !== field) {
      return <ArrowUpDown className="w-2.5 h-2.5 opacity-0 group-hover/col:opacity-40 transition-opacity ml-1" />;
    }
    return sortAsc ? (
      <ArrowUp className="w-2.5 h-2.5 ml-1 flex-shrink-0" style={{ color: accentColor }} />
    ) : (
      <ArrowDown className="w-2.5 h-2.5 ml-1 flex-shrink-0" style={{ color: accentColor }} />
    );
  };

  // Virtual Scrolling scroll listener on parent container
  useEffect(() => {
    if (!hasTracks) {
      setScrollTop(0);
      setTableTop(0);
      return;
    }

    const scrollParent = containerRef.current?.closest('.overflow-y-auto') as HTMLElement | null;
    if (!scrollParent) return;

    const measureLayout = () => {
      const h = scrollParent.clientHeight;
      if (h > 0) {
        setContainerHeight(prev => (prev === h ? prev : h));
      }
      const nextScrollTop = scrollParent.scrollTop;
      setScrollTop(prev => (prev === nextScrollTop ? prev : nextScrollTop));
      const node = containerRef.current;
      if (node) {
        const nextTableTop = Math.max(
          0,
          nextScrollTop + (node.getBoundingClientRect().top - scrollParent.getBoundingClientRect().top)
        );
        setTableTop(prev => (Math.abs(prev - nextTableTop) < 1 ? prev : nextTableTop));
      }
    };

    let ticking = false;
    const onScroll = () => {
      if (!ticking) {
        window.requestAnimationFrame(() => {
          measureLayout();
          ticking = false;
        });
        ticking = true;
      }
    };

    measureLayout();
    scrollParent.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('resize', measureLayout);

    let resizeObserver: ResizeObserver | null = null;
    if (typeof ResizeObserver !== 'undefined') {
      resizeObserver = new ResizeObserver(() => {
        measureLayout();
      });
      resizeObserver.observe(scrollParent);
    }

    return () => {
      scrollParent.removeEventListener('scroll', onScroll);
      window.removeEventListener('resize', measureLayout);
      if (resizeObserver) {
        resizeObserver.disconnect();
      }
    };
  }, [hasTracks]);

  const totalCount = displayList.length;
  const isVirtual = totalCount > 25;

  let startIndex = 0;
  let endIndex = totalCount;

  if (isVirtual) {
    const relativeScroll = Math.max(0, scrollTop - tableTop);
    startIndex = Math.max(0, Math.min(totalCount, Math.floor(relativeScroll / ROW_HEIGHT) - OVERSCAN));
    endIndex = Math.min(
      totalCount,
      Math.max(startIndex, Math.ceil((relativeScroll + containerHeight) / ROW_HEIGHT) + OVERSCAN)
    );
  }

  const visibleTracks = isVirtual ? displayList.slice(startIndex, endIndex) : displayList;
  const topPadding = isVirtual ? startIndex * ROW_HEIGHT : 0;
  const bottomPadding = isVirtual ? (totalCount - endIndex) * ROW_HEIGHT : 0;
  const formatTime = (secs: number) => {
    if (isNaN(secs) || secs <= 0 || secs > 86400) return '--:--';
    const mins = Math.floor(secs / 60);
    const remainingSecs = Math.floor(secs % 60);
    return `${mins}:${remainingSecs < 10 ? '0' : ''}${remainingSecs}`;
  };

  const getSortFieldLabel = (field: typeof sortBy): string => {
    switch (field) {
      case 'title':
        return getTranslation(language, 'table.title');
      case 'artist':
        return getTranslation(language, 'table.artistAlbum');
      case 'source':
        return getTranslation(language, 'table.source');
      case 'duration':
        return pickLang(language, {
          vi: 'Thời lượng',
          en: 'Duration',
          ja: '再生時間',
          zh: '时长',
          ko: '재생 시간',
        });
      default:
        return '';
    }
  };

  const getSourceBadge = (source: string) => {
    switch (source) {
      case 'youtube':
        return <SourceBadge kind="youtube" label="YT" icon={<YoutubeIcon className="w-3 h-3" />} />;
      case 'soundcloud':
        return <SourceBadge kind="soundcloud" label="SC" icon={<SoundCloudIcon className="w-3 h-3" />} />;
      case 'audius':
        return <SourceBadge kind="audius" label="AUDIUS" icon={<AudiusIcon className="w-3 h-3" />} />;
      case 'catalog':
        return (
          <SourceBadge
            kind="spytify"
            label="SPYTIFY"
            icon={<SpyJamIcon className="w-3.5 h-3.5 shrink-0" />}
          />
        );
      default:
        return <SourceBadge kind="lossless" label="LOSSLESS" icon={<HardDrive className="w-3 h-3" />} />;
    }
  };

  if (tracks.length === 0) {
    return (
      <div data-tour="tracktable" className="flex flex-col items-center justify-center h-64 text-center p-8">
        <div className="w-14 h-14 rounded-full bg-[#0d0d10] border border-[#1a1a24] flex items-center justify-center text-[#555] mb-3">
          <Music className="w-6 h-6" />
        </div>
        <h3 className="text-sm font-bold text-white mb-1">
          {getTranslation(language, 'table.emptyTitle')}
        </h3>
        <p className="text-xs text-[#777] max-w-sm">
          {getTranslation(language, 'table.emptyDesc')}
        </p>
      </div>
    );
  }

  return (
    <div ref={containerRef} data-tour="tracktable" className="w-full text-xs select-none pb-0">
      {/* Top Fast Filter & Status Bar */}
      {tracks.length > 0 && !hideSearchBar && (
        <div data-tour="tracktable-toolbar" className="flex flex-wrap items-center justify-between gap-2.5 px-3 py-2 mb-2 bg-zinc-900/40 rounded-xl border border-white/5">
          <div className="relative flex-1 min-w-[160px] max-w-xs">
            <Search className="w-3.5 h-3.5 absolute left-2.5 top-1/2 -translate-y-1/2 text-[#555]" />
            <input
              type="text"
              data-tour="tracktable-search-input"
              value={filterQuery}
              onChange={(e) => setFilterQuery(e.target.value)}
              placeholder={pickLang(language, {
                vi: 'Tìm kiếm bài hát...',
                en: 'Search tracks...',
                ja: '曲を検索...',
                zh: '搜索歌曲...',
                ko: '곡 검색...',
              })}
              className="w-full bg-[#101016] text-xs text-white placeholder-[#555] pl-8 pr-6 py-1.5 rounded-lg border border-[#1c1c28] focus:border-white/30 focus:outline-none font-mono"
            />
            {filterQuery && (
              <button
                onClick={() => setFilterQuery('')}
                className="absolute right-2 top-1/2 -translate-y-1/2 text-[#666] hover:text-white text-xs cursor-pointer"
              >
                ✕
              </button>
            )}
          </div>

          <div className="flex items-center gap-2.5 text-[10px] font-mono">
            {sortBy !== 'default' && (
              <button
                type="button"
                onClick={() => { setSortBy('default'); setSortAsc(true); }}
                className="flex items-center gap-1.5 px-2.5 py-1 rounded-lg bg-[#101016] text-zinc-200 border border-white/10 hover:bg-[#1a1a24] cursor-pointer transition-colors"
                title={pickLang(language, {
                  vi: 'Đặt lại thứ tự ban đầu',
                  en: 'Reset default sort',
                  ja: '並び順をリセット',
                  zh: '重置默认排序',
                  ko: '기본 정렬로 재설정',
                })}
              >
                {sortAsc ? (
                  <ArrowUp className="w-3 h-3 shrink-0 opacity-80" />
                ) : (
                  <ArrowDown className="w-3 h-3 shrink-0 opacity-80" />
                )}
                <span>
                  {pickLang(language, {
                    vi: 'Sắp xếp',
                    en: 'Sort',
                    ja: '並び替え',
                    zh: '排序',
                    ko: '정렬',
                  })}
                  : {getSortFieldLabel(sortBy)}
                </span>
                <span className="ml-0.5 text-xs leading-none opacity-70">✕</span>
              </button>
            )}
            <span className="text-[#666]">
              {displayList.length} / {tracks.length}{' '}
              {pickLang(language, {
                vi: 'bài hát',
                en: 'tracks',
                ja: '曲',
                zh: '首歌曲',
                ko: '곡',
              })}
            </span>
          </div>
        </div>
      )}

      {/* Header — Spy Minimalist with native sorting */}
      <div className="grid grid-cols-[36px_minmax(0,1fr)_auto] sm:grid-cols-[36px_minmax(0,1fr)_76px_126px] md:grid-cols-[40px_minmax(0,1fr)_minmax(0,1fr)_90px_156px] px-2 sm:px-3 py-2 border-b border-[#141418] text-[10px] font-bold text-[#666677] uppercase tracking-wider font-mono">
        <span 
          onClick={() => { setSortBy('default'); setSortAsc(true); }}
          className="text-center cursor-pointer hover:text-white transition-colors"
          title={pickLang(language, {
            vi: 'Thứ tự ban đầu',
            en: 'Default index',
            ja: '初期順',
            zh: '默认顺序',
            ko: '기본 순서',
          })}
        >
          #
        </span>
        <span 
          onClick={() => handleSort('title')}
          className="group/col flex items-center cursor-pointer hover:text-white transition-colors"
        >
          <span>{getTranslation(language, 'table.title')}</span>
          {renderSortIcon('title')}
        </span>
        <span 
          onClick={() => handleSort('artist')}
          className="hidden md:flex group/col items-center cursor-pointer hover:text-white transition-colors"
        >
          <span>{getTranslation(language, 'table.artistAlbum')}</span>
          {renderSortIcon('artist')}
        </span>
        <span 
          onClick={() => handleSort('source')}
          className="hidden sm:flex group/col items-center justify-center cursor-pointer hover:text-white transition-colors text-center"
        >
          <span>{getTranslation(language, 'table.source')}</span>
          {renderSortIcon('source')}
        </span>
        <span 
          onClick={() => handleSort('duration')}
          className="group/col flex items-center justify-end pr-2 cursor-pointer hover:text-white transition-colors"
        >
          <Clock3 className="w-3.5 h-3.5" />
          {renderSortIcon('duration')}
        </span>
      </div>

      {/* Rows with Top & Bottom Virtual Padding */}
      <div data-tour="tracktable-list" className="divide-y divide-white/5">
        {topPadding > 0 && <div style={{ height: `${topPadding}px` }} aria-hidden="true" />}
        {visibleTracks.map((track, i) => {
          const idx = isVirtual ? startIndex + i : i;
          const isSelected = Boolean(
            currentTrack && (
              currentTrack.id === track.id ||
              (currentTrack.path_or_url && currentTrack.path_or_url === track.path_or_url) ||
              (currentTrack.title.trim().toLowerCase() === track.title.trim().toLowerCase() &&
               currentTrack.artist.trim().toLowerCase() === track.artist.trim().toLowerCase())
            )
          );
          const isFav = favorites.has(track.id);
          const downloadState = getTrackLocalDownloadState(
            track,
            localTracks || tracks.filter((t) => t.source === 'local')
          );
          const isDownloaded =
            track.source === 'local' ||
            (track.source === 'youtube'
              ? downloadState.hasLocalVideo
              : downloadState.hasLocalAudio);
          const hasAudioOnlyYoutube =
            track.source === 'youtube' && downloadState.hasLocalAudio && !downloadState.hasLocalVideo;

          return (
            <div
              key={track.id}
              data-track-idx={idx}
              onPointerDown={(e) => {
                if (!canReorder) return;
                const target = e.target as HTMLElement;
                if (target.closest('button, a, input')) return;
                dragRef.current = {
                  startIndex: idx,
                  startX: e.clientX,
                  startY: e.clientY,
                  moved: false,
                  overIndex: null,
                  position: null,
                };
              }}
              onClick={() => {
                if (suppressClickIdxRef.current === idx) return;
                if (isSelected) {
                  onTogglePlay();
                } else {
                  onTrackSelect(track);
                }
              }}
              onDoubleClick={() => onTrackSelect(track)}
              style={{
                height: `${ROW_HEIGHT}px`,
                borderLeftColor: isSelected ? accentColor : 'transparent',
                backgroundColor: isSelected ? `${accentColor}18` : undefined,
              }}
              className={`grid grid-cols-[36px_minmax(0,1fr)_auto] sm:grid-cols-[36px_minmax(0,1fr)_76px_126px] md:grid-cols-[40px_minmax(0,1fr)_minmax(0,1fr)_90px_156px] items-center px-2 sm:px-3 rounded-md transition-all group select-none relative ${
                canReorder ? 'cursor-grab active:cursor-grabbing' : 'cursor-pointer'
              } ${
                draggedIdx === idx ? 'opacity-30 scale-[0.99] bg-white/5 pointer-events-none' : ''
              } ${
                dragOverIdx === idx && dropPosition === 'above'
                  ? '!border-t-2 !border-t-white/70 bg-white/[0.06]'
                  : ''
              } ${
                dragOverIdx === idx && dropPosition === 'below'
                  ? '!border-b-2 !border-b-white/70 bg-white/[0.06]'
                  : ''
              } ${
                dragOverIdx === idx && dropPosition === 'swap'
                  ? '!border !border-white/30 bg-white/[0.08] scale-[1.005]'
                  : ''
              } ${
                isSelected
                  ? 'text-white border-l-2'
                  : 'hover:bg-white/[0.03] text-zinc-400 hover:text-white border-l-2 border-transparent'
              }`}
            >
              {/* Liền trước indicator */}
              {dragOverIdx === idx && dropPosition === 'above' && (
                <div className="absolute top-0 left-0 right-0 h-[2px] bg-white/80 z-20 pointer-events-none" />
              )}
              {/* Liền sau indicator */}
              {dragOverIdx === idx && dropPosition === 'below' && (
                <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-white/80 z-20 pointer-events-none" />
              )}
              {/* Swap vị trí indicator */}
              {dragOverIdx === idx && dropPosition === 'swap' && (
                <div className="absolute top-1.5 right-2 px-2 py-0.5 rounded-md bg-white/[0.12] border border-white/20 text-zinc-100 text-[10px] font-medium flex items-center gap-1 z-20 pointer-events-none">
                  <span>⇄ {language === 'vi' ? 'Đổi vị trí' : 'Swap'}</span>
                </div>
              )}
              {/* Col 1: Play button / Number / Equalizer / Drag handle */}
              <div className="flex items-center justify-center relative">
                {canReorder && (
                  <div 
                    onPointerDown={(e) => {
                      e.stopPropagation();
                      dragRef.current = {
                        startIndex: idx,
                        startX: e.clientX,
                        startY: e.clientY,
                        moved: false,
                        overIndex: null,
                        position: null,
                      };
                    }}
                    className="hidden group-hover:flex items-center justify-center text-slate-400 hover:text-white p-1 rounded hover:bg-white/10 absolute -left-1 z-20 cursor-grab active:cursor-grabbing touch-none"
                    title={language === 'vi' ? 'Kéo thả để đổi thứ tự bài hát' : 'Drag to reorder'}
                  >
                    <GripVertical className="w-3.5 h-3.5 pointer-events-none" />
                  </div>
                )}
                {isSelected && isPlaying ? (
                  <div className="flex items-center justify-center h-3.5 group-hover:hidden">
                    <AudioLines className="w-3.5 h-3.5 animate-pulse" style={{ color: accentColor }} />
                  </div>
                ) : (
                  <span 
                    className={`text-[11px] font-mono ${isSelected ? 'font-bold' : 'group-hover:hidden text-[#444]'}`}
                    style={{ color: isSelected ? accentColor : undefined }}
                  >
                    {idx + 1}
                  </span>
                )}
                <button
                  onClick={(e) => {
                    e.stopPropagation();
                    if (isSelected) {
                      onTogglePlay();
                    } else {
                      onTrackSelect(track);
                    }
                  }}
                  className={`hidden group-hover:flex items-center justify-center p-1 rounded-full text-white hover:scale-110 transition-transform ${
                    isSelected ? 'flex' : ''
                  }`}
                >
                  {isSelected && isPlaying ? (
                    <Pause className="w-3.5 h-3.5 fill-current" style={{ color: accentColor }} />
                  ) : (
                    <Play className="w-3.5 h-3.5 fill-current text-white hover:opacity-80" />
                  )}
                </button>
              </div>

              {/* Col 2: Title & Artist & Cover */}
              <div className="flex items-center gap-2 sm:gap-3 overflow-hidden min-w-0 pr-1 sm:pr-3">
                <div 
                  onClick={(e) => {
                    if (typeof window !== 'undefined' && window.innerWidth < 640 && onOpenMobilePlayer) {
                      e.stopPropagation();
                      onOpenMobilePlayer();
                    }
                  }}
                  className="w-8 h-8 sm:w-9 sm:h-9 rounded bg-[#111] border border-[#1e1e24] flex-shrink-0 overflow-hidden relative cursor-pointer"
                  title={language === 'vi' ? 'Xem trình phát toàn màn hình' : 'Expand player'}
                >
                  {track.cover_art ? (
                    <img
                      src={optimizeThumbnailUrl(track.cover_art, track.path_or_url || track.id, 'thumb')}
                      alt={track.title}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e, track.path_or_url || track.id)}
                      loading="lazy"
                      decoding="async"
                      className="w-full h-full object-cover"
                    />
                  ) : (
                    <div className="w-full h-full flex items-center justify-center text-[#555]">
                      <Music className="w-4 h-4" />
                    </div>
                  )}
                </div>

                <div className="flex flex-col overflow-hidden min-w-0">
                  <HoverMarquee
                    text={track.title}
                    className={`font-semibold text-xs ${
                      isSelected ? 'font-bold' : 'text-white'
                    }`}
                    style={{ color: isSelected ? accentColor : undefined }}
                  />
                  <HoverMarquee
                    text={track.artist}
                    className="text-[11px] text-[#8e8e9f] group-hover:text-white"
                  />
                </div>
              </div>

              {/* Col 3: Album */}
              <div className="hidden md:block truncate text-[11px] text-[#666677] pr-3 font-mono">
                {(() => {
                  const alb = track.album?.trim() || '';
                  if (!alb || alb === 'Unknown Album' || alb.startsWith('và •') || alb.startsWith('& •') || alb.startsWith('and •')) {
                    return 'Single • YT Music';
                  }
                  return alb;
                })()}
              </div>

              {/* Col 4: Source Badge */}
              <div className="hidden sm:flex items-center justify-center">
                {getSourceBadge(track.source)}
              </div>

              {/* Col 5: Duration & Like & Add to Album */}
              <div className="flex items-center justify-end gap-0.5 sm:gap-2 text-[10px] sm:text-[11px] pr-0.5 sm:pr-1 font-mono text-[#666] flex-shrink-0">
                {track.source !== 'local' && track.source !== 'catalog' && !isDownloaded && onDownloadTrack ? (
                  <button
                    onClick={(e) => {
                      e.stopPropagation();
                      onDownloadTrack(track);
                    }}
                    disabled={downloadingTrackIds?.has(track.id)}
                    title={
                      downloadingTrackIds?.has(track.id)
                        ? getTranslation(language, 'download.downloading')
                        : hasAudioOnlyYoutube
                        ? pickLang(language, {
                            vi: 'Đã có MP3 — tải thêm Video MP4',
                            en: 'MP3 saved — download MP4 video',
                            ja: 'MP3保存済み — MP4動画を追加',
                            zh: '已保存 MP3 — 下载 MP4 视频',
                            ko: 'MP3 저장됨 — MP4 비디오 추가',
                          })
                        : getTranslation(language, 'download.downloadBtn')
                    }
                    className={`p-1 transition-colors cursor-pointer ${
                      downloadingTrackIds?.has(track.id)
                        ? 'text-[var(--accent-color, #ff2a55)] animate-pulse'
                        : hasAudioOnlyYoutube
                        ? 'text-cyan-400'
                        : 'opacity-80 sm:opacity-0 sm:group-hover:opacity-100 text-[#777] hover:text-white'
                    }`}
                  >
                    {downloadingTrackIds?.has(track.id) ? (
                      <Loader2 className="w-3.5 h-3.5 animate-spin" />
                    ) : (
                      <Download className="w-3.5 h-3.5" />
                    )}
                  </button>
                ) : isDownloaded ? (
                  (track.source === 'youtube' || track.source === 'local') && onDownloadTrack ? (
                    // The green tick doubles as the re-download action: click it
                    // to pick a resolution and fetch the MP4 again (local tracks
                    // are matched back to their YouTube source).
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        onDownloadTrack(track);
                      }}
                      disabled={downloadingTrackIds?.has(track.id)}
                      title={
                        downloadingTrackIds?.has(track.id)
                          ? getTranslation(language, 'download.downloading')
                          : track.source === 'local'
                            ? pickLang(language, {
                                vi: downloadState.hasLocalVideo
                                  ? 'Đã tải — nhấn để tải lại file MP4 (chọn độ phân giải khác)'
                                  : 'Đã tải — nhấn để tải video MP4 từ YouTube về máy',
                                en: downloadState.hasLocalVideo
                                  ? 'Downloaded — click to re-download the MP4 file (pick another resolution)'
                                  : 'Downloaded — click to download the MP4 video from YouTube',
                                ja: downloadState.hasLocalVideo
                                  ? 'ダウンロード済み — クリックでMP4を再ダウンロード（別の解像度）'
                                  : 'ダウンロード済み — クリックでYouTubeからMP4動画をダウンロード',
                                zh: downloadState.hasLocalVideo
                                  ? '已下载 — 点击重新下载 MP4 文件（选择其他分辨率）'
                                  : '已下载 — 点击从 YouTube 下载 MP4 视频',
                                ko: downloadState.hasLocalVideo
                                  ? '다운로드됨 — 클릭하여 MP4 파일 다시 다운로드 (다른 해상도 선택)'
                                  : '다운로드됨 — 클릭하여 YouTube에서 MP4 동영상 다운로드',
                              })
                            : pickLang(language, {
                                vi: 'Đã tải — nhấn để tải lại video (chọn độ phân giải khác)',
                                en: 'Downloaded — click to re-download video (pick another resolution)',
                                ja: 'ダウンロード済み — クリックで動画を再ダウンロード（別の解像度）',
                                zh: '已下载 — 点击重新下载视频（选择其他分辨率）',
                                ko: '다운로드됨 — 클릭하여 동영상 다시 다운로드 (다른 해상도 선택)',
                              })
                      }
                      className={`p-1 rounded-full transition-colors cursor-pointer ${
                        downloadingTrackIds?.has(track.id)
                          ? 'text-[var(--accent-color, #ff2a55)] animate-pulse'
                          : 'text-emerald-400 hover:text-emerald-300 hover:bg-emerald-500/15'
                      }`}
                    >
                      {downloadingTrackIds?.has(track.id) ? (
                        <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      ) : (
                        <Check className="w-3.5 h-3.5" />
                      )}
                    </button>
                  ) : (
                    <span
                      title={getTranslation(language, 'download.downloaded')}
                      className="p-1 text-emerald-400 flex items-center justify-center"
                    >
                      <Check className="w-3.5 h-3.5" />
                    </span>
                  )
                ) : null}

                {track.source === 'local' && onRenameTrack && (
                  <button
                    onClick={(e) => {
                      e.stopPropagation();
                      onRenameTrack(track);
                    }}
                    title={language === 'vi' ? 'Chỉnh sửa tên và tác giả' : 'Edit title and artist'}
                    className="p-1 transition-colors cursor-pointer opacity-70 group-hover:opacity-100 text-[#888] hover:text-white"
                  >
                    <Pencil className="w-3.5 h-3.5" />
                  </button>
                )}

                {onAddToAlbum && (
                  <button
                    onClick={(e) => {
                      e.stopPropagation();
                      onAddToAlbum(track);
                    }}
                    title={language === 'vi' ? `Thêm "${track.title}" vào Album riêng` : getTranslation(language, 'player.addToAlbum')}
                    className="p-1 transition-all cursor-pointer opacity-70 group-hover:opacity-100 text-[#888] hover:text-white hover:scale-110 active:scale-95"
                  >
                    <FolderPlus className="w-3.5 h-3.5" />
                  </button>
                )}

                <button
                  onClick={(e) => {
                    e.stopPropagation();
                    onToggleFavorite(track.id);
                  }}
                  className={`p-1 transition-colors cursor-pointer ${
                    isFav
                      ? 'drop-shadow-sm'
                      : 'opacity-75 sm:opacity-0 sm:group-hover:opacity-100 text-[#666] hover:text-white'
                  }`}
                  style={isFav ? { color: accentColor } : undefined}
                >
                  <Heart 
                    className="w-3.5 h-3.5" 
                    style={isFav ? { fill: accentColor, color: accentColor } : undefined} 
                  />
                </button>
                {isTrackLiveBroadcast(track) ? (
                  <SourceBadge kind="live" label="LIVE" size="sm" />
                ) : (
                  <span>{formatTime(track.duration_secs)}</span>
                )}
              </div>
            </div>
          );
        })}
        {bottomPadding > 0 && <div style={{ height: `${bottomPadding}px` }} aria-hidden="true" />}
      </div>
    </div>
  );
});
