import React, { useState, useMemo, useRef, useEffect } from 'react';
import {
  X,
  ListMusic,
  Trash2,
  GripVertical,
  Play,
  ChevronUp,
  ChevronDown,
  Music,
  Disc,
  Radio,
  Plus,
  Check,
  RotateCw,
  Sparkles,
  AudioLines,
  FolderPlus,
} from 'lucide-react';
import { Track } from '../types';
import { LanguageCode, pickLang } from '../locales/i18n';
import { YoutubeIcon, SoundCloudIcon, AudiusIcon } from './Icons';
import { SourceBadge } from './SourceBadge';
import { isTrackLiveBroadcast } from '../utils/liveTrack';

type QueueOnlineSource = 'youtube' | 'soundcloud' | 'audius';
const ALL_QUEUE_ONLINE_SOURCES: QueueOnlineSource[] = ['youtube', 'soundcloud', 'audius'];

function formatTime(secs: number): string {
  if (isNaN(secs) || secs < 0) return '0:00';
  const mins = Math.floor(secs / 60);
  const remainingSecs = Math.floor(secs % 60);
  return `${mins}:${remainingSecs.toString().padStart(2, '0')}`;
}

interface QueueModalProps {
  isOpen: boolean;
  onClose: () => void;
  currentTrack: Track | null;
  isPlaying: boolean;
  queue: Track[];
  onPlayTrack: (track: Track) => void;
  onReorder: (fromIndex: number, toIndex: number) => void;
  onSetQueueOrder?: (nextQueue: Track[]) => void;
  onRemove: (trackId: string) => void;
  onClearQueue?: () => void;
  accentColor?: string;
  language?: string;
  isRemoteDesktop?: boolean;
  activeContextTitle?: string;
  smartDjTrack?: Track | null;
  smartDjAlternatives?: Track[];
  onAddToQueue?: (track: Track) => void;
  onPlayNext?: (track: Track) => void;
  recommendMode?: 'fresh' | 'mix' | 'off';
  onCycleRecommendMode?: () => void;
  isAiLoadingSmartDj?: boolean;
  onRefreshSmartDj?: () => void;
  onAddTrackToAlbum?: (track: Track) => void;
  onCreateAlbumFromQueue?: (tracks: Track[], suggestedTitle?: string) => void;
}

export const QueueModal: React.FC<QueueModalProps> = ({
  isOpen,
  onClose,
  currentTrack,
  isPlaying,
  queue,
  onPlayTrack,
  onReorder,
  onSetQueueOrder,
  onRemove,
  onClearQueue,
  accentColor = '#ffffff',
  language = 'vi',
  isRemoteDesktop = false,
  activeContextTitle,
  smartDjTrack,
  smartDjAlternatives = [],
  onAddToQueue,
  onPlayNext: _onPlayNext,
  recommendMode = 'fresh',
  onCycleRecommendMode,
  isAiLoadingSmartDj = false,
  onRefreshSmartDj,
  onAddTrackToAlbum,
  onCreateAlbumFromQueue,
}) => {
  const resolvedLanguage = (language as LanguageCode) || 'vi';
  const [draggedIndex, setDraggedIndex] = useState<number | null>(null);
  const [dragOverIndex, setDragOverIndex] = useState<number | null>(null);
  const [addedTrackIds, setAddedTrackIds] = useState<Set<string>>(new Set());
  const [queueSourceFilters, setQueueSourceFilters] = useState<QueueOnlineSource[]>(ALL_QUEUE_ONLINE_SOURCES);
  const rowElementsRef = useRef<Map<number, HTMLDivElement>>(new Map());
  const scrollContainerRef = useRef<HTMLDivElement>(null);
  const suppressNextClickRef = useRef(false);
  const pointerCleanupRef = useRef<(() => void) | null>(null);

  useEffect(() => {
    return () => {
      pointerCleanupRef.current?.();
    };
  }, []);

  const toggleQueueSource = (src: QueueOnlineSource) => {
    setQueueSourceFilters(prev => {
      const exists = prev.includes(src);
      if (exists && prev.length <= 1) return prev;
      return exists ? prev.filter(s => s !== src) : [...prev, src];
    });
  };

  // Show tracks coming up AFTER currentTrack (wrapping around so album/queue order is accurate)
  const upcomingTracks = useMemo(() => {
    if (!currentTrack || queue.length === 0) return queue;
    const curTitle = currentTrack.title.trim().toLowerCase();
    const curArtist = currentTrack.artist.trim().toLowerCase();
    const curIdx = queue.findIndex(
      t =>
        t.id === currentTrack.id ||
        (Boolean(t.path_or_url) && Boolean(currentTrack.path_or_url) && t.path_or_url === currentTrack.path_or_url) ||
        (t.title.trim().toLowerCase() === curTitle && t.artist.trim().toLowerCase() === curArtist)
    );
    if (curIdx !== -1) {
      return [...queue.slice(curIdx + 1), ...queue.slice(0, curIdx)];
    }
    return queue;
  }, [queue, currentTrack]);

  const queueSourceCounts = useMemo(() => {
    const counts: Record<QueueOnlineSource, number> = { youtube: 0, soundcloud: 0, audius: 0 };
    for (const t of upcomingTracks) {
      if (t.source === 'youtube' || t.source === 'soundcloud' || t.source === 'audius') {
        counts[t.source] += 1;
      }
    }
    return counts;
  }, [upcomingTracks]);

  const hasOnlineTracksInQueue =
    queueSourceCounts.youtube > 0 || queueSourceCounts.soundcloud > 0 || queueSourceCounts.audius > 0;

  const filteredUpcomingEntries = useMemo(() => {
    const enabledSet = new Set<string>(queueSourceFilters);
    return upcomingTracks
      .map((track, origIdx) => ({ track, origIdx }))
      .filter(({ track }) => {
        if (track.source === 'youtube' || track.source === 'soundcloud' || track.source === 'audius') {
          return enabledSet.has(track.source);
        }
        return true;
      });
  }, [upcomingTracks, queueSourceFilters]);

  const albumCandidateTracks = useMemo(() => {
    const list: Track[] = [];
    const seen = new Set<string>();
    const pushUnique = (t: Track | null | undefined) => {
      if (!t) return;
      const key = `${t.id}::${t.path_or_url || ''}`;
      if (seen.has(key)) return;
      seen.add(key);
      list.push(t);
    };
    pushUnique(currentTrack);
    for (const entry of filteredUpcomingEntries) {
      pushUnique(entry.track);
    }
    return list;
  }, [currentTrack, filteredUpcomingEntries]);

  // Combine Smart DJ candidate tracks
  const allSmartDjCandidates = useMemo(() => {
    const list: Track[] = [];
    if (smartDjTrack) list.push(smartDjTrack);
    smartDjAlternatives.forEach(alt => {
      if (!list.some(t => t.id === alt.id || (t.path_or_url && t.path_or_url === alt.path_or_url))) {
        list.push(alt);
      }
    });
    return list;
  }, [smartDjTrack, smartDjAlternatives]);

  if (!isOpen) return null;

  // Map reorder from upcomingTracks indices to actual queue ordering safely (handling wrap-around when currentTrack is mid-queue)
  const handleReorderUpcoming = (fromUpcomingIdx: number, toUpcomingIdx: number) => {
    if (fromUpcomingIdx === toUpcomingIdx) return;
    if (onSetQueueOrder && !isRemoteDesktop) {
      const nextUpcoming = [...upcomingTracks];
      if (fromUpcomingIdx < 0 || fromUpcomingIdx >= nextUpcoming.length || toUpcomingIdx < 0 || toUpcomingIdx >= nextUpcoming.length) {
        return;
      }
      const [moved] = nextUpcoming.splice(fromUpcomingIdx, 1);
      if (!moved) return;
      nextUpcoming.splice(toUpcomingIdx, 0, moved);

      let matchedCurrent: Track | null = null;
      if (currentTrack) {
        const curTitle = currentTrack.title.trim().toLowerCase();
        const curArtist = currentTrack.artist.trim().toLowerCase();
        matchedCurrent =
          queue.find(
            t =>
              t.id === currentTrack.id ||
              (Boolean(t.path_or_url) && Boolean(currentTrack.path_or_url) && t.path_or_url === currentTrack.path_or_url) ||
              (t.title.trim().toLowerCase() === curTitle && t.artist.trim().toLowerCase() === curArtist)
          ) || null;
      }
      onSetQueueOrder(matchedCurrent ? [matchedCurrent, ...nextUpcoming] : nextUpcoming);
      return;
    }

    const fromTrack = upcomingTracks[fromUpcomingIdx];
    const toTrack = upcomingTracks[toUpcomingIdx];
    if (!fromTrack || !toTrack) return;
    const fromQueueIdx = queue.findIndex(t => t.id === fromTrack.id || (t.path_or_url && t.path_or_url === fromTrack.path_or_url));
    const toQueueIdx = queue.findIndex(t => t.id === toTrack.id || (t.path_or_url && t.path_or_url === toTrack.path_or_url));
    if (fromQueueIdx !== -1 && toQueueIdx !== -1 && fromQueueIdx !== toQueueIdx) {
      onReorder(fromQueueIdx, toQueueIdx);
    }
  };

  const resolveDropOrigIndex = (clientY: number): number | null => {
    const entries = Array.from(rowElementsRef.current.entries())
      .map(([origIdx, el]) => ({ origIdx, rect: el.getBoundingClientRect() }))
      .filter(item => item.rect.height > 0)
      .sort((a, b) => a.rect.top - b.rect.top);
    if (entries.length === 0) return null;
    if (clientY <= entries[0].rect.top) return entries[0].origIdx;
    for (const item of entries) {
      const mid = item.rect.top + item.rect.height / 2;
      if (clientY <= item.rect.bottom) {
        return clientY < mid ? item.origIdx : item.origIdx;
      }
    }
    return entries[entries.length - 1].origIdx;
  };

  const handleReorderRef = useRef(handleReorderUpcoming);
  handleReorderRef.current = handleReorderUpcoming;

  const startPointerDrag = (e: React.PointerEvent, origIdx: number, immediate: boolean) => {
    if (e.button !== 0) return;
    if (!immediate) {
      const target = e.target as HTMLElement;
      if (target.closest('button, a, input, select, textarea')) return;
    }
    e.stopPropagation();

    pointerCleanupRef.current?.();

    const startX = e.clientX;
    const startY = e.clientY;
    const threshold = immediate ? 2 : 6;
    let dragActive = false;
    let latestOverIdx: number | null = origIdx;

    const cleanup = () => {
      window.removeEventListener('pointermove', onPointerMove);
      window.removeEventListener('pointerup', onPointerUp);
      window.removeEventListener('pointercancel', onPointerCancel);
      document.body.style.userSelect = '';
      document.body.style.cursor = '';
      pointerCleanupRef.current = null;
    };

    const onPointerMove = (moveEvent: PointerEvent) => {
      const dx = Math.abs(moveEvent.clientX - startX);
      const dy = Math.abs(moveEvent.clientY - startY);
      if (!dragActive) {
        if (dx < threshold && dy < threshold) return;
        dragActive = true;
        document.body.style.userSelect = 'none';
        document.body.style.cursor = 'grabbing';
        setDraggedIndex(origIdx);
        setDragOverIndex(origIdx);
      }

      const scroller = scrollContainerRef.current;
      if (scroller) {
        const sRect = scroller.getBoundingClientRect();
        if (moveEvent.clientY < sRect.top + 48) {
          scroller.scrollTop = Math.max(0, scroller.scrollTop - 12);
        } else if (moveEvent.clientY > sRect.bottom - 48) {
          scroller.scrollTop += 12;
        }
      }

      const hoverIdx = resolveDropOrigIndex(moveEvent.clientY);
      if (hoverIdx !== null) {
        latestOverIdx = hoverIdx;
        setDragOverIndex(hoverIdx);
      }
    };

    const finishDrag = (commit: boolean) => {
      cleanup();
      if (dragActive) {
        suppressNextClickRef.current = true;
        setTimeout(() => {
          suppressNextClickRef.current = false;
        }, 90);
        if (commit && latestOverIdx !== null && latestOverIdx !== origIdx) {
          handleReorderRef.current(origIdx, latestOverIdx);
        }
      }
      setDraggedIndex(null);
      setDragOverIndex(null);
    };

    const onPointerUp = () => finishDrag(true);
    const onPointerCancel = () => finishDrag(false);

    pointerCleanupRef.current = cleanup;
    window.addEventListener('pointermove', onPointerMove);
    window.addEventListener('pointerup', onPointerUp);
    window.addEventListener('pointercancel', onPointerCancel);
  };

  const handleMoveUp = (index: number) => {
    if (index > 0) {
      handleReorderUpcoming(index, index - 1);
    }
  };

  const handleMoveDown = (index: number) => {
    if (index < upcomingTracks.length - 1) {
      handleReorderUpcoming(index, index + 1);
    }
  };

  const handleAddTrackToQueue = (track: Track) => {
    if (onAddToQueue) {
      onAddToQueue(track);
      setAddedTrackIds(prev => new Set([...prev, track.id]));
    }
  };

  const handleAddAllSmartDj = () => {
    if (onAddToQueue) {
      allSmartDjCandidates.forEach(track => {
        onAddToQueue(track);
      });
      setAddedTrackIds(prev => new Set([...prev, ...allSmartDjCandidates.map(t => t.id)]));
    }
  };

  return (
    <div className="fixed inset-0 z-[90] flex justify-end select-none animate-fadeIn">
      {/* Backdrop */}
      <div 
        className="fixed inset-0 bg-black/60 backdrop-blur-sm transition-opacity" 
        onClick={onClose} 
      />

      {/* Right Drawer Container */}
      <div data-tour="queue-drawer" className="relative w-full sm:w-[450px] md:w-[480px] bg-zinc-950 border-l border-white/10 shadow-2xl flex flex-col h-full z-10">
        
        {/* Header */}
        <header className="flex items-center justify-between px-5 py-4 border-b border-white/10 shrink-0 bg-zinc-950/80 backdrop-blur-md">
          <div className="flex items-center gap-3">
            <div className="w-8 h-8 rounded-lg flex items-center justify-center border border-white/10 bg-white/5 text-zinc-300">
              <ListMusic className="w-4 h-4" />
            </div>
            <div>
              <h2 className="text-sm font-semibold text-white flex items-center gap-2">
                <span>{language === 'vi' ? 'Hàng đợi & Smart DJ' : 'Queue & Smart DJ'}</span>
                {isRemoteDesktop && (
                  <span className="text-[9px] font-mono px-1.5 py-0.5 rounded bg-sky-500/20 text-sky-400 border border-sky-500/30">
                    PC Remote
                  </span>
                )}
              </h2>
              <p className="text-[11px] font-mono text-zinc-400">
                {upcomingTracks.length > 0 
                  ? `${upcomingTracks.length} ${language === 'vi' ? 'bài hát trong danh sách' : 'tracks in queue'}`
                  : (language === 'vi' ? 'Smart DJ tự động nối tiếp' : 'Smart DJ auto-advancing')}
              </p>
            </div>
          </div>

          <div data-tour="queue-smartdj-controls" className="flex items-center gap-2">
            {/* Direct Smart DJ Mode Toggle Pill in Header */}
            {onCycleRecommendMode && (
              <button
                type="button"
                data-tour="queue-smartdj-toggle"
                onClick={onCycleRecommendMode}
                className={`px-3 py-1 rounded-full text-[11px] font-mono font-medium uppercase transition-colors cursor-pointer flex items-center gap-1.5 border ${
                  recommendMode !== 'off'
                    ? 'bg-white/10 border-white/20 text-white'
                    : 'bg-white/5 border-white/10 text-zinc-400 hover:text-white'
                }`}
                title={language === 'vi' ? 'Bấm để đổi chế độ Smart DJ (Fresh / Mix / Tắt)' : 'Click to cycle Smart DJ mode'}
              >
                <AudioLines className="w-3.5 h-3.5 text-zinc-300" />
                <span>{recommendMode === 'fresh' ? 'FRESH' : recommendMode === 'mix' ? 'MIX' : (language === 'vi' ? 'Tắt' : 'Off')}</span>
              </button>
            )}

            {/* Refresh Smart DJ Recommendations */}
            {onRefreshSmartDj && (
              <button
                type="button"
                onClick={onRefreshSmartDj}
                disabled={isAiLoadingSmartDj}
                className="p-1.5 rounded-lg border border-white/10 hover:border-white/20 bg-white/5 hover:bg-white/10 text-zinc-300 hover:text-white transition-colors cursor-pointer"
                title={language === 'vi' ? 'Làm mới gợi ý bài hát' : 'Refresh suggestions'}
              >
                <RotateCw className={`w-3.5 h-3.5 ${isAiLoadingSmartDj ? 'animate-spin' : ''}`} />
              </button>
            )}

            {/* Close Drawer Button */}
            <button
              type="button"
              onClick={onClose}
              className="p-1.5 rounded-full hover:bg-white/10 text-zinc-400 hover:text-white transition-colors cursor-pointer ml-1"
              title={language === 'vi' ? 'Đóng' : 'Close'}
            >
              <X className="w-5 h-5" />
            </button>
          </div>
        </header>

        {/* Content Area */}
        <div ref={scrollContainerRef} className="flex-1 overflow-y-auto p-4 space-y-5">
          
          {/* 1. NOW PLAYING */}
          {currentTrack && (
            <div>
              <div className="text-[11px] font-mono font-medium tracking-wider text-zinc-400 uppercase mb-2 px-1 flex items-center justify-between">
                <span>{language === 'vi' ? 'Đang phát' : 'Now Playing'}</span>
                {isPlaying && (
                  <span className="flex items-center gap-1.5 font-mono text-[10px] text-emerald-400">
                    <span className="w-1.5 h-1.5 rounded-full bg-emerald-400" />
                    {language === 'vi' ? 'Đang phát' : 'Playing'}
                  </span>
                )}
              </div>

              <div className="flex items-center gap-3 p-3 rounded-2xl border border-white/10 bg-zinc-900/40 shadow-sm">
                <div className="relative w-12 h-12 rounded-xl overflow-hidden shrink-0 border border-white/10 bg-zinc-950">
                  {currentTrack.cover_art ? (
                    <img src={currentTrack.cover_art} alt="" className="w-full h-full object-cover" />
                  ) : (
                    <div className="w-full h-full bg-white/5 flex items-center justify-center">
                      <Music className="w-5 h-5 text-zinc-400" />
                    </div>
                  )}
                  {isPlaying && (
                    <div className="absolute inset-0 bg-black/40 flex items-center justify-center">
                      <Disc className="w-6 h-6 animate-spin text-white/80" />
                    </div>
                  )}
                </div>

                <div className="flex-1 min-w-0 pr-2">
                  <h3 className="text-xs sm:text-sm font-semibold text-white truncate">
                    {currentTrack.title}
                  </h3>
                  <p className="text-[11px] text-zinc-400 truncate mt-0.5 font-mono">
                    {currentTrack.artist || '—'}
                  </p>
                </div>

                {isTrackLiveBroadcast(currentTrack) ? (
                  <SourceBadge kind="live" label="LIVE" size="sm" />
                ) : currentTrack.duration_secs ? (
                  <span className="text-[11px] font-mono text-zinc-400 shrink-0">
                    {formatTime(currentTrack.duration_secs)}
                  </span>
                ) : null}
              </div>
            </div>
          )}

          {/* 2. UP NEXT QUEUE */}
          <div>
            <div className="text-[11px] font-mono font-medium tracking-wider text-zinc-400 uppercase mb-2 px-1 flex items-center justify-between">
              <span className="flex items-center gap-1.5">
                <ListMusic className="w-3.5 h-3.5 text-zinc-400" />
                <span>
                  {activeContextTitle 
                    ? `${language === 'vi' ? 'Tiếp theo trong' : 'Next from'}: ${activeContextTitle}`
                    : (language === 'vi' ? 'Bài tiếp theo' : 'Up Next')}
                </span>
              </span>

              {upcomingTracks.length > 0 && onClearQueue && (
                <button
                  type="button"
                  onClick={onClearQueue}
                  className="text-[10px] text-zinc-400 hover:text-red-400 px-2 py-0.5 rounded border border-white/10 hover:border-red-400/30 transition-colors cursor-pointer"
                >
                  {language === 'vi' ? 'Xoá hết' : 'Clear'}
                </button>
              )}
            </div>

            {(hasOnlineTracksInQueue || (Boolean(onCreateAlbumFromQueue) && albumCandidateTracks.length > 0)) && (
              <div
                className="flex flex-wrap items-center gap-1.5 mb-2.5 px-1"
                role="group"
                aria-label={language === 'vi' ? 'Lọc nguồn trong hàng đợi' : 'Filter queue by source'}
              >
                {hasOnlineTracksInQueue && ([
                  { id: 'youtube' as QueueOnlineSource, label: 'YouTube', icon: <YoutubeIcon className="w-3 h-3" /> },
                  { id: 'soundcloud' as QueueOnlineSource, label: 'SoundCloud', icon: <SoundCloudIcon className="w-3 h-3" /> },
                  { id: 'audius' as QueueOnlineSource, label: 'Audius', icon: <AudiusIcon className="w-3 h-3" /> },
                ]).map(opt => {
                  const checked = queueSourceFilters.includes(opt.id);
                  return (
                    <button
                      key={opt.id}
                      type="button"
                      onClick={() => toggleQueueSource(opt.id)}
                      className={`inline-flex items-center gap-1.5 px-2 py-1 rounded-lg text-[10px] font-medium border transition-colors cursor-pointer ${
                        checked
                          ? 'bg-white/[0.08] text-white border-white/20 hover:bg-white/[0.12]'
                          : 'bg-zinc-900/50 text-zinc-500 border-white/[0.06] hover:text-zinc-300'
                      }`}
                    >
                      <span
                        className={`w-3 h-3 rounded-[3px] flex items-center justify-center border transition-colors ${
                          checked ? 'bg-white text-zinc-950 border-white' : 'bg-transparent border-zinc-600 text-transparent'
                        }`}
                      >
                        <Check className="w-2 h-2 stroke-[3]" />
                      </span>
                      {opt.icon}
                      <span>{opt.label}</span>
                      <span className="font-mono text-zinc-400">({queueSourceCounts[opt.id]})</span>
                    </button>
                  );
                })}
                {onCreateAlbumFromQueue && albumCandidateTracks.length > 0 && (
                  <button
                    type="button"
                    onClick={() => onCreateAlbumFromQueue(albumCandidateTracks, activeContextTitle)}
                    className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-[10px] font-semibold border border-white/20 bg-white/[0.08] hover:bg-white/[0.14] text-white transition-colors cursor-pointer"
                    title={pickLang(resolvedLanguage, {
                      vi: 'Tạo album mới từ danh sách đang phát',
                      en: 'Create new album from this queue',
                      ja: 'このキューから新しいアルバムを作成',
                      zh: '从当前队列创建新专辑',
                      ko: '이 대기열로 새 앨범 만들기',
                    })}
                  >
                    <FolderPlus className="w-3 h-3 text-zinc-200" />
                    <span>
                      {pickLang(resolvedLanguage, {
                        vi: 'Tạo album',
                        en: 'Create album',
                        ja: 'アルバム作成',
                        zh: '创建专辑',
                        ko: '앨범 만들기',
                      })}
                    </span>
                  </button>
                )}
              </div>
            )}

            {filteredUpcomingEntries.length > 0 ? (
              <div className="space-y-1.5">
                {filteredUpcomingEntries.map(({ track, origIdx }, displayIdx) => {
                  const isBeingDragged = draggedIndex === origIdx;
                  const isOver = dragOverIndex === origIdx && draggedIndex !== null && draggedIndex !== origIdx;
                  const isDropAbove = isOver && draggedIndex! > origIdx;
                  const isDropBelow = isOver && draggedIndex! < origIdx;

                  return (
                    <div
                      key={`${track.id}_${origIdx}`}
                      ref={(el) => {
                        if (el) rowElementsRef.current.set(origIdx, el);
                        else rowElementsRef.current.delete(origIdx);
                      }}
                      onPointerDown={(e) => startPointerDrag(e, origIdx, false)}
                      style={{ userSelect: 'none', touchAction: 'pan-y' }}
                      className={`group flex items-center gap-2 p-2 rounded-xl transition-colors border ${
                        isBeingDragged
                          ? 'opacity-50 border-dashed border-white/40 bg-white/[0.06]'
                          : isDropAbove
                          ? 'border-white/20 border-t-2 border-t-white bg-white/10'
                          : isDropBelow
                          ? 'border-white/20 border-b-2 border-b-white bg-white/10'
                          : 'border-white/5 bg-zinc-900/40 hover:bg-zinc-800/60 hover:border-white/10'
                      }`}
                    >
                      {/* Drag Handle & Reorder Controls */}
                      <div className="flex items-center gap-0.5 shrink-0 text-zinc-500">
                        <div
                          onPointerDown={(e) => startPointerDrag(e, origIdx, true)}
                          style={{ touchAction: 'none' }}
                          className="cursor-grab active:cursor-grabbing p-1.5 hover:text-zinc-200 transition-colors"
                          title={language === 'vi' ? 'Giữ và kéo để đổi thứ tự' : 'Hold and drag to reorder'}
                        >
                          <GripVertical className="w-4 h-4 pointer-events-none" />
                        </div>
                        <div className="flex flex-col">
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              handleMoveUp(origIdx);
                            }}
                            disabled={origIdx === 0}
                            className="p-0.5 hover:text-white disabled:opacity-20 cursor-pointer"
                            title={language === 'vi' ? 'Lên trên' : 'Move up'}
                          >
                            <ChevronUp className="w-3 h-3" />
                          </button>
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              handleMoveDown(origIdx);
                            }}
                            disabled={origIdx === upcomingTracks.length - 1}
                            className="p-0.5 hover:text-white disabled:opacity-20 cursor-pointer"
                            title={language === 'vi' ? 'Xuống dưới' : 'Move down'}
                          >
                            <ChevronDown className="w-3 h-3" />
                          </button>
                        </div>
                      </div>

                      {/* Track Sequence Number */}
                      <span className="text-[10px] font-mono text-zinc-500 w-4 text-center shrink-0">
                        {displayIdx + 1}
                      </span>

                      {/* Thumbnail with Click to Play */}
                      <div 
                        onClick={() => {
                          if (suppressNextClickRef.current) return;
                          onPlayTrack(track);
                        }}
                        className="relative w-9 h-9 rounded-lg overflow-hidden shrink-0 border border-white/10 bg-zinc-950 cursor-pointer group/thumb"
                      >
                        {track.cover_art ? (
                          <img src={track.cover_art} alt="" className="w-full h-full object-cover" />
                        ) : (
                          <div className="w-full h-full flex items-center justify-center">
                            <Music className="w-3.5 h-3.5 text-zinc-500" />
                          </div>
                        )}
                        <div className="absolute inset-0 bg-black/60 opacity-0 group-hover/thumb:opacity-100 flex items-center justify-center transition-opacity">
                          <Play className="w-3.5 h-3.5 fill-current text-white" />
                        </div>
                      </div>

                      {/* Title & Artist */}
                      <div 
                        onClick={() => {
                          if (suppressNextClickRef.current) return;
                          onPlayTrack(track);
                        }}
                        className="flex-1 min-w-0 pr-1 cursor-pointer"
                      >
                        <p className="text-xs font-semibold text-white truncate group-hover:text-zinc-200 transition-colors">
                          {track.title}
                        </p>
                        <p className="text-[10px] text-zinc-400 truncate mt-0.5">
                          {track.artist || '—'}
                        </p>
                      </div>

                      {/* Duration / LIVE */}
                      {isTrackLiveBroadcast(track) ? (
                        <SourceBadge kind="live" label="LIVE" size="sm" />
                      ) : track.duration_secs ? (
                        <span className="text-[10px] font-mono text-zinc-400 shrink-0">
                          {formatTime(track.duration_secs)}
                        </span>
                      ) : null}

                      {/* Add to Album Action (left of Delete) */}
                      {onAddTrackToAlbum && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            onAddTrackToAlbum(track);
                          }}
                          className="p-1.5 rounded-lg text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer shrink-0"
                          title={pickLang(resolvedLanguage, {
                            vi: 'Thêm vào album',
                            en: 'Add to album',
                            ja: 'アルバムに追加',
                            zh: '添加到专辑',
                            ko: '앨범에 추가',
                          })}
                        >
                          <FolderPlus className="w-3.5 h-3.5" />
                        </button>
                      )}

                      {/* Delete / Remove Action */}
                      <button
                        type="button"
                        onClick={() => onRemove(track.id)}
                        className="p-1.5 rounded-lg text-zinc-400 hover:text-red-400 hover:bg-red-500/10 transition-colors cursor-pointer shrink-0"
                        title={language === 'vi' ? 'Xoá khỏi hàng đợi' : 'Remove'}
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  );
                })}
              </div>
            ) : (
              <div className="p-3 rounded-xl border border-dashed border-white/10 bg-white/[0.02] text-center text-[11px] text-zinc-400">
                {language === 'vi' 
                  ? 'Đã phát hết bài trong album này. Smart DJ sẽ phát tiếp bài gợi ý bên dưới.'
                  : 'End of current playlist. Smart DJ will autoplay recommendations below.'}
              </div>
            )}
          </div>

          {/* 3. SMART DJ STUDIO SECTION */}
          <div className="space-y-3 pt-2 border-t border-white/10">
            {/* Smart DJ Section Banner */}
            <div className="flex items-center justify-between px-1">
              <span className="text-[11px] font-mono font-medium tracking-wider uppercase flex items-center gap-1.5 text-zinc-300">
                <Sparkles className="w-3.5 h-3.5 text-zinc-400" />
                <span>
                  {upcomingTracks.length > 0 
                    ? (language === 'vi' ? 'Khi hết danh sách: Smart DJ sẽ phát' : 'When list ends: Smart DJ plays')
                    : (language === 'vi' ? 'Smart DJ gợi ý bài tiếp theo' : 'Smart DJ Next Autoplay')}
                </span>
              </span>

              {allSmartDjCandidates.length > 1 && (
                <button
                  type="button"
                  onClick={handleAddAllSmartDj}
                  className="text-[10px] font-mono text-zinc-300 hover:text-white px-2 py-0.5 rounded border border-white/10 hover:border-white/20 transition-colors cursor-pointer flex items-center gap-1"
                >
                  <Plus className="w-3 h-3" />
                  <span>{language === 'vi' ? '+ Thêm tất cả' : '+ Add all'}</span>
                </button>
              )}
            </div>

            {/* Featured AI Top Pick */}
            {smartDjTrack && (
              <div className="p-3 rounded-2xl border border-white/10 bg-zinc-900/50 space-y-2.5">
                <div className="flex items-center gap-3">
                  <div className="relative w-12 h-12 rounded-xl overflow-hidden shrink-0 border border-white/10 bg-zinc-950 group">
                    {smartDjTrack.cover_art ? (
                      <img src={smartDjTrack.cover_art} alt="" className="w-full h-full object-cover" />
                    ) : (
                      <div className="w-full h-full flex items-center justify-center">
                        <Radio className="w-5 h-5 text-zinc-400" />
                      </div>
                    )}
                    <button
                      type="button"
                      onClick={() => onPlayTrack(smartDjTrack)}
                      className="absolute inset-0 bg-black/50 opacity-0 group-hover:opacity-100 flex items-center justify-center transition-opacity cursor-pointer"
                    >
                      <Play className="w-4 h-4 fill-current text-white" />
                    </button>
                  </div>

                  <div className="flex-1 min-w-0">
                    <span className="text-[10px] font-mono font-medium px-2 py-0.5 rounded-md bg-white/5 text-zinc-300 border border-white/10">
                      Smart DJ Selection
                    </span>
                    <h4 className="text-xs sm:text-sm font-semibold text-white truncate mt-1">
                      {smartDjTrack.title}
                    </h4>
                    <p className="text-[11px] text-zinc-400 truncate mt-0.5 font-mono">
                      {smartDjTrack.artist || '—'}
                    </p>
                  </div>
                </div>

                <div className="flex items-center gap-2 pt-1 border-t border-white/5">
                  {/* Play Now Button — Minimal & Modern White Button */}
                  <button
                    type="button"
                    onClick={() => onPlayTrack(smartDjTrack)}
                    className="flex-1 py-2 px-3 rounded-xl font-semibold text-xs transition-colors cursor-pointer flex items-center justify-center gap-2 bg-white hover:bg-zinc-200 text-zinc-950 active:scale-95"
                  >
                    <Play className="w-3.5 h-3.5 fill-current text-zinc-950" />
                    <span>{language === 'vi' ? 'Phát ngay' : 'Play Now'}</span>
                  </button>

                  {/* Add to Queue Button */}
                  <button
                    type="button"
                    onClick={() => handleAddTrackToQueue(smartDjTrack)}
                    className="flex-1 py-2 px-3 rounded-xl font-medium text-xs bg-white/10 hover:bg-white/15 text-white transition-colors cursor-pointer flex items-center justify-center gap-1.5 border border-white/10 active:scale-95"
                  >
                    {addedTrackIds.has(smartDjTrack.id) ? (
                      <>
                        <Check className="w-3.5 h-3.5 text-emerald-400" />
                        <span className="text-emerald-400">{language === 'vi' ? 'Đã thêm' : 'Added'}</span>
                      </>
                    ) : (
                      <>
                        <Plus className="w-3.5 h-3.5" />
                        <span>{language === 'vi' ? 'Thêm vào hàng đợi' : 'Add to Queue'}</span>
                      </>
                    )}
                  </button>
                </div>
              </div>
            )}

            {/* List of Similar AI Recommendations */}
            {allSmartDjCandidates.filter(t => t.id !== smartDjTrack?.id).length > 0 && (
              <div className="space-y-1.5 pt-1">
                <div className="text-[10px] font-mono text-zinc-400 px-1 uppercase tracking-wider">
                  {language === 'vi' ? 'Gợi ý tương tự cho gu nhạc của bạn:' : 'More suggestions matching your taste:'}
                </div>

                {allSmartDjCandidates
                  .filter(t => t.id !== smartDjTrack?.id)
                  .slice(0, 8)
                  .map((recTrack) => {
                    const isAdded = addedTrackIds.has(recTrack.id);

                    return (
                      <div
                        key={recTrack.id}
                        className="flex items-center gap-2.5 p-2 rounded-xl bg-zinc-900/30 hover:bg-zinc-800/50 border border-white/5 transition-colors group"
                      >
                        <div 
                          onClick={() => onPlayTrack(recTrack)}
                          className="relative w-8 h-8 rounded-lg overflow-hidden shrink-0 border border-white/10 bg-zinc-950 cursor-pointer group/rec"
                        >
                          {recTrack.cover_art ? (
                            <img src={recTrack.cover_art} alt="" className="w-full h-full object-cover" />
                          ) : (
                            <div className="w-full h-full flex items-center justify-center">
                              <Music className="w-3 h-3 text-zinc-400" />
                            </div>
                          )}
                          <div className="absolute inset-0 bg-black/60 opacity-0 group-hover/rec:opacity-100 flex items-center justify-center transition-opacity">
                            <Play className="w-3 h-3 fill-current text-white" />
                          </div>
                        </div>

                        <div 
                          onClick={() => onPlayTrack(recTrack)}
                          className="flex-1 min-w-0 cursor-pointer"
                        >
                          <p className="text-xs font-semibold text-white truncate group-hover:text-zinc-200 transition-colors">
                            {recTrack.title}
                          </p>
                          <p className="text-[10px] text-zinc-400 truncate mt-0.5 font-mono">
                            {recTrack.artist || '—'}
                          </p>
                        </div>

                        {isTrackLiveBroadcast(recTrack) ? (
                          <SourceBadge kind="live" label="LIVE" size="sm" />
                        ) : recTrack.duration_secs ? (
                          <span className="text-[10px] font-mono text-zinc-400 shrink-0">
                            {formatTime(recTrack.duration_secs)}
                          </span>
                        ) : null}

                        <button
                          type="button"
                          onClick={() => handleAddTrackToQueue(recTrack)}
                          className={`p-1.5 rounded-lg border transition-colors cursor-pointer shrink-0 flex items-center justify-center ${
                            isAdded
                              ? 'bg-emerald-500/15 border-emerald-500/30 text-emerald-400'
                              : 'bg-white/5 border-white/10 text-zinc-300 hover:text-white hover:bg-white/10'
                          }`}
                          title={isAdded ? (language === 'vi' ? 'Đã thêm' : 'Added') : (language === 'vi' ? 'Thêm vào hàng đợi' : 'Add to queue')}
                        >
                          {isAdded ? <Check className="w-3.5 h-3.5" /> : <Plus className="w-3.5 h-3.5" />}
                        </button>
                      </div>
                    );
                  })}
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
