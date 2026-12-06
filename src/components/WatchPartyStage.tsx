import React, { useEffect, useRef, useState, useCallback } from 'react';
import { invoke } from '@tauri-apps/api/core';
import {
  Tv,
  Play,
  Pause,
  SkipForward,
  Volume2,
  VolumeX,
  Search,
  ListVideo,
  Plus,
  Trash2,
  Maximize2,
  Minimize2,
  X,
  Loader2,
  AlertCircle,
  Link as LinkIcon,
  Gauge,
} from 'lucide-react';
import { SearchResult } from '../types';
import { LanguageCode } from '../locales/i18n';

export interface WatchPartyVideoItem {
  id: string;
  videoId: string;
  title: string;
  author: string;
  thumbnail: string;
  durationSecs?: number;
  addedBy: {
    id: string;
    name: string;
  };
}

export interface WatchPartyState {
  isOpen: boolean;
  serverId: string;
  channelId: string;
  currentVideo: WatchPartyVideoItem | null;
  queue: WatchPartyVideoItem[];
  isPlaying: boolean;
  playbackTime: number;
  playbackRate: number;
  updatedAt: number;
  updatedBy: {
    id: string;
    name: string;
  };
  revision: number;
}

export interface WatchPartyTickPayload {
  serverId: string;
  channelId: string;
  videoId: string;
  playbackTime: number;
  playbackRate: number;
  isPlaying: boolean;
  updatedAt: number;
}

interface WatchPartyStageProps {
  state: WatchPartyState;
  syncTick: WatchPartyTickPayload | null;
  currentUser: { id: string; name: string };
  isRoomLeader: boolean;
  isDeafened: boolean;
  isLight: boolean;
  accentColor: string;
  language: LanguageCode;
  onBroadcastState: (next: WatchPartyState) => void;
  onClose: () => void;
}

const SPEED_OPTIONS = [0.5, 1, 1.25, 1.5, 2] as const;

const QUICK_SUGGESTIONS = [
  'Lofi Chill',
  'MV Vpop',
  'EDM Remix',
  'Anime OST',
  'Podcast',
];

export function extractWatchPartyVideoId(raw: string): string | null {
  const input = (raw || '').trim();
  if (!input) return null;
  if (/^[A-Za-z0-9_-]{11}$/.test(input)) return input;
  const patterns = [
    /[?&]v=([A-Za-z0-9_-]{11})(?:[&#]|$)/i,
    /youtu\.be\/([A-Za-z0-9_-]{11})(?:[?&#/]|$)/i,
    /youtube\.com\/shorts\/([A-Za-z0-9_-]{11})(?:[?&#/]|$)/i,
    /youtube\.com\/live\/([A-Za-z0-9_-]{11})(?:[?&#/]|$)/i,
    /youtube\.com\/embed\/([A-Za-z0-9_-]{11})(?:[?&#/]|$)/i,
  ];
  for (const re of patterns) {
    const match = input.match(re);
    if (match?.[1]) return match[1];
  }
  return null;
}

async function fetchYoutubeOembedMeta(
  videoId: string
): Promise<{ title: string; author: string; thumbnail: string }> {
  const fallback = {
    title: `YouTube Video (${videoId})`,
    author: 'YouTube',
    thumbnail: `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
  };
  try {
    const res = await fetch(
      `https://www.youtube.com/oembed?url=${encodeURIComponent(`https://www.youtube.com/watch?v=${videoId}`)}&format=json`
    );
    if (!res.ok) return fallback;
    const data = await res.json();
    return {
      title: (data?.title && String(data.title).trim()) || fallback.title,
      author: (data?.author_name && String(data.author_name).trim()) || fallback.author,
      thumbnail: (data?.thumbnail_url && String(data.thumbnail_url).trim()) || fallback.thumbnail,
    };
  } catch {
    return fallback;
  }
}

function formatDuration(secs: number): string {
  if (!Number.isFinite(secs) || secs <= 0) return '0:00';
  const total = Math.floor(secs);
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  if (h > 0) {
    return `${h}:${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
  }
  return `${m}:${String(s).padStart(2, '0')}`;
}

export const WatchPartyStage: React.FC<WatchPartyStageProps> = ({
  state,
  syncTick,
  currentUser,
  isRoomLeader,
  isDeafened,
  isLight,
  accentColor,
  language,
  onBroadcastState,
  onClose,
}) => {
  const isVi = language === 'vi';
  const stageWrapperRef = useRef<HTMLDivElement | null>(null);
  const playerContainerRef = useRef<HTMLDivElement | null>(null);
  const ytPlayerRef = useRef<any>(null);
  const playerReadyRef = useRef(false);
  const stateRef = useRef(state);
  stateRef.current = state;

  const isRoomLeaderRef = useRef(isRoomLeader);
  isRoomLeaderRef.current = isRoomLeader;
  const isDeafenedRef = useRef(isDeafened);
  isDeafenedRef.current = isDeafened;
  const currentUserRef = useRef(currentUser);
  currentUserRef.current = currentUser;
  const onBroadcastRef = useRef(onBroadcastState);
  onBroadcastRef.current = onBroadcastState;

  const lastAutoEndedIdRef = useRef<string | null>(null);

  const [isSidePanelOpen, setIsSidePanelOpen] = useState(true);
  const [sideTab, setSideTab] = useState<'search' | 'queue'>('search');
  const [isCompactMode, setIsCompactMode] = useState(false);
  const [isFullscreen, setIsFullscreen] = useState(false);

  const [searchQuery, setSearchQuery] = useState('');
  const [isSearching, setIsSearching] = useState(false);
  const [searchResults, setSearchResults] = useState<WatchPartyVideoItem[]>([]);
  const [searchError, setSearchError] = useState<string | null>(null);

  const [localTime, setLocalTime] = useState(0);
  const [localDuration, setLocalDuration] = useState(0);
  const [isSeeking, setIsSeeking] = useState(false);
  const [seekPreviewTime, setSeekPreviewTime] = useState(0);
  const [needsTapToUnmute, setNeedsTapToUnmute] = useState(false);
  const [embedErrorCode, setEmbedErrorCode] = useState<number | null>(null);

  const [volume, setVolume] = useState<number>(() => {
    try {
      const saved = Number(localStorage.getItem('spytify_watch_party_volume'));
      return Number.isFinite(saved) && saved >= 0 && saved <= 100 ? saved : 80;
    } catch {
      return 80;
    }
  });
  const [isLocalMuted, setIsLocalMuted] = useState(false);
  const volumeRef = useRef(volume);
  volumeRef.current = volume;
  const isLocalMutedRef = useRef(isLocalMuted);
  isLocalMutedRef.current = isLocalMuted;

  const getProjectedTime = useCallback((s: WatchPartyState): number => {
    if (!s.isPlaying) return Math.max(0, s.playbackTime || 0);
    const elapsed = Math.max(0, (Date.now() - (s.updatedAt || Date.now())) / 1000);
    return Math.max(0, (s.playbackTime || 0) + elapsed * (s.playbackRate || 1));
  }, []);

  const applyPlayerVolume = useCallback((player?: any) => {
    const p = player || ytPlayerRef.current;
    if (!p || !playerReadyRef.current) return;
    try {
      if (isDeafenedRef.current || isLocalMutedRef.current || volumeRef.current <= 0) {
        p.mute?.();
        p.setVolume?.(0);
      } else {
        p.unMute?.();
        p.setVolume?.(Math.round(volumeRef.current));
      }
    } catch {}
  }, []);

  const syncPlayerToTarget = useCallback(
    (targetTime: number, shouldPlay: boolean, rate: number) => {
      const p = ytPlayerRef.current;
      if (!p || !playerReadyRef.current) return;
      try {
        if (typeof p.getPlaybackRate === 'function' && p.getPlaybackRate() !== rate) {
          p.setPlaybackRate?.(rate);
        }
        const cur = typeof p.getCurrentTime === 'function' ? p.getCurrentTime() : targetTime;
        if (Math.abs(cur - targetTime) > 1.5) {
          p.seekTo?.(targetTime, true);
        }
        const playerState = typeof p.getPlayerState === 'function' ? p.getPlayerState() : -1;
        if (shouldPlay) {
          if (playerState !== 1 && playerState !== 3) {
            p.playVideo?.();
          }
        } else if (playerState === 1 || playerState === 3) {
          p.pauseVideo?.();
        }
      } catch {}
    },
    []
  );

  // Sync volume/deafen updates
  useEffect(() => {
    applyPlayerVolume();
  }, [volume, isLocalMuted, isDeafened, applyPlayerVolume]);

  // Fullscreen listener
  useEffect(() => {
    const onFsChange = () => {
      setIsFullscreen(Boolean(document.fullscreenElement && document.fullscreenElement === stageWrapperRef.current));
    };
    document.addEventListener('fullscreenchange', onFsChange);
    return () => document.removeEventListener('fullscreenchange', onFsChange);
  }, []);

  const emitNextState = useCallback(
    (patch: Partial<WatchPartyState>) => {
      const cur = stateRef.current;
      const now = Date.now();
      const next: WatchPartyState = {
        ...cur,
        ...patch,
        updatedAt: now,
        revision: Math.max((cur.revision || 0) + 1, now),
        updatedBy: currentUserRef.current,
      };
      onBroadcastRef.current(next);
    },
    []
  );

  const handlePlayVideoNow = useCallback(
    (item: WatchPartyVideoItem, removeFromQueueId?: string) => {
      const cur = stateRef.current;
      const nextQueue = removeFromQueueId
        ? cur.queue.filter(q => q.id !== removeFromQueueId)
        : cur.queue;
      setEmbedErrorCode(null);
      setNeedsTapToUnmute(false);
      emitNextState({
        isOpen: true,
        currentVideo: item,
        queue: nextQueue,
        isPlaying: true,
        playbackTime: 0,
        playbackRate: cur.playbackRate || 1,
      });
    },
    [emitNextState]
  );

  const handleSkipNext = useCallback(() => {
    const cur = stateRef.current;
    if (cur.queue.length === 0) return;
    const [nextItem, ...restQueue] = cur.queue;
    setEmbedErrorCode(null);
    setNeedsTapToUnmute(false);
    emitNextState({
      currentVideo: nextItem,
      queue: restQueue,
      isPlaying: true,
      playbackTime: 0,
    });
  }, [emitNextState]);

  // Mount & recreate YT.Player cleanly whenever currentVideo?.videoId changes
  const activeVideoId = state.currentVideo?.videoId || null;
  const activeVideoRecordId = state.currentVideo?.id || null;

  useEffect(() => {
    const container = playerContainerRef.current;
    if (!container || !activeVideoId) {
      playerReadyRef.current = false;
      if (ytPlayerRef.current) {
        try {
          ytPlayerRef.current.destroy?.();
        } catch {}
        ytPlayerRef.current = null;
      }
      if (container) container.innerHTML = '';
      setLocalTime(0);
      setLocalDuration(0);
      return;
    }

    let cancelled = false;
    let pollTimer: number | null = null;
    let autoplayCheckTimer: number | null = null;
    setEmbedErrorCode(null);
    setNeedsTapToUnmute(false);
    playerReadyRef.current = false;

    const mountPlayer = () => {
      if (cancelled || !playerContainerRef.current) return;
      const YT = (window as any).YT;
      if (!YT || !YT.Player) return false;

      container.innerHTML = '';
      const hostEl = document.createElement('div');
      hostEl.style.width = '100%';
      hostEl.style.height = '100%';
      container.appendChild(hostEl);

      const latest = stateRef.current;
      const startSeconds = Math.floor(getProjectedTime(latest));

      const player = new YT.Player(hostEl, {
        width: '100%',
        height: '100%',
        videoId: activeVideoId,
        playerVars: {
          autoplay: latest.isPlaying ? 1 : 0,
          controls: 0,
          disablekb: 1,
          rel: 0,
          modestbranding: 1,
          playsinline: 1,
          iv_load_policy: 3,
          enablejsapi: 1,
          start: startSeconds,
          origin: typeof window !== 'undefined' ? window.location.origin : undefined,
        },
        events: {
          onReady: (ev: any) => {
            if (cancelled) return;
            playerReadyRef.current = true;
            const p = ev.target;
            ytPlayerRef.current = p;
            applyPlayerVolume(p);
            const curState = stateRef.current;
            const target = getProjectedTime(curState);
            try {
              p.setPlaybackRate?.(curState.playbackRate || 1);
              if (target > 1) p.seekTo?.(target, true);
              if (curState.isPlaying) {
                p.playVideo?.();
              } else {
                p.pauseVideo?.();
              }
              const dur = p.getDuration?.();
              if (typeof dur === 'number' && dur > 0) setLocalDuration(dur);
            } catch {}

            if (autoplayCheckTimer) window.clearTimeout(autoplayCheckTimer);
            autoplayCheckTimer = window.setTimeout(() => {
              if (cancelled || !stateRef.current.isPlaying) return;
              try {
                const st = p.getPlayerState?.();
                if (st !== 1 && st !== 3) {
                  setNeedsTapToUnmute(true);
                }
              } catch {}
            }, 1800);
          },
          onStateChange: (ev: any) => {
            if (cancelled) return;
            const code = ev?.data;
            if (code === 1) {
              setNeedsTapToUnmute(false);
              setEmbedErrorCode(null);
              const dur = ev.target?.getDuration?.();
              if (typeof dur === 'number' && dur > 0) setLocalDuration(dur);
            } else if (code === 0) {
              // ENDED: advance once via room leader (or latest updater)
              const curState = stateRef.current;
              const curVid = curState.currentVideo;
              if (!curVid) return;
              if (lastAutoEndedIdRef.current === curVid.id) return;
              if (!isRoomLeaderRef.current && curState.updatedBy.id !== currentUserRef.current.id) {
                return;
              }
              lastAutoEndedIdRef.current = curVid.id;
              if (curState.queue.length > 0) {
                const [nextItem, ...rest] = curState.queue;
                emitNextState({
                  currentVideo: nextItem,
                  queue: rest,
                  isPlaying: true,
                  playbackTime: 0,
                });
              } else {
                const endDur = ev.target?.getDuration?.() || curVid.durationSecs || curState.playbackTime;
                emitNextState({
                  isPlaying: false,
                  playbackTime: endDur,
                });
              }
            }
          },
          onError: (ev: any) => {
            if (cancelled) return;
            const code = Number(ev?.data) || 150;
            setEmbedErrorCode(code);
          },
        },
      });
      ytPlayerRef.current = player;
      return true;
    };

    if (!mountPlayer()) {
      pollTimer = window.setInterval(() => {
        if (mountPlayer() && pollTimer) {
          window.clearInterval(pollTimer);
          pollTimer = null;
        }
      }, 200);
    }

    return () => {
      cancelled = true;
      if (pollTimer) window.clearInterval(pollTimer);
      if (autoplayCheckTimer) window.clearTimeout(autoplayCheckTimer);
      playerReadyRef.current = false;
      if (ytPlayerRef.current) {
        try {
          ytPlayerRef.current.destroy?.();
        } catch {}
        ytPlayerRef.current = null;
      }
      if (playerContainerRef.current) {
        playerContainerRef.current.innerHTML = '';
      }
    };
  }, [activeVideoId, activeVideoRecordId, applyPlayerVolume, emitNextState, getProjectedTime]);

  // React to remote play/pause/seek/rate updates
  useEffect(() => {
    if (!state.currentVideo || !playerReadyRef.current) return;
    const target = getProjectedTime(state);
    syncPlayerToTarget(target, state.isPlaying, state.playbackRate || 1);
    if (!state.isPlaying) {
      setNeedsTapToUnmute(false);
    }
  }, [
    state.revision,
    state.isPlaying,
    state.playbackTime,
    state.playbackRate,
    state.updatedAt,
    state.currentVideo,
    getProjectedTime,
    syncPlayerToTarget,
  ]);

  // React to incoming periodic syncTick from room leader
  useEffect(() => {
    if (!syncTick || !stateRef.current.currentVideo || !playerReadyRef.current) return;
    if (syncTick.videoId !== stateRef.current.currentVideo.videoId) return;
    const elapsed = syncTick.isPlaying ? Math.max(0, (Date.now() - syncTick.updatedAt) / 1000) * (syncTick.playbackRate || 1) : 0;
    const target = Math.max(0, syncTick.playbackTime + elapsed);
    syncPlayerToTarget(target, syncTick.isPlaying, syncTick.playbackRate || 1);
  }, [syncTick, syncPlayerToTarget]);

  // Poll local currentTime & duration at 250ms for smooth timeline scrubber
  useEffect(() => {
    if (!activeVideoId) return;
    const timer = window.setInterval(() => {
      const p = ytPlayerRef.current;
      if (!p || !playerReadyRef.current) return;
      try {
        const cur = p.getCurrentTime?.();
        const dur = p.getDuration?.();
        if (typeof cur === 'number' && Number.isFinite(cur)) {
          setLocalTime(cur);
        }
        if (typeof dur === 'number' && Number.isFinite(dur) && dur > 0) {
          setLocalDuration(dur);
        }
      } catch {}
    }, 250);
    return () => window.clearInterval(timer);
  }, [activeVideoId]);

  const handleTogglePlayPause = () => {
    if (!state.currentVideo) return;
    let curPos = getProjectedTime(state);
    try {
      const pCur = ytPlayerRef.current?.getCurrentTime?.();
      if (typeof pCur === 'number' && Number.isFinite(pCur)) {
        curPos = pCur;
      }
    } catch {}
    const nextPlaying = !state.isPlaying;
    if (nextPlaying && ytPlayerRef.current && playerReadyRef.current) {
      applyPlayerVolume();
      ytPlayerRef.current.playVideo?.();
    }
    emitNextState({
      isPlaying: nextPlaying,
      playbackTime: curPos,
    });
  };

  const handleSeekCommit = (seconds: number) => {
    if (!state.currentVideo) return;
    const clamped = Math.max(0, Math.min(localDuration || state.currentVideo.durationSecs || 36000, seconds));
    setLocalTime(clamped);
    setIsSeeking(false);
    try {
      ytPlayerRef.current?.seekTo?.(clamped, true);
    } catch {}
    emitNextState({
      playbackTime: clamped,
    });
  };

  const handleCycleSpeed = () => {
    const curRate = state.playbackRate || 1;
    const idx = SPEED_OPTIONS.findIndex(r => r === curRate);
    const nextRate = SPEED_OPTIONS[(idx + 1) % SPEED_OPTIONS.length];
    let curPos = getProjectedTime(state);
    try {
      const pCur = ytPlayerRef.current?.getCurrentTime?.();
      if (typeof pCur === 'number' && Number.isFinite(pCur)) curPos = pCur;
    } catch {}
    emitNextState({
      playbackRate: nextRate,
      playbackTime: curPos,
    });
  };

  const handleToggleFullscreen = () => {
    const el = stageWrapperRef.current;
    if (!el) return;
    if (document.fullscreenElement === el) {
      document.exitFullscreen?.().catch(() => {});
    } else {
      el.requestFullscreen?.().catch(() => {});
    }
  };

  const runSearch = async (queryText: string) => {
    const q = queryText.trim();
    if (!q) return;
    setIsSearching(true);
    setSearchError(null);
    setSideTab('search');

    try {
      const directId = extractWatchPartyVideoId(q);
      if (directId) {
        const meta = await fetchYoutubeOembedMeta(directId);
        const item: WatchPartyVideoItem = {
          id: `wp_${directId}_${Date.now()}`,
          videoId: directId,
          title: meta.title,
          author: meta.author,
          thumbnail: meta.thumbnail,
          addedBy: currentUser,
        };
        setSearchResults([item]);
        return;
      }

      const res = await invoke<SearchResult[]>('search_online', {
        query: q,
        source: 'youtube',
      });
      const mapped: WatchPartyVideoItem[] = (res || [])
        .map((r, idx): WatchPartyVideoItem | null => {
          const vid = extractWatchPartyVideoId(r.url_or_id);
          if (!vid) return null;
          return {
            id: `wp_${vid}_${Date.now()}_${idx}`,
            videoId: vid,
            title: r.title || `YouTube (${vid})`,
            author: r.artist || 'YouTube',
            thumbnail: r.thumbnail || `https://i.ytimg.com/vi/${vid}/hqdefault.jpg`,
            durationSecs: r.duration_secs || undefined,
            addedBy: currentUser,
          };
        })
        .filter((x): x is WatchPartyVideoItem => Boolean(x));

      setSearchResults(mapped);
      if (mapped.length === 0) {
        setSearchError(isVi ? 'Không tìm thấy video phù hợp trên YouTube.' : 'No matching YouTube videos found.');
      }
    } catch {
      setSearchError(isVi ? 'Lỗi khi tìm kiếm YouTube. Thử dán trực tiếp link YouTube.' : 'YouTube search failed. Try pasting a direct YouTube URL.');
    } finally {
      setIsSearching(false);
    }
  };

  const handleAddToQueue = (item: WatchPartyVideoItem) => {
    const freshItem: WatchPartyVideoItem = {
      ...item,
      id: `wp_${item.videoId}_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
      addedBy: currentUser,
    };
    const cur = stateRef.current;
    if (!cur.currentVideo) {
      handlePlayVideoNow(freshItem);
      return;
    }
    emitNextState({
      queue: [...cur.queue, freshItem],
    });
  };

  const handleRemoveFromQueue = (itemId: string) => {
    const cur = stateRef.current;
    emitNextState({
      queue: cur.queue.filter(q => q.id !== itemId),
    });
  };

  const effectiveDuration = localDuration || state.currentVideo?.durationSecs || 0;
  const displayedTime = isSeeking ? seekPreviewTime : localTime;

  return (
    <div
      ref={stageWrapperRef}
      className={`w-full max-w-5xl mb-5 rounded-2xl border overflow-hidden shadow-2xl transition-all ${
        isLight
          ? 'bg-white border-slate-200 text-slate-900'
          : 'bg-[#0d0d14] border-white/10 text-white'
      } ${isFullscreen ? 'max-w-none mb-0 rounded-none h-screen flex flex-col justify-between bg-black' : ''}`}
    >
      {/* Header Bar */}
      <div
        className={`px-3.5 py-2.5 border-b flex items-center justify-between gap-2 flex-wrap ${
          isLight ? 'bg-slate-50 border-slate-200' : 'bg-[#12121b] border-white/10'
        }`}
      >
        <div className="flex items-center gap-2 min-w-0 flex-1">
          <div className="flex items-center gap-1.5 px-2 py-0.5 rounded-full bg-rose-500/15 border border-rose-500/40 text-rose-400 text-[10px] font-mono font-bold shrink-0">
            <span className="w-2 h-2 rounded-full bg-rose-500 animate-pulse" />
            <Tv className="w-3 h-3" />
            <span>WATCH PARTY</span>
          </div>
          <div className="min-w-0 flex-1">
            <p className="text-xs font-bold truncate">
              {state.currentVideo ? state.currentVideo.title : isVi ? 'Chưa chọn video — tìm hoặc dán link YouTube' : 'No video selected — search or paste YouTube URL'}
            </p>
            <p className={`text-[10px] font-mono truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
              {isVi ? 'Đồng bộ bởi' : 'Synced by'} @{state.updatedBy.name}
            </p>
          </div>
        </div>

        <div className="flex items-center gap-1.5 shrink-0">
          {!isCompactMode && (
            <button
              type="button"
              onClick={() => setIsSidePanelOpen(prev => !prev)}
              className={`px-2.5 py-1 rounded-lg border text-[11px] font-mono font-semibold flex items-center gap-1.5 cursor-pointer transition-colors ${
                isSidePanelOpen
                  ? 'bg-cyan-500/15 border-cyan-500/40 text-cyan-400'
                  : isLight
                  ? 'bg-white border-slate-300 text-slate-700 hover:bg-slate-100'
                  : 'bg-white/5 border-white/10 text-zinc-300 hover:bg-white/10'
              }`}
              title={isVi ? 'Hiện/Ẩn Tìm kiếm & Hàng đợi' : 'Toggle Search & Queue'}
            >
              <ListVideo className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">{isVi ? 'Tìm & Hàng đợi' : 'Search & Queue'}</span>
              {state.queue.length > 0 && (
                <span className="px-1.5 py-0.2 rounded-full bg-cyan-500/25 text-cyan-300 text-[10px] font-bold">
                  {state.queue.length}
                </span>
              )}
            </button>
          )}
          <button
            type="button"
            onClick={() => setIsCompactMode(prev => !prev)}
            className={`p-1.5 rounded-lg border cursor-pointer transition-colors ${
              isLight ? 'bg-white border-slate-300 text-slate-600 hover:bg-slate-100' : 'bg-white/5 border-white/10 text-zinc-400 hover:text-white hover:bg-white/10'
            }`}
            title={isCompactMode ? (isVi ? 'Mở rộng trình phát' : 'Expand player') : (isVi ? 'Thu gọn trình phát' : 'Minimize player')}
          >
            {isCompactMode ? <Maximize2 className="w-3.5 h-3.5" /> : <Minimize2 className="w-3.5 h-3.5" />}
          </button>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-lg bg-red-500/15 hover:bg-red-500/30 border border-red-500/30 text-red-400 hover:text-red-300 cursor-pointer transition-colors"
            title={isVi ? 'Đóng Watch Party cho cả phòng' : 'Close Watch Party for room'}
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      {/* Main Content Area (keep mounted in DOM with hidden height in compact mode so audio/sync continues) */}
      <div className={isCompactMode ? 'h-0 overflow-hidden' : `flex flex-col lg:flex-row ${isFullscreen ? 'flex-1 min-h-0' : ''}`}>
        {/* Left: Video Player + Synced Controls */}
        <div className="flex-1 min-w-0 flex flex-col bg-black">
          <div className={`relative w-full ${isFullscreen ? 'flex-1 min-h-0' : 'aspect-video'} bg-black overflow-hidden`}>
            {/* YT.Player target (owned strictly by imperative DOM manipulation) */}
            <div ref={playerContainerRef} className="w-full h-full" />

            {/* Transparent click-catcher overlay to avoid drift from direct YT iframe clicks */}
            {state.currentVideo && !embedErrorCode && (
              <div
                onClick={handleTogglePlayPause}
                onDoubleClick={handleToggleFullscreen}
                className="absolute inset-0 z-10 cursor-pointer"
                title={isVi ? 'Nhấn để Phát/Tạm dừng · Nhấn đúp để Toàn màn hình' : 'Click to Play/Pause · Double-click Fullscreen'}
              />
            )}

            {/* Empty State Welcome Card */}
            {!state.currentVideo && (
              <div className="absolute inset-0 z-20 flex flex-col items-center justify-center p-5 text-center bg-gradient-to-br from-[#0e0e18] via-[#111322] to-[#090910]">
                <div
                  className="w-14 h-14 rounded-2xl flex items-center justify-center mb-3 border shadow-lg"
                  style={{
                    backgroundColor: `${accentColor}20`,
                    borderColor: `${accentColor}50`,
                    color: accentColor,
                  }}
                >
                  <Tv className="w-7 h-7" />
                </div>
                <h4 className="text-sm sm:text-base font-bold text-white mb-1">
                  {isVi ? 'Xem YouTube cùng nhau (Watch Party)' : 'Watch YouTube Together'}
                </h4>
                <p className="text-[11px] sm:text-xs text-zinc-400 max-w-md mb-4">
                  {isVi
                    ? 'Tìm kiếm video hoặc dán link YouTube ở khung bên cạnh. Mọi người trong phòng thoại đều có quyền chọn, tua và điều khiển phát chung.'
                    : 'Search videos or paste a YouTube link in the panel. Everyone in voice has equal control over playback and the shared queue.'}
                </p>
                <div className="flex flex-wrap items-center justify-center gap-1.5 max-w-md">
                  {QUICK_SUGGESTIONS.map(topic => (
                    <button
                      key={topic}
                      type="button"
                      onClick={() => {
                        setSearchQuery(topic);
                        setIsSidePanelOpen(true);
                        runSearch(topic);
                      }}
                      className="px-2.5 py-1 rounded-full bg-white/10 hover:bg-white/20 border border-white/15 text-[11px] font-mono text-zinc-200 cursor-pointer transition-colors"
                    >
                      + {topic}
                    </button>
                  ))}
                </div>
              </div>
            )}

            {/* Mobile/Web Autoplay Tap Prompt */}
            {state.currentVideo && needsTapToUnmute && (
              <div className="absolute inset-0 z-30 flex items-center justify-center bg-black/60 backdrop-blur-[2px]">
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    setNeedsTapToUnmute(false);
                    setIsLocalMuted(false);
                    applyPlayerVolume();
                    try {
                      const target = getProjectedTime(stateRef.current);
                      ytPlayerRef.current?.seekTo?.(target, true);
                      ytPlayerRef.current?.playVideo?.();
                    } catch {}
                  }}
                  style={{ borderColor: `${accentColor}80`, boxShadow: `0 0 24px ${accentColor}40` }}
                  className="px-4 py-2.5 rounded-full bg-black/90 border text-xs font-mono font-bold text-white flex items-center gap-2 cursor-pointer hover:scale-105 transition-transform"
                >
                  <Volume2 className="w-4 h-4" style={{ color: accentColor }} />
                  <span>{isVi ? 'Chạm để bật tiếng & đồng bộ Watch Party' : 'Tap to unmute & sync Watch Party'}</span>
                </button>
              </div>
            )}

            {/* Embed Error Banner */}
            {state.currentVideo && embedErrorCode !== null && (
              <div className="absolute inset-0 z-30 flex flex-col items-center justify-center p-4 text-center bg-black/90">
                <AlertCircle className="w-9 h-9 text-amber-400 mb-2" />
                <p className="text-xs sm:text-sm font-bold text-white mb-1">
                  {isVi
                    ? `Video này bị chủ kênh tắt quyền nhúng (Lỗi ${embedErrorCode})`
                    : `This video cannot be embedded (Error ${embedErrorCode})`}
                </p>
                <p className="text-[11px] text-zinc-400 mb-3 max-w-sm">
                  {state.currentVideo.title}
                </p>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => {
                      const fallbackTitle = state.currentVideo?.title || '';
                      setSearchQuery(fallbackTitle);
                      setIsSidePanelOpen(true);
                      runSearch(fallbackTitle);
                    }}
                    className="px-3 py-1.5 rounded-lg bg-cyan-500/20 hover:bg-cyan-500/30 border border-cyan-500/40 text-cyan-300 text-xs font-mono font-semibold cursor-pointer"
                  >
                    {isVi ? 'Tìm bản thay thế' : 'Find alternative'}
                  </button>
                  {state.queue.length > 0 && (
                    <button
                      type="button"
                      onClick={handleSkipNext}
                      className="px-3 py-1.5 rounded-lg bg-emerald-500/20 hover:bg-emerald-500/30 border border-emerald-500/40 text-emerald-300 text-xs font-mono font-semibold cursor-pointer"
                    >
                      {isVi ? 'Chuyển video tiếp theo' : 'Skip to next'}
                    </button>
                  )}
                </div>
              </div>
            )}
          </div>

          {/* Synchronized Control Bar */}
          {state.currentVideo && (
            <div className="px-3 py-2 bg-[#0a0a10] border-t border-white/10 space-y-1.5">
              {/* Seek Bar */}
              <div className="flex items-center gap-2">
                <span className="text-[10px] font-mono text-zinc-400 w-10 text-right tabular-nums">
                  {formatDuration(displayedTime)}
                </span>
                <input
                  type="range"
                  min={0}
                  max={Math.max(1, Math.floor(effectiveDuration))}
                  value={Math.min(Math.floor(effectiveDuration) || 1, Math.floor(displayedTime))}
                  onMouseDown={() => setIsSeeking(true)}
                  onTouchStart={() => setIsSeeking(true)}
                  onChange={(e) => {
                    setIsSeeking(true);
                    setSeekPreviewTime(Number(e.target.value));
                  }}
                  onMouseUp={(e) => handleSeekCommit(Number((e.target as HTMLInputElement).value))}
                  onTouchEnd={(e) => handleSeekCommit(Number((e.target as HTMLInputElement).value))}
                  className="flex-1 h-1.5 bg-white/15 rounded-lg appearance-none cursor-pointer"
                  style={{ accentColor }}
                />
                <span className="text-[10px] font-mono text-zinc-400 w-10 tabular-nums">
                  {formatDuration(effectiveDuration)}
                </span>
              </div>

              {/* Action Buttons */}
              <div className="flex items-center justify-between gap-2 flex-wrap">
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={handleTogglePlayPause}
                    className="w-8 h-8 rounded-lg bg-white/10 hover:bg-white/20 text-white flex items-center justify-center cursor-pointer transition-colors"
                    title={state.isPlaying ? (isVi ? 'Tạm dừng cho cả phòng' : 'Pause for room') : (isVi ? 'Phát cho cả phòng' : 'Play for room')}
                  >
                    {state.isPlaying ? <Pause className="w-4 h-4" /> : <Play className="w-4 h-4 fill-current" />}
                  </button>
                  <button
                    type="button"
                    onClick={handleSkipNext}
                    disabled={state.queue.length === 0}
                    className={`w-8 h-8 rounded-lg flex items-center justify-center transition-colors ${
                      state.queue.length > 0
                        ? 'bg-white/10 hover:bg-white/20 text-white cursor-pointer'
                        : 'bg-white/5 text-zinc-600 cursor-not-allowed'
                    }`}
                    title={isVi ? 'Chuyển video tiếp theo trong hàng đợi' : 'Play next queued video'}
                  >
                    <SkipForward className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={handleCycleSpeed}
                    className="px-2 h-8 rounded-lg bg-white/10 hover:bg-white/20 text-zinc-200 text-[11px] font-mono font-bold flex items-center gap-1 cursor-pointer transition-colors"
                    title={isVi ? 'Đổi tốc độ phát đồng bộ' : 'Cycle synced playback speed'}
                  >
                    <Gauge className="w-3.5 h-3.5 text-cyan-400" />
                    <span>{state.playbackRate || 1}x</span>
                  </button>
                </div>

                {/* Right: Local Volume + Fullscreen */}
                <div className="flex items-center gap-2">
                  <div className="flex items-center gap-1.5 bg-white/5 border border-white/10 rounded-lg px-2 py-1">
                    <button
                      type="button"
                      onClick={() => setIsLocalMuted(prev => !prev)}
                      className="text-zinc-300 hover:text-white cursor-pointer"
                      title={isLocalMuted ? (isVi ? 'Bật tiếng riêng' : 'Unmute locally') : (isVi ? 'Tắt tiếng riêng' : 'Mute locally')}
                    >
                      {isLocalMuted || isDeafened || volume <= 0 ? (
                        <VolumeX className="w-3.5 h-3.5 text-red-400" />
                      ) : (
                        <Volume2 className="w-3.5 h-3.5 text-emerald-400" />
                      )}
                    </button>
                    <input
                      type="range"
                      min={0}
                      max={100}
                      value={isDeafened || isLocalMuted ? 0 : volume}
                      onChange={(e) => {
                        const val = Number(e.target.value);
                        setIsLocalMuted(false);
                        setVolume(val);
                        try {
                          localStorage.setItem('spytify_watch_party_volume', String(val));
                        } catch {}
                      }}
                      className="w-16 sm:w-20 h-1 bg-white/20 rounded-lg appearance-none cursor-pointer"
                      style={{ accentColor }}
                      title={isVi ? 'Âm lượng Watch Party (riêng máy bạn)' : 'Watch Party volume (local)'}
                    />
                  </div>
                  <button
                    type="button"
                    onClick={handleToggleFullscreen}
                    className="w-8 h-8 rounded-lg bg-white/10 hover:bg-white/20 text-zinc-200 flex items-center justify-center cursor-pointer transition-colors"
                    title={isFullscreen ? (isVi ? 'Thoát toàn màn hình' : 'Exit Fullscreen') : (isVi ? 'Toàn màn hình' : 'Fullscreen')}
                  >
                    {isFullscreen ? <Minimize2 className="w-4 h-4" /> : <Maximize2 className="w-4 h-4" />}
                  </button>
                </div>
              </div>
            </div>
          )}
        </div>

        {/* Right / Bottom Side Panel: Search + Queue */}
        {isSidePanelOpen && !isFullscreen && (
          <div
            className={`w-full lg:w-80 border-t lg:border-t-0 lg:border-l flex flex-col max-h-[340px] lg:max-h-[460px] ${
              isLight ? 'bg-slate-50 border-slate-200' : 'bg-[#101019] border-white/10'
            }`}
          >
            {/* Tabs */}
            <div className={`grid grid-cols-2 border-b text-[11px] font-mono font-bold ${isLight ? 'border-slate-200' : 'border-white/10'}`}>
              <button
                type="button"
                onClick={() => setSideTab('search')}
                className={`py-2 flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
                  sideTab === 'search'
                    ? 'border-b-2 text-cyan-400 border-cyan-400 bg-cyan-500/10'
                    : isLight ? 'text-slate-600 hover:bg-slate-100' : 'text-zinc-400 hover:bg-white/5'
                }`}
              >
                <Search className="w-3.5 h-3.5" />
                <span>{isVi ? 'Tìm YouTube' : 'Search'}</span>
              </button>
              <button
                type="button"
                onClick={() => setSideTab('queue')}
                className={`py-2 flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
                  sideTab === 'queue'
                    ? 'border-b-2 text-cyan-400 border-cyan-400 bg-cyan-500/10'
                    : isLight ? 'text-slate-600 hover:bg-slate-100' : 'text-zinc-400 hover:bg-white/5'
                }`}
              >
                <ListVideo className="w-3.5 h-3.5" />
                <span>{isVi ? `Hàng đợi (${state.queue.length})` : `Queue (${state.queue.length})`}</span>
              </button>
            </div>

            {sideTab === 'search' ? (
              <div className="flex-1 flex flex-col min-h-0 p-2.5 gap-2">
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    runSearch(searchQuery);
                  }}
                  className="flex items-center gap-1.5"
                >
                  <div className="relative flex-1 min-w-0">
                    <LinkIcon className="w-3.5 h-3.5 text-zinc-500 absolute left-2.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                    <input
                      type="text"
                      value={searchQuery}
                      onChange={(e) => setSearchQuery(e.target.value)}
                      placeholder={isVi ? 'Tìm video hoặc dán link YouTube...' : 'Search or paste YouTube URL...'}
                      className={`w-full pl-8 pr-2.5 py-1.5 rounded-lg border text-xs outline-none ${
                        isLight
                          ? 'bg-white border-slate-300 text-slate-900 focus:border-cyan-500'
                          : 'bg-[#171724] border-white/10 text-white placeholder:text-zinc-500 focus:border-cyan-400'
                      }`}
                    />
                  </div>
                  <button
                    type="submit"
                    disabled={isSearching}
                    className="px-2.5 py-1.5 rounded-lg bg-cyan-500 hover:bg-cyan-400 text-black font-bold text-xs flex items-center justify-center cursor-pointer transition-colors shrink-0 disabled:opacity-60"
                  >
                    {isSearching ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Search className="w-3.5 h-3.5" />}
                  </button>
                </form>

                {searchError && (
                  <p className="text-[11px] text-amber-400 font-mono px-1">{searchError}</p>
                )}

                <div className="flex-1 overflow-y-auto space-y-2 custom-scrollbar pr-0.5">
                  {searchResults.length === 0 && !isSearching && !searchError && (
                    <div className="py-6 text-center space-y-2">
                      <p className={`text-[11px] font-mono ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                        {isVi ? 'Gợi ý nhanh:' : 'Quick picks:'}
                      </p>
                      <div className="flex flex-wrap justify-center gap-1.5">
                        {QUICK_SUGGESTIONS.map(topic => (
                          <button
                            key={topic}
                            type="button"
                            onClick={() => {
                              setSearchQuery(topic);
                              runSearch(topic);
                            }}
                            className={`px-2 py-1 rounded-md border text-[10px] font-mono cursor-pointer transition-colors ${
                              isLight
                                ? 'bg-white border-slate-200 text-slate-700 hover:bg-slate-100'
                                : 'bg-white/5 border-white/10 text-zinc-300 hover:bg-white/10'
                            }`}
                          >
                            {topic}
                          </button>
                        ))}
                      </div>
                    </div>
                  )}

                  {searchResults.map(item => (
                    <div
                      key={item.id}
                      className={`p-2 rounded-xl border flex flex-col gap-1.5 ${
                        isLight ? 'bg-white border-slate-200' : 'bg-[#161623] border-white/10'
                      }`}
                    >
                      <div className="flex items-start gap-2">
                        <img
                          src={item.thumbnail}
                          alt={item.title}
                          className="w-16 h-10 rounded-md object-cover bg-black shrink-0"
                        />
                        <div className="min-w-0 flex-1">
                          <p className="text-[11px] font-bold line-clamp-2 leading-tight">{item.title}</p>
                          <p className={`text-[10px] font-mono truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                            {item.author}
                            {item.durationSecs ? ` · ${formatDuration(item.durationSecs)}` : ''}
                          </p>
                        </div>
                      </div>
                      <div className="flex items-center gap-1.5">
                        <button
                          type="button"
                          onClick={() => handlePlayVideoNow(item)}
                          className="flex-1 py-1 px-2 rounded-md bg-emerald-500/20 hover:bg-emerald-500/30 border border-emerald-500/40 text-emerald-400 text-[10px] font-mono font-bold flex items-center justify-center gap-1 cursor-pointer transition-colors"
                        >
                          <Play className="w-3 h-3 fill-current" />
                          <span>{isVi ? 'Phát ngay' : 'Play Now'}</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => handleAddToQueue(item)}
                          className="py-1 px-2 rounded-md bg-cyan-500/15 hover:bg-cyan-500/25 border border-cyan-500/30 text-cyan-400 text-[10px] font-mono font-bold flex items-center justify-center gap-1 cursor-pointer transition-colors"
                        >
                          <Plus className="w-3 h-3" />
                          <span>{isVi ? '+ Hàng đợi' : '+ Queue'}</span>
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            ) : (
              <div className="flex-1 overflow-y-auto p-2.5 space-y-2 custom-scrollbar">
                {state.currentVideo && (
                  <div className="p-2 rounded-xl border border-emerald-500/35 bg-emerald-500/10">
                    <p className="text-[9px] font-mono font-bold text-emerald-400 uppercase mb-1">
                      {isVi ? 'Đang phát' : 'Now Playing'}
                    </p>
                    <div className="flex items-center gap-2">
                      <img
                        src={state.currentVideo.thumbnail}
                        alt={state.currentVideo.title}
                        className="w-12 h-8 rounded object-cover bg-black shrink-0"
                      />
                      <div className="min-w-0 flex-1">
                        <p className="text-[11px] font-bold truncate">{state.currentVideo.title}</p>
                        <p className="text-[10px] font-mono text-zinc-400 truncate">
                          @{state.currentVideo.addedBy.name}
                        </p>
                      </div>
                    </div>
                  </div>
                )}

                {state.queue.length === 0 ? (
                  <div className="py-8 text-center">
                    <p className={`text-[11px] font-mono ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                      {isVi ? 'Hàng đợi đang trống. Tìm video để thêm vào!' : 'Queue is empty. Search to add videos!'}
                    </p>
                  </div>
                ) : (
                  state.queue.map((qItem, idx) => (
                    <div
                      key={qItem.id}
                      className={`p-2 rounded-xl border flex items-center gap-2 group ${
                        isLight ? 'bg-white border-slate-200' : 'bg-[#161623] border-white/10'
                      }`}
                    >
                      <span className="text-[10px] font-mono font-bold text-zinc-500 w-4 text-center shrink-0">
                        {idx + 1}
                      </span>
                      <img
                        src={qItem.thumbnail}
                        alt={qItem.title}
                        onClick={() => handlePlayVideoNow(qItem, qItem.id)}
                        className="w-12 h-8 rounded object-cover bg-black shrink-0 cursor-pointer"
                        title={isVi ? 'Bấm để phát ngay' : 'Click to play now'}
                      />
                      <div
                        onClick={() => handlePlayVideoNow(qItem, qItem.id)}
                        className="min-w-0 flex-1 cursor-pointer"
                      >
                        <p className="text-[11px] font-bold truncate">{qItem.title}</p>
                        <p className={`text-[10px] font-mono truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                          {isVi ? 'Thêm bởi' : 'Added by'} @{qItem.addedBy.name}
                        </p>
                      </div>
                      <button
                        type="button"
                        onClick={() => handleRemoveFromQueue(qItem.id)}
                        className="p-1 rounded hover:bg-red-500/20 text-zinc-400 hover:text-red-400 cursor-pointer transition-colors shrink-0"
                        title={isVi ? 'Xóa khỏi hàng đợi' : 'Remove from queue'}
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  ))
                )}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
};
