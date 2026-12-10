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
  LayoutGrid,
  X,
  Loader2,
  AlertCircle,
  Link as LinkIcon,
  Gauge,
  Subtitles,
  Check,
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
  host?: {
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
  onMinimizeToGrid?: () => void;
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
  onMinimizeToGrid,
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

  const [containerWidth, setContainerWidth] = useState<number>(() =>
    typeof window !== 'undefined' && window.innerWidth >= 1200 ? 960 : 720
  );
  const hasAutoInitPanelRef = useRef(false);
  const [isSidePanelOpen, setIsSidePanelOpen] = useState(false);
  const [sideTab, setSideTab] = useState<'search' | 'queue'>('search');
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

  const [captionsEnabled, setCaptionsEnabled] = useState<boolean>(false);
  const [captionLang, setCaptionLang] = useState<string>('');
  const [captionTracks, setCaptionTracks] = useState<Array<{ languageCode: string; displayName: string }>>([]);
  const [showCaptionsMenu, setShowCaptionsMenu] = useState<boolean>(false);
  const captionsEnabledRef = useRef<boolean>(false);
  captionsEnabledRef.current = captionsEnabled;
  const captionLangRef = useRef<string>('');
  captionLangRef.current = captionLang;
  const captionsMenuRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!showCaptionsMenu) return;
    const onOutsideClick = (e: MouseEvent) => {
      if (captionsMenuRef.current && !captionsMenuRef.current.contains(e.target as Node)) {
        setShowCaptionsMenu(false);
      }
    };
    document.addEventListener('mousedown', onOutsideClick);
    return () => document.removeEventListener('mousedown', onOutsideClick);
  }, [showCaptionsMenu]);

  const refreshCaptionTracks = useCallback((playerOverride?: any) => {
    const p = playerOverride || ytPlayerRef.current;
    if (!p) return;
    try {
      const list = p.getOption?.('captions', 'tracklist');
      if (Array.isArray(list)) {
        const mapped: Array<{ languageCode: string; displayName: string }> = [];
        const seen = new Set<string>();
        for (const item of list) {
          const code = item?.languageCode;
          if (!code || seen.has(code)) continue;
          seen.add(code);
          mapped.push({
            languageCode: code,
            displayName: item.displayName || item.name || code.toUpperCase(),
          });
        }
        setCaptionTracks(mapped);
      }
    } catch {}
  }, []);

  const applyCaptionsPreference = useCallback(
    (enabled: boolean, langCode?: string) => {
      setCaptionsEnabled(enabled);
      captionsEnabledRef.current = enabled;
      const targetLang = enabled ? (langCode || captionLangRef.current || (isVi ? 'vi' : 'en')) : '';
      setCaptionLang(targetLang);
      captionLangRef.current = targetLang;
      const p = ytPlayerRef.current;
      if (!p || !playerReadyRef.current) return;
      try {
        if (!enabled) {
          p.setOption?.('captions', 'track', {});
          p.unloadModule?.('captions');
        } else {
          p.loadModule?.('captions');
          p.setOption?.('captions', 'track', targetLang ? { languageCode: targetLang } : {});
          window.setTimeout(() => {
            refreshCaptionTracks(p);
            try {
              if (captionsEnabledRef.current && targetLang) {
                p.setOption?.('captions', 'track', { languageCode: targetLang });
              }
            } catch {}
          }, 350);
        }
      } catch {}
    },
    [isVi, refreshCaptionTracks]
  );

  // Observe wrapper width so video never clips horizontally
  useEffect(() => {
    const el = stageWrapperRef.current;
    if (!el) return;
    const measure = () => {
      const w = el.clientWidth || 0;
      if (w > 0) {
        setContainerWidth(w);
        if (!hasAutoInitPanelRef.current) {
          hasAutoInitPanelRef.current = true;
          if (w >= 920) setIsSidePanelOpen(true);
        }
      }
    };
    measure();
    if (typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver(() => measure());
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const isDockedLayout = containerWidth >= 920 && !isFullscreen;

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
          if (!isLocalMutedRef.current && !isDeafenedRef.current && volumeRef.current > 0) {
            p.unMute?.();
            p.setVolume?.(Math.round(volumeRef.current));
          }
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
      if (!isDockedLayout) {
        setIsSidePanelOpen(false);
      }
      emitNextState({
        isOpen: true,
        currentVideo: item,
        queue: nextQueue,
        isPlaying: true,
        playbackTime: 0,
        playbackRate: cur.playbackRate || 1,
      });
    },
    [emitNextState, isDockedLayout]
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
      setCaptionTracks([]);
      return;
    }

    let cancelled = false;
    let pollTimer: number | null = null;
    let autoplayCheckTimer: number | null = null;
    setEmbedErrorCode(null);
    setNeedsTapToUnmute(false);
    setCaptionTracks([]);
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
          cc_load_policy: 0,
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
            const iframeEl = container.querySelector('iframe');
            if (iframeEl) {
              iframeEl.setAttribute('allow', 'autoplay; encrypted-media; fullscreen; picture-in-picture');
              iframeEl.setAttribute('playsinline', '1');
            }
            applyPlayerVolume(p);
            try {
              if (captionsEnabledRef.current) {
                p.loadModule?.('captions');
                const targetLang = captionLangRef.current || (isVi ? 'vi' : 'en');
                p.setOption?.('captions', 'track', { languageCode: targetLang });
                refreshCaptionTracks(p);
              } else {
                p.setOption?.('captions', 'track', {});
                p.unloadModule?.('captions');
              }
            } catch {}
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
                const blocked = st !== 1 && st !== 3;
                const forcedMuted =
                  typeof p.isMuted === 'function' &&
                  p.isMuted() &&
                  !isLocalMutedRef.current &&
                  !isDeafenedRef.current &&
                  volumeRef.current > 0;
                if (blocked || forcedMuted) {
                  setNeedsTapToUnmute(true);
                }
              } catch {}
            }, 1200);
          },
          onStateChange: (ev: any) => {
            if (cancelled) return;
            const code = ev?.data;
            if (code === 1) {
              const p = ev.target;
              const forcedMuted =
                typeof p?.isMuted === 'function' &&
                p.isMuted() &&
                !isLocalMutedRef.current &&
                !isDeafenedRef.current &&
                volumeRef.current > 0;
              setNeedsTapToUnmute(forcedMuted);
              setEmbedErrorCode(null);
              const dur = p?.getDuration?.();
              if (typeof dur === 'number' && dur > 0) setLocalDuration(dur);
              try {
                if (captionsEnabledRef.current) {
                  p.loadModule?.('captions');
                  const targetLang = captionLangRef.current || (isVi ? 'vi' : 'en');
                  p.setOption?.('captions', 'track', { languageCode: targetLang });
                  refreshCaptionTracks(p);
                } else {
                  p.setOption?.('captions', 'track', {});
                  p.unloadModule?.('captions');
                }
              } catch {}
            } else if (code === 0) {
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
      const mountedIframe = container.querySelector('iframe');
      if (mountedIframe) {
        mountedIframe.setAttribute('allow', 'autoplay; encrypted-media; fullscreen; picture-in-picture');
        mountedIframe.setAttribute('playsinline', '1');
      }
      return true;
    };

    if (!mountPlayer()) {
      if (
        typeof document !== 'undefined' &&
        !(window as any).YT?.Player &&
        !document.querySelector('script[src="https://www.youtube.com/iframe_api"]')
      ) {
        const script = document.createElement('script');
        script.src = 'https://www.youtube.com/iframe_api';
        script.async = true;
        document.head.appendChild(script);
      }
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
      try {
        setNeedsTapToUnmute(false);
        if (!isLocalMutedRef.current && !isDeafenedRef.current) {
          ytPlayerRef.current.unMute?.();
          ytPlayerRef.current.setVolume?.(Math.round(Math.max(volumeRef.current, 10)));
        }
        ytPlayerRef.current.playVideo?.();
      } catch {}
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

  const runSearch = async (queryText: string, autoPlayDirectUrl = false) => {
    const q = queryText.trim();
    if (!q) return;
    setIsSearching(true);
    setSearchError(null);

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
        if (autoPlayDirectUrl && !stateRef.current.currentVideo) {
          handlePlayVideoNow(item);
        } else {
          setSideTab('search');
          setIsSidePanelOpen(true);
        }
        return;
      }

      setSideTab('search');
      setIsSidePanelOpen(true);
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
  const progressPct = effectiveDuration > 0 ? Math.min(100, Math.max(0, (displayedTime / effectiveDuration) * 100)) : 0;

  return (
    <div
      ref={stageWrapperRef}
      className={`spyjam-font w-full h-full min-h-0 flex flex-col rounded-none sm:rounded-xl border-x-0 sm:border-x border-y overflow-hidden shadow-2xl transition-colors ${
        isLight
          ? 'bg-white border-slate-200 text-slate-900'
          : 'bg-[#0a0a0d] border-white/[0.08] text-white'
      } ${isFullscreen ? 'rounded-none border-0 h-screen' : ''}`}
    >
      {/* Minimal 44px Header */}
      <div
        className={`h-11 shrink-0 px-3.5 border-b flex items-center justify-between gap-3 ${
          isLight ? 'bg-slate-50 border-slate-200' : 'bg-[#111115] border-white/[0.08]'
        }`}
      >
        <div className="flex items-center gap-2.5 min-w-0 flex-1">
          <div className="flex items-center gap-1.5 shrink-0">
            <span className="w-2 h-2 rounded-full bg-red-500" />
            <Tv className={`w-3.5 h-3.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`} />
            <span className={`text-xs font-semibold tracking-tight ${isLight ? 'text-slate-900' : 'text-zinc-100'}`}>
              Watch Party
            </span>
          </div>
          {state.currentVideo && (
            <>
              <span className={isLight ? 'text-slate-300' : 'text-zinc-700'}>/</span>
              <span className={`text-xs font-medium truncate ${isLight ? 'text-slate-700' : 'text-zinc-200'}`}>
                {state.currentVideo.title}
              </span>
              <span className={`text-[11px] shrink-0 hidden sm:inline ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                · Host @{(state.host || state.updatedBy).name}
              </span>
            </>
          )}
        </div>

        <div className="flex items-center gap-1.5 shrink-0">
          <button
            type="button"
            onClick={() => setIsSidePanelOpen(prev => !prev)}
            className={`h-7 px-2.5 rounded-lg border text-xs font-medium flex items-center gap-1.5 cursor-pointer transition-colors ${
              isSidePanelOpen
                ? isLight
                  ? 'bg-slate-900 border-slate-900 text-white'
                  : 'bg-white/[0.12] border-white/20 text-white'
                : isLight
                ? 'bg-white border-slate-200 text-slate-700 hover:bg-slate-100'
                : 'bg-white/[0.04] border-white/[0.08] text-zinc-300 hover:bg-white/[0.09] hover:text-white'
            }`}
            title={isVi ? 'Tìm kiếm & Hàng đợi' : 'Search & Queue'}
          >
            <ListVideo className="w-3.5 h-3.5" />
            <span className="hidden sm:inline">{isVi ? 'Tìm & Hàng đợi' : 'Queue'}</span>
            {state.queue.length > 0 && (
              <span
                className={`px-1.5 py-0.2 rounded text-[10px] font-semibold tabular-nums ${
                  isLight ? 'bg-slate-200 text-slate-800' : 'bg-white/15 text-zinc-200'
                }`}
              >
                {state.queue.length}
              </span>
            )}
          </button>

          {onMinimizeToGrid && (
            <button
              type="button"
              onClick={() => {
                if (isFullscreen) {
                  try {
                    document.exitFullscreen?.().catch(() => {});
                  } catch {}
                  setIsFullscreen(false);
                }
                onMinimizeToGrid();
              }}
              className={`h-7 px-2 rounded-lg border text-xs font-medium flex items-center gap-1 cursor-pointer transition-colors ${
                isLight
                  ? 'bg-white border-slate-200 text-slate-600 hover:bg-slate-100'
                  : 'bg-white/[0.04] border-white/[0.08] text-zinc-300 hover:text-white hover:bg-white/[0.09]'
              }`}
              title={isVi ? 'Thu nhỏ về lưới phòng thoại' : 'Minimize to grid'}
            >
              <LayoutGrid className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">{isVi ? 'Thu nhỏ' : 'Minimize'}</span>
            </button>
          )}

          <button
            type="button"
            onClick={handleToggleFullscreen}
            className={`w-7 h-7 rounded-lg border flex items-center justify-center cursor-pointer transition-colors ${
              isLight
                ? 'bg-white border-slate-200 text-slate-600 hover:bg-slate-100'
                : 'bg-white/[0.04] border-white/[0.08] text-zinc-400 hover:text-white hover:bg-white/[0.09]'
            }`}
            title={isFullscreen ? (isVi ? 'Thoát toàn màn hình' : 'Exit Fullscreen') : (isVi ? 'Toàn màn hình' : 'Fullscreen')}
          >
            {isFullscreen ? <Minimize2 className="w-3.5 h-3.5" /> : <Maximize2 className="w-3.5 h-3.5" />}
          </button>

          <button
            type="button"
            onClick={onClose}
            className={`w-7 h-7 rounded-lg border flex items-center justify-center cursor-pointer transition-colors ${
              isLight
                ? 'bg-white border-slate-200 text-slate-500 hover:bg-red-50 hover:text-red-600 hover:border-red-200'
                : 'bg-white/[0.04] border-white/[0.08] text-zinc-400 hover:bg-red-500/15 hover:text-red-400 hover:border-red-500/30'
            }`}
            title={isVi ? 'Đóng Watch Party cho cả phòng' : 'Close Watch Party'}
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      {/* Main Body */}
      <div className="flex-1 min-h-0 flex flex-col sm:flex-row relative overflow-hidden">
        {/* Video Column */}
        <div className="w-full sm:flex-1 sm:min-w-0 sm:min-h-0 flex flex-col bg-black shrink-0 sm:shrink">
          {/* Cinema Canvas */}
          <div className={`w-full ${!state.currentVideo ? 'min-h-[200px] sm:min-h-0' : 'aspect-video'} sm:aspect-auto sm:flex-1 sm:min-h-[120px] relative bg-black overflow-hidden shrink-0 sm:shrink`}>
            {/* YT.Player target */}
            <div ref={playerContainerRef} className="absolute inset-0 w-full h-full" />

            {/* Transparent click overlay + subtle paused indicator */}
            {state.currentVideo && !embedErrorCode && (
              <div
                onClick={handleTogglePlayPause}
                onDoubleClick={handleToggleFullscreen}
                className="absolute inset-0 z-10 cursor-pointer flex items-center justify-center group"
                title={isVi ? 'Nhấn để Phát/Tạm dừng · Nhấn đúp để Toàn màn hình' : 'Click to Play/Pause · Double-click Fullscreen'}
              >
                {!state.isPlaying && !needsTapToUnmute && (
                  <div className="w-14 h-14 rounded-full bg-black/70 backdrop-blur-md border border-white/15 flex items-center justify-center text-white shadow-xl group-hover:scale-105 transition-transform">
                    <Play className="w-6 h-6 fill-current ml-0.5" />
                  </div>
                )}
              </div>
            )}

            {/* Empty State with Built-in Centered Search/URL Input */}
            {!state.currentVideo && (
              <div className="absolute inset-0 z-20 flex flex-col items-center justify-center p-5 text-center bg-[#0c0c10]">
                <div className="w-12 h-12 rounded-xl bg-white/[0.05] border border-white/10 flex items-center justify-center mb-3 text-zinc-200">
                  <Tv className="w-6 h-6" />
                </div>
                <h4 className="text-sm sm:text-base font-semibold text-white mb-1">
                  {isVi ? 'Xem YouTube cùng nhau' : 'Watch YouTube Together'}
                </h4>
                <p className="text-xs text-zinc-400 max-w-md mb-4">
                  {isVi
                    ? 'Tìm video hoặc dán link YouTube bên dưới. Mọi người trong phòng đều có quyền phát, tua và thêm vào hàng đợi.'
                    : 'Search videos or paste a YouTube link below. Everyone in voice shares full playback control.'}
                </p>

                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    runSearch(searchQuery, true);
                  }}
                  className="w-full max-w-md flex items-center gap-2 mb-3.5"
                >
                  <div className="relative flex-1 min-w-0">
                    <LinkIcon className="w-3.5 h-3.5 text-zinc-500 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                    <input
                      type="text"
                      value={searchQuery}
                      onChange={(e) => setSearchQuery(e.target.value)}
                      placeholder={isVi ? 'Nhập tên video hoặc dán link YouTube...' : 'Search video or paste YouTube URL...'}
                      className="w-full pl-9 pr-3 py-2 rounded-lg bg-[#16161d] border border-white/10 focus:border-white/30 text-xs text-white placeholder:text-zinc-500 outline-none transition-colors"
                    />
                  </div>
                  <button
                    type="submit"
                    disabled={isSearching}
                    className="h-9 px-3.5 rounded-lg bg-white hover:bg-zinc-200 text-black font-semibold text-xs flex items-center justify-center gap-1.5 cursor-pointer transition-colors shrink-0 disabled:opacity-60"
                  >
                    {isSearching ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Search className="w-3.5 h-3.5" />}
                    <span>{isVi ? 'Tìm' : 'Find'}</span>
                  </button>
                </form>

                <div className="flex flex-wrap items-center justify-center gap-1.5 max-w-md">
                  {QUICK_SUGGESTIONS.map(topic => (
                    <button
                      key={topic}
                      type="button"
                      onClick={() => {
                        setSearchQuery(topic);
                        runSearch(topic);
                      }}
                      className="px-2.5 py-1 rounded-md bg-white/[0.04] hover:bg-white/[0.1] border border-white/[0.08] text-[11px] font-medium text-zinc-300 cursor-pointer transition-colors"
                    >
                      {topic}
                    </button>
                  ))}
                </div>
              </div>
            )}

            {/* Mobile/Web Autoplay Audio Unlock Prompt */}
            {state.currentVideo && needsTapToUnmute && (
              <div className="absolute inset-x-0 bottom-3 z-30 flex justify-center px-3 pointer-events-none">
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    setNeedsTapToUnmute(false);
                    setIsLocalMuted(false);
                    const nextVol = Math.max(volumeRef.current, 80);
                    if (volumeRef.current <= 0) setVolume(nextVol);
                    try {
                      const p = ytPlayerRef.current;
                      if (p) {
                        p.unMute?.();
                        p.setVolume?.(Math.round(nextVol));
                        const target = getProjectedTime(stateRef.current);
                        if (target > 1) p.seekTo?.(target, true);
                        p.playVideo?.();
                      }
                    } catch {}
                  }}
                  className="pointer-events-auto px-4 py-2 rounded-full bg-white hover:bg-zinc-200 text-black text-xs font-semibold flex items-center gap-2 shadow-2xl cursor-pointer transition-transform hover:scale-[1.02]"
                >
                  <Volume2 className="w-4 h-4" />
                  <span>{isVi ? 'Bấm để bật tiếng Watch Party' : 'Tap to unmute Watch Party'}</span>
                </button>
              </div>
            )}

            {/* Embed Error Banner */}
            {state.currentVideo && embedErrorCode !== null && (
              <div className="absolute inset-0 z-30 flex flex-col items-center justify-center p-4 text-center bg-black/92">
                <AlertCircle className="w-8 h-8 text-amber-400 mb-2" />
                <p className="text-xs sm:text-sm font-semibold text-white mb-1">
                  {isVi
                    ? `Video này bị chủ kênh tắt quyền nhúng (Lỗi ${embedErrorCode})`
                    : `This video cannot be embedded (Error ${embedErrorCode})`}
                </p>
                <p className="text-xs text-zinc-400 mb-3 max-w-sm truncate">
                  {state.currentVideo.title}
                </p>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => {
                      const fallbackTitle = state.currentVideo?.title || '';
                      setSearchQuery(fallbackTitle);
                      runSearch(fallbackTitle);
                    }}
                    className="px-3 py-1.5 rounded-lg bg-white hover:bg-zinc-200 text-black text-xs font-semibold cursor-pointer transition-colors"
                  >
                    {isVi ? 'Tìm bản thay thế' : 'Find alternative'}
                  </button>
                  {state.queue.length > 0 && (
                    <button
                      type="button"
                      onClick={handleSkipNext}
                      className="px-3 py-1.5 rounded-lg bg-white/10 hover:bg-white/20 border border-white/15 text-white text-xs font-semibold cursor-pointer transition-colors"
                    >
                      {isVi ? 'Video tiếp theo' : 'Skip next'}
                    </button>
                  )}
                </div>
              </div>
            )}
          </div>

          {/* Pinned Bottom Transport Bar */}
          {state.currentVideo && (
            <div className="shrink-0 bg-[#111115] border-t border-white/[0.08] px-3.5 py-2 select-none">
              {/* Custom Seek Track */}
              <div className="relative h-4 flex items-center group mb-1">
                <div className="w-full h-1 bg-white/15 rounded-full overflow-hidden group-hover:h-1.5 transition-all">
                  <div
                    className="h-full rounded-full"
                    style={{ width: `${progressPct}%`, backgroundColor: accentColor }}
                  />
                </div>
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
                  className="absolute inset-0 w-full h-full opacity-0 cursor-pointer"
                />
              </div>

              {/* Action Row */}
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-2 min-w-0">
                  <button
                    type="button"
                    onClick={handleTogglePlayPause}
                    className="w-8 h-8 rounded-lg bg-white hover:bg-zinc-200 text-black flex items-center justify-center cursor-pointer transition-colors shrink-0"
                    title={state.isPlaying ? (isVi ? 'Tạm dừng' : 'Pause') : (isVi ? 'Phát' : 'Play')}
                  >
                    {state.isPlaying ? <Pause className="w-4 h-4 fill-current" /> : <Play className="w-4 h-4 fill-current ml-0.5" />}
                  </button>
                  <button
                    type="button"
                    onClick={handleSkipNext}
                    disabled={state.queue.length === 0}
                    className={`w-8 h-8 rounded-lg flex items-center justify-center transition-colors shrink-0 ${
                      state.queue.length > 0
                        ? 'bg-white/[0.07] hover:bg-white/[0.14] text-white cursor-pointer'
                        : 'bg-white/[0.03] text-zinc-600 cursor-not-allowed'
                    }`}
                    title={isVi ? 'Video tiếp theo' : 'Next video'}
                  >
                    <SkipForward className="w-4 h-4" />
                  </button>
                  <span className="text-xs font-medium text-zinc-300 tabular-nums whitespace-nowrap ml-1">
                    {formatDuration(displayedTime)} <span className="text-zinc-600">/</span> {formatDuration(effectiveDuration)}
                  </span>
                </div>

                <div className="flex items-center gap-1.5 shrink-0">
                  <div className="relative" ref={captionsMenuRef}>
                    <button
                      type="button"
                      onClick={() => {
                        const nextOpen = !showCaptionsMenu;
                        setShowCaptionsMenu(nextOpen);
                        if (nextOpen) refreshCaptionTracks();
                      }}
                      className={`px-2 h-8 rounded-lg border text-xs font-medium flex items-center gap-1 cursor-pointer transition-colors ${
                        captionsEnabled
                          ? 'bg-white text-black border-white'
                          : 'bg-white/[0.05] hover:bg-white/[0.12] border-white/[0.06] text-zinc-300 hover:text-white'
                      }`}
                      title={isVi ? 'Phụ đề (CC)' : 'Subtitles (CC)'}
                    >
                      <Subtitles className="w-3.5 h-3.5" />
                      <span className="hidden sm:inline">{captionsEnabled && captionLang ? captionLang.toUpperCase() : 'CC'}</span>
                    </button>

                    {showCaptionsMenu && (
                      <div className="absolute bottom-full right-0 mb-2 w-48 rounded-xl bg-[#141418] border border-white/[0.1] shadow-2xl p-1.5 z-40">
                        <div className="px-2.5 py-1 text-[11px] font-semibold text-zinc-400 border-b border-white/[0.06] mb-1">
                          {isVi ? 'Phụ đề (CC)' : 'Subtitles (CC)'}
                        </div>
                        <button
                          type="button"
                          onClick={() => {
                            applyCaptionsPreference(false, '');
                            setShowCaptionsMenu(false);
                          }}
                          className={`w-full px-2.5 py-1.5 rounded-lg text-xs flex items-center justify-between cursor-pointer transition-colors ${
                            !captionsEnabled
                              ? 'bg-white/[0.1] text-white font-semibold'
                              : 'text-zinc-300 hover:bg-white/[0.06] hover:text-white'
                          }`}
                        >
                          <span>{isVi ? 'Tắt phụ đề' : 'Off'}</span>
                          {!captionsEnabled && <Check className="w-3.5 h-3.5" />}
                        </button>
                        {(captionTracks.length > 0
                          ? captionTracks
                          : [
                              { languageCode: 'vi', displayName: 'Tiếng Việt' },
                              { languageCode: 'en', displayName: 'English' },
                              { languageCode: 'ja', displayName: '日本語' },
                              { languageCode: 'ko', displayName: '한국어' },
                            ]
                        ).map(track => {
                          const isSelected = captionsEnabled && captionLang === track.languageCode;
                          return (
                            <button
                              key={track.languageCode}
                              type="button"
                              onClick={() => {
                                applyCaptionsPreference(true, track.languageCode);
                                setShowCaptionsMenu(false);
                              }}
                              className={`w-full px-2.5 py-1.5 rounded-lg text-xs flex items-center justify-between cursor-pointer transition-colors text-left ${
                                isSelected
                                  ? 'bg-white/[0.1] text-white font-semibold'
                                  : 'text-zinc-300 hover:bg-white/[0.06] hover:text-white'
                              }`}
                            >
                              <span className="truncate">{track.displayName}</span>
                              {isSelected && <Check className="w-3.5 h-3.5 shrink-0" />}
                            </button>
                          );
                        })}
                      </div>
                    )}
                  </div>

                  <button
                    type="button"
                    onClick={handleCycleSpeed}
                    className="px-2 h-8 rounded-lg bg-white/[0.05] hover:bg-white/[0.12] border border-white/[0.06] text-zinc-200 text-xs font-medium flex items-center gap-1 cursor-pointer transition-colors tabular-nums"
                    title={isVi ? 'Tốc độ phát' : 'Playback speed'}
                  >
                    <Gauge className="w-3.5 h-3.5 text-zinc-400" />
                    <span>{state.playbackRate || 1}x</span>
                  </button>

                  <div className="flex items-center gap-1.5 bg-white/[0.05] border border-white/[0.06] rounded-lg px-2 h-8">
                    <button
                      type="button"
                      onClick={() => setIsLocalMuted(prev => !prev)}
                      className="text-zinc-300 hover:text-white cursor-pointer"
                      title={isLocalMuted ? (isVi ? 'Bật tiếng riêng' : 'Unmute locally') : (isVi ? 'Tắt tiếng riêng' : 'Mute locally')}
                    >
                      {isLocalMuted || isDeafened || volume <= 0 ? (
                        <VolumeX className="w-3.5 h-3.5 text-red-400" />
                      ) : (
                        <Volume2 className="w-3.5 h-3.5 text-zinc-200" />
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
                      className="w-14 sm:w-20 h-1 bg-white/20 rounded-lg appearance-none cursor-pointer"
                      style={{ accentColor }}
                      title={isVi ? 'Âm lượng riêng máy bạn' : 'Local volume'}
                    />
                  </div>
                </div>
              </div>
            </div>
          )}
        </div>

        {/* Search & Queue Side Panel: Docked when wide, Stacked on Phone (<640px), Slide-Over Drawer on Tablet */}
        {isSidePanelOpen && (
          <div
            className={
              isDockedLayout
                ? `w-[320px] shrink-0 border-l flex flex-col min-h-0 ${
                    isLight ? 'bg-slate-50 border-slate-200' : 'bg-[#111115] border-white/[0.08]'
                  }`
                : `w-full sm:w-[340px] min-h-[280px] flex-1 sm:flex-none sm:absolute sm:inset-y-0 sm:right-0 z-30 border-t sm:border-t-0 sm:border-l flex flex-col sm:min-h-0 backdrop-blur-xl shadow-2xl ${
                    isLight ? 'bg-white/95 border-slate-200' : 'bg-[#111115]/95 border-white/[0.1]'
                  }`
            }
          >
            {/* Segmented Control + Drawer Close */}
            <div className={`p-2 border-b flex items-center gap-2 shrink-0 ${isLight ? 'border-slate-200' : 'border-white/[0.08]'}`}>
              <div className={`flex-1 p-0.5 rounded-lg grid grid-cols-2 gap-1 ${isLight ? 'bg-slate-200/70' : 'bg-white/[0.05]'}`}>
                <button
                  type="button"
                  onClick={() => setSideTab('search')}
                  className={`py-1.5 rounded-md text-xs font-medium flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
                    sideTab === 'search'
                      ? isLight
                        ? 'bg-white text-slate-900 shadow-sm'
                        : 'bg-white/[0.12] text-white'
                      : isLight
                      ? 'text-slate-600 hover:text-slate-900'
                      : 'text-zinc-400 hover:text-zinc-200'
                  }`}
                >
                  <Search className="w-3.5 h-3.5" />
                  <span>{isVi ? 'Tìm kiếm' : 'Search'}</span>
                </button>
                <button
                  type="button"
                  onClick={() => setSideTab('queue')}
                  className={`py-1.5 rounded-md text-xs font-medium flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
                    sideTab === 'queue'
                      ? isLight
                        ? 'bg-white text-slate-900 shadow-sm'
                        : 'bg-white/[0.12] text-white'
                      : isLight
                      ? 'text-slate-600 hover:text-slate-900'
                      : 'text-zinc-400 hover:text-zinc-200'
                  }`}
                >
                  <ListVideo className="w-3.5 h-3.5" />
                  <span>{isVi ? `Hàng đợi (${state.queue.length})` : `Queue (${state.queue.length})`}</span>
                </button>
              </div>
              {!isDockedLayout && (
                <button
                  type="button"
                  onClick={() => setIsSidePanelOpen(false)}
                  className={`w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer transition-colors ${
                    isLight ? 'hover:bg-slate-200 text-slate-600' : 'hover:bg-white/10 text-zinc-400 hover:text-white'
                  }`}
                  title={isVi ? 'Đóng bảng tìm kiếm' : 'Close panel'}
                >
                  <X className="w-4 h-4" />
                </button>
              )}
            </div>

            {sideTab === 'search' ? (
              <div className="flex-1 flex flex-col min-h-0 p-2.5 gap-2">
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    runSearch(searchQuery);
                  }}
                  className="flex items-center gap-1.5 shrink-0"
                >
                  <div className="relative flex-1 min-w-0">
                    <LinkIcon className="w-3.5 h-3.5 text-zinc-500 absolute left-2.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                    <input
                      type="text"
                      value={searchQuery}
                      onChange={(e) => setSearchQuery(e.target.value)}
                      placeholder={isVi ? 'Tìm hoặc dán link YouTube...' : 'Search or paste YouTube URL...'}
                      className={`w-full pl-8 pr-2.5 py-1.5 rounded-lg border text-xs outline-none transition-colors ${
                        isLight
                          ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                          : 'bg-white/[0.05] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/25'
                      }`}
                    />
                  </div>
                  <button
                    type="submit"
                    disabled={isSearching}
                    className={`w-8 h-8 rounded-lg flex items-center justify-center cursor-pointer transition-colors shrink-0 disabled:opacity-60 ${
                      isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-black'
                    }`}
                  >
                    {isSearching ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Search className="w-3.5 h-3.5" />}
                  </button>
                </form>

                {searchError && (
                  <p className="text-xs text-amber-400 px-1 shrink-0">{searchError}</p>
                )}

                <div className="flex-1 overflow-y-auto space-y-1.5 custom-scrollbar pr-0.5">
                  {searchResults.length === 0 && !isSearching && !searchError && (
                    <div className="py-6 text-center space-y-2.5">
                      <p className={`text-xs ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                        {isVi ? 'Gợi ý tìm kiếm nhanh:' : 'Quick picks:'}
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
                            className={`px-2.5 py-1 rounded-md border text-xs font-medium cursor-pointer transition-colors ${
                              isLight
                                ? 'bg-white border-slate-200 text-slate-700 hover:bg-slate-100'
                                : 'bg-white/[0.04] border-white/[0.08] text-zinc-300 hover:bg-white/[0.1]'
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
                      className={`p-1.5 rounded-lg flex items-center gap-2.5 transition-colors ${
                        isLight ? 'hover:bg-slate-200/70' : 'hover:bg-white/[0.05]'
                      }`}
                    >
                      <div className="relative w-24 aspect-video rounded-md overflow-hidden bg-zinc-900 shrink-0">
                        <img
                          src={item.thumbnail}
                          alt={item.title}
                          className="w-full h-full object-cover"
                        />
                        {item.durationSecs ? (
                          <span className="absolute bottom-1 right-1 px-1 py-0.2 rounded bg-black/80 text-[10px] font-medium text-white tabular-nums leading-tight">
                            {formatDuration(item.durationSecs)}
                          </span>
                        ) : null}
                      </div>
                      <div className="min-w-0 flex-1">
                        <p className={`text-xs font-medium line-clamp-2 leading-snug ${isLight ? 'text-slate-900' : 'text-zinc-100'}`}>
                          {item.title}
                        </p>
                        <p className={`text-[11px] truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                          {item.author}
                        </p>
                      </div>
                      <div className="flex flex-col gap-1 shrink-0">
                        <button
                          type="button"
                          onClick={() => handlePlayVideoNow(item)}
                          className={`w-7 h-7 rounded-md flex items-center justify-center cursor-pointer transition-colors ${
                            isLight ? 'bg-slate-900 hover:bg-slate-700 text-white' : 'bg-white hover:bg-zinc-200 text-black'
                          }`}
                          title={isVi ? 'Phát ngay' : 'Play now'}
                        >
                          <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                        </button>
                        <button
                          type="button"
                          onClick={() => handleAddToQueue(item)}
                          className={`w-7 h-7 rounded-md flex items-center justify-center cursor-pointer transition-colors ${
                            isLight
                              ? 'bg-slate-200 hover:bg-slate-300 text-slate-800'
                              : 'bg-white/[0.08] hover:bg-white/[0.16] text-zinc-200'
                          }`}
                          title={isVi ? 'Thêm vào hàng đợi' : 'Add to queue'}
                        >
                          <Plus className="w-3.5 h-3.5" />
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            ) : (
              <div className="flex-1 overflow-y-auto p-2.5 space-y-2 custom-scrollbar">
                {state.currentVideo && (
                  <div
                    className={`p-2 rounded-lg border ${
                      isLight ? 'bg-white border-slate-200' : 'bg-white/[0.05] border-white/[0.1]'
                    }`}
                  >
                    <p className="text-[10px] font-semibold uppercase tracking-wider mb-1.5" style={{ color: accentColor }}>
                      {isVi ? 'Đang phát' : 'Now Playing'}
                    </p>
                    <div className="flex items-center gap-2.5">
                      <img
                        src={state.currentVideo.thumbnail}
                        alt={state.currentVideo.title}
                        className="w-16 aspect-video rounded object-cover bg-black shrink-0"
                      />
                      <div className="min-w-0 flex-1">
                        <p className="text-xs font-medium truncate">{state.currentVideo.title}</p>
                        <p className={`text-[11px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                          @{state.currentVideo.addedBy.name}
                        </p>
                      </div>
                    </div>
                  </div>
                )}

                {state.queue.length === 0 ? (
                  <div className="py-10 text-center">
                    <p className={`text-xs ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                      {isVi ? 'Hàng đợi đang trống.' : 'Queue is empty.'}
                    </p>
                  </div>
                ) : (
                  state.queue.map((qItem, idx) => (
                    <div
                      key={qItem.id}
                      className={`p-1.5 rounded-lg flex items-center gap-2 group transition-colors ${
                        isLight ? 'hover:bg-slate-200/70' : 'hover:bg-white/[0.05]'
                      }`}
                    >
                      <span className="text-[11px] font-medium text-zinc-500 w-4 text-center tabular-nums shrink-0">
                        {idx + 1}
                      </span>
                      <img
                        src={qItem.thumbnail}
                        alt={qItem.title}
                        onClick={() => handlePlayVideoNow(qItem, qItem.id)}
                        className="w-16 aspect-video rounded object-cover bg-black shrink-0 cursor-pointer"
                        title={isVi ? 'Bấm để phát ngay' : 'Click to play now'}
                      />
                      <div
                        onClick={() => handlePlayVideoNow(qItem, qItem.id)}
                        className="min-w-0 flex-1 cursor-pointer"
                      >
                        <p className="text-xs font-medium truncate">{qItem.title}</p>
                        <p className={`text-[11px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                          @{qItem.addedBy.name}
                        </p>
                      </div>
                      <button
                        type="button"
                        onClick={() => handleRemoveFromQueue(qItem.id)}
                        className="p-1.5 rounded-md opacity-70 group-hover:opacity-100 hover:bg-red-500/15 text-zinc-400 hover:text-red-400 cursor-pointer transition-all shrink-0"
                        title={isVi ? 'Xóa khỏi hàng đợi' : 'Remove'}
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
