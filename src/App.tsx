import React, { useState, useEffect, useRef, useCallback, useMemo, Suspense, lazy, startTransition } from 'react';
import { scoreRelatedTracksNative } from './services/relatedTrackScoring';
import { createPortal } from 'react-dom';
import { invoke, convertFileSrc } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { open } from '@tauri-apps/plugin-dialog';
import { Sidebar } from './components/Sidebar';
import { PlayerBar } from './components/PlayerBar';
import { AudioVisualizer } from './components/AudioVisualizer';
import { HomeTrendingView } from './components/HomeTrendingView';
import type { LibraryAlbumViewKey } from './components/LibraryAlbumView';
import { MiniPlayerWidget } from './components/MiniPlayerWidget';
import { StandaloneMiniPlayer } from './components/StandaloneMiniPlayer';
import { DesktopMiniBar } from './components/DesktopMiniBar';
import { CustomTitleBar } from './components/CustomTitleBar';
import { ErrorBoundary } from './components/ErrorBoundary';
import { VideoGestureOverlay } from './components/VideoGestureOverlay';
import { startIncomingRingtone, stopIncomingRingtone } from './utils/ringtone';
import { getPerformanceMode, setPerformanceMode } from './utils/performanceMode';
import { getPlaybackClock, setPlaybackClock, subscribePlaybackClock } from './state/playbackClock';
import { isTrackLiveBroadcast } from './utils/liveTrack';
import {
  MAX_CUSTOM_SLEEP_MINUTES,
  SLEEP_TIMER_END_OF_ALBUM,
  SLEEP_TIMER_END_OF_TRACK,
  formatSleepDurationLabel,
  shouldStopAtEndOfAlbum,
} from './utils/sleepTimer';
import {
  IncomingVoiceInviteItem,
  getVoiceInviteKey,
  isDmVoiceInvite,
  pruneExpiredVoiceInvites,
  removeVoiceInviteFromQueue,
  upsertVoiceInviteQueue,
} from './utils/voiceInviteQueue';
import {
  loadEqualizerState,
  attachAudioElementToEqualizer,
  ensureAudioContextRunning,
  resumeAudioContextIfCreated,
  suspendAudioContextIfIdle,
  applyEqualizerStateToGraph,
  getOrCreateMasterAudioStream,
  setVocalCutEnabled,
  setAudioReverbMix,
} from './services/equalizer';
import { livekitSetPreferredScreenFps, livekitSetRemoteVideoReceivingEnabled } from './services/livekitLazy';
import {
  clearSpytifyApiToken,
  ensureSpytifyApiTokenLoaded,
  getStoredSpytifyApiToken,
  isSpytifyApiTokenValid,
  mintSpytifyApiSession,
} from './services/apiAuth';
import { loadQuickLoginProfiles } from './services/quickLoginVault';
import {
  syncDiscordRpcPresence,
  clearDiscordRpcPresence,
  isDiscordRpcEnabled,
} from './services/discordRpc';
import {
  ListenTogetherPayload,
  parseListenTogetherDeepLink,
  sanitizeHttpsImageUrl,
  sanitizeListenTrackId,
} from './utils/listenTogether';
import {
  ListenTogetherSnapshot,
  broadcastHostListenState,
  getOrCreateListenRoomId,
  joinListenRoom,
  leaveListenRoom,
  serializeListenTrack,
  startHostingListenRoom,
  stopHostingListenRoom,
} from './services/listenTogether';
import { spytifyConnect, ConnectCommand, ConnectPlaybackState } from './services/spytifyConnect';
import { SplashScreen, SpyJamLoadingScreen } from './components/SplashScreen';
import { ChristmasOverlay } from './components/ChristmasOverlay';
import { resolveThemedPresetAvatar } from './utils/spyAvatars';
import { loadLocalHdBannerRecord, saveLocalHdBanner, shouldUseLocalHdBanner } from './utils/localBannerStore';

const SpyJamReadySignal: React.FC<{ onReady: () => void; onUnmount?: () => void }> = ({ onReady, onUnmount }) => {
  useEffect(() => {
    onReady();
    return () => {
      onUnmount?.();
    };
  }, [onReady, onUnmount]);
  return null;
};

// Minimum time the Spy Jam loading screen stays visible when entering the view,
// and a safety cap in case initial community data never arrives.
const SPYJAM_MIN_LOADING_MS = 1500;
const SPYJAM_MAX_LOADING_MS = 10000;
import { checkGitHubUpdate, checkStartupUpdatePolicy, evaluateUpdatePolicy, isStartupUpdateNotifyEnabled, UpdateInfo, CURRENT_VERSION, compareSemver } from './services/updater';

const loadCommunityViewModule = () => import('./components/CommunityView');
const CommunityView = lazy(() => loadCommunityViewModule().then(m => ({ default: m.CommunityView })));
import type { MiniSpyJamSession, MiniSpyJamActions } from './components/CommunityView';
const SearchView = lazy(() => import('./components/SearchView').then(m => ({ default: m.SearchView })));
const LibraryAlbumView = lazy(() => import('./components/LibraryAlbumView').then(m => ({ default: m.LibraryAlbumView })));
const ProfileView = lazy(() => import('./components/ProfileView').then(m => ({ default: m.ProfileView })));
const AiMixView = lazy(() => import('./components/AiMixView').then(m => ({ default: m.AiMixView })));
const AlbumsView = lazy(() => import('./components/AlbumsView').then(m => ({ default: m.AlbumsView })));
const MusicCatalogView = lazy(() => import('./components/MusicCatalogView').then(m => ({ default: m.MusicCatalogView })));
const AddToAlbumModal = lazy(() => import('./components/AddToAlbumModal').then(m => ({ default: m.AddToAlbumModal })));
const CreateAlbumFromSelectionModal = lazy(() => import('./components/CreateAlbumFromSelectionModal').then(m => ({ default: m.CreateAlbumFromSelectionModal })));
const DownloadOptionsModal = lazy(() => import('./components/DownloadOptionsModal').then(m => ({ default: m.DownloadOptionsModal })));
import type { PendingDownloadTarget } from './components/DownloadOptionsModal';
import {
  DownloadFormatMode,
  DownloadVideoQuality,
  canTrackDownloadVideo,
  getDownloadVideoMaxHeight,
  getTrackLocalDownloadState,
} from './utils/downloadOptions';
const EqualizerModal = lazy(() => import('./components/EqualizerModal').then(m => ({ default: m.EqualizerModal })));
const SpytifyRemoteModal = lazy(() => import('./components/SpytifyRemoteModal').then(m => ({ default: m.SpytifyRemoteModal })));
const KaraokeModal = lazy(() => import('./components/KaraokeModal').then(m => ({ default: m.KaraokeModal })));
const QueueModal = lazy(() => import('./components/QueueModal').then(m => ({ default: m.QueueModal })));
const UpdateModal = lazy(() => import('./components/UpdateModal').then(m => ({ default: m.UpdateModal })));
const WhatsNewModal = lazy(() => import('./components/WhatsNewModal').then(m => ({ default: m.WhatsNewModal })));
const AuthModal = lazy(() => import('./components/AuthModal').then(m => ({ default: m.AuthModal })));
const ConnectModal = lazy(() => import('./components/ConnectModal').then(m => ({ default: m.ConnectModal })));
import {
  OnboardingTour,
  ONBOARDING_COMPLETED_KEY,
  ONBOARDING_AUTO_SHOW_KEY,
  ONBOARDING_SEEN_VERSION_KEY,
} from './components/OnboardingTour';
import {
  cloudSyncPull,
  cloudSyncPush,
  deleteCloudAlbum,
  getDeletedAlbumIds,
  recordDeletedAlbumId,
  mergeCloudAlbumsWithLocal,
  isSupabaseConfigured,
  cloudRegisterUser,
  getSupabaseClient,
  cloudLoginOrLinkGoogleUser,
  cloudGetAccountSecurityStatus,
  cloudLinkGoogleToExistingUser,
  extractGoogleAvatarFromSessionUser,
  isRealPasswordHash,
} from './services/supabase';
import { ensureOfficialCommunityServerForUser } from './services/officialCommunityServer';
import {
  CatalogArtist,
  CatalogTrack,
  catalogTrackToTrack,
  fetchCatalogDetailed,
  getCatalogStreamUrl,
  getCatalogVideoUrl,
  invalidateCatalogCache,
} from './services/catalog';
import { isAdminUser } from './services/adminAuth';
import { cloudGetAccountPauseStatus, cloudSetAccountPaused } from './services/accountLifecycle';
import {
  cloudFetchReadState,
  findAdvancedReadTargets,
  loadLocalReadState,
  mergeReadStates,
  saveLocalReadState,
} from './services/readStateSync';
import { isValidUsername, isValidDisplayName, hasValidEmail } from './utils/authValidation';
import {
  hasOAuthCallbackParams,
  getOAuthCallbackError,
  getCleanUrlAfterOAuth,
  isGoogleOAuthSessionUser,
  WEB_OAUTH_PENDING_KEY,
  WEB_OAUTH_RETURN_PATH_KEY,
  PENDING_LINK_GOOGLE_UID_KEY,
  PENDING_GOOGLE_AVATAR_UID_KEY,
  PASSWORD_RESET_OTP_ACTIVE_KEY,
} from './utils/oauthRedirect';
import { openWebsite } from './services/website';
import { deduplicateTracks, deduplicateTracksPreferLocal, optimizeThumbnailUrl, handleImageError, sanitizeTrackTitle, getContrastTextColor, getReadableAccentColor, formatCleanNotificationText, toPerceptualVolume, toPerceptualPlayerPercent, isLikelyMusicTrack, isLongFormMusicTrack, hasMusicSignal, isSameArtistName, adjustVolumeByKey, isLocalVideoCandidate } from './utils/trackUtils';
import { computeEffectiveCrossfadeSecs, selectCrossfadeCandidate } from './utils/crossfade';
import {
  shouldIgnoreYouTubePauseEvent,
  shouldAcceptYouTubeInfoTime,
  canConfirmYouTubeVideoFromTime,
  shouldRemountYouTubeIframe,
  shouldUseSeekToZeroForYouTubeRepeat,
} from './utils/playbackTransition';
import {
  applyManualPlayerBarToggle,
  applySpyJamViewTransition,
  loadSpyJamAutoMinimizePreference,
  saveSpyJamAutoMinimizePreference,
} from './utils/spyJamPlayerBarPolicy';
import {
  filterPlayedTracksByOnlineSource,
  isOnlineStreamSource,
  loadPlayedOnlineTracks,
  markPlayedOnlineTrackDownloaded,
  recordPlayedOnlineTrack,
  savePlayedOnlineTracks,
} from './utils/playedOnlineLibrary';
import { cleanTrackMetadata, getCachedUnblockedVideoId, setCachedUnblockedVideoId, evictUnblockedAudioCache, resolveUnblockedAudioVideoId, cleanQueryTerm } from './services/sevenCloudsResolver';
import { Track, PlaybackStatus, SearchResult, ViewType, User, UserAlbum, RecommendationResult, ArtistMix, SharedAlbumEmbed } from './types';
import { Disc, Tv, X, ArrowUpRight, LogIn, Sun, Moon, Music, Play, Pause, SkipBack, SkipForward, Globe, Languages, ChevronDown, ChevronUp, EyeOff, Sparkles, PanelLeftClose, PanelLeftOpen, Search, Layers, AudioLines, Menu, User as UserIcon, Headphones, Mic, MicOff, VolumeX, PhoneOff, MessageCircle, GripHorizontal, Loader2, Maximize, Maximize2, Minimize2, Pencil, HelpCircle, Subtitles } from 'lucide-react';
import { SpyJamIcon, SpytifyBrandLogo, ModernHomeIcon } from './components/Icons';
import { VoiceInviteDeck } from './components/VoiceInviteDeck';
import { LanguageCode, SUPPORTED_LANGUAGES, getTranslation, normalizeLanguageCode, pickLang } from './locales/i18n';
import { getLanguageAiSeeds, getLanguageAiPopupLabel } from './services/smartDjLanguageSeeds';
import { getPlatformQuickTags, OnlinePlatformKey, PlatformQuickTag } from './utils/platformQuickTags';
import { initRemoteConfigSync, RemoteBroadcastNotification } from './services/remoteConfigListener';
import { getOfflineAudioBlobUrl } from './services/tauriWebShim';
import spytifyLogo from './assets/spytify-logo.png';

// Tạm thời chỉ giữ lại chế độ Spy Jam (Discord-style) trên bản Web; Desktop Tauri vẫn giữ đầy đủ Spytify Music
const WEB_SPY_JAM_ONLY_MODE = true;

const LOCAL_AUDIO_EXTENSIONS = ['m4a', 'mp4', 'mp3', 'flac', 'wav', 'ogg', 'aac', 'opus', 'wma', 'webm'];

function normalizeFolderPathKey(p: string): string {
  const clean = p.trim().replace(/\//g, '\\');
  if (/^[a-zA-Z]:\\?$/.test(clean)) {
    return `${clean[0].toLowerCase()}:\\`;
  }
  return clean.replace(/\\+$/, '').toLowerCase();
}

function loadSavedLocalFolders(): string[] {
  const result: string[] = [];
  const seen = new Set<string>();
  const push = (raw?: string | null) => {
    if (!raw || typeof raw !== 'string') return;
    const trimmed = raw.trim();
    if (!trimmed) return;
    const key = normalizeFolderPathKey(trimmed);
    if (seen.has(key)) return;
    seen.add(key);
    result.push(trimmed);
  };
  try {
    const rawList = localStorage.getItem('spytify_local_folders');
    if (rawList) {
      const parsed = JSON.parse(rawList);
      if (Array.isArray(parsed)) {
        for (const item of parsed) push(item);
      }
    }
    push(localStorage.getItem('spytify_local_folder'));
  } catch {}
  return result;
}

function addSavedLocalFolder(folder: string): string[] {
  const existing = loadSavedLocalFolders();
  const key = normalizeFolderPathKey(folder);
  const updated = existing.some((f) => normalizeFolderPathKey(f) === key)
    ? existing
    : [folder.trim(), ...existing];
  try {
    localStorage.setItem('spytify_local_folders', JSON.stringify(updated));
    localStorage.setItem('spytify_local_folder', updated[0] || '');
  } catch {}
  return updated;
}

function loadSavedLocalFiles(): string[] {
  try {
    const raw = localStorage.getItem('spytify_local_files');
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed)
      ? parsed.filter((item): item is string => typeof item === 'string' && item.trim().length > 0)
      : [];
  } catch {
    return [];
  }
}

function addSavedLocalFiles(files: string[]): string[] {
  const result: string[] = [];
  const seen = new Set<string>();
  for (const item of [...files, ...loadSavedLocalFiles()]) {
    const trimmed = item.trim();
    if (!trimmed) continue;
    const key = normalizeFolderPathKey(trimmed);
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(trimmed);
  }
  try {
    localStorage.setItem('spytify_local_files', JSON.stringify(result));
  } catch {}
  return result;
}

function pruneRedundantSubfolders(folders: string[]): string[] {
  const entries = folders
    .map((raw) => ({ raw: raw.trim(), key: normalizeFolderPathKey(raw) }))
    .filter((e) => e.raw.length > 0)
    .sort((a, b) => a.key.length - b.key.length);

  const kept: Array<{ raw: string; key: string }> = [];
  for (const entry of entries) {
    const coveredByParent = kept.some((parent) => {
      if (entry.key === parent.key) return true;
      const prefix = parent.key.endsWith('\\') ? parent.key : `${parent.key}\\`;
      return entry.key.startsWith(prefix);
    });
    if (!coveredByParent) {
      kept.push(entry);
    }
  }
  return kept.map((k) => k.raw);
}

function createSilentKeepAliveWavUri(): string {
  const sampleRate = 8000;
  const numSamples = 8000;
  const buffer = new ArrayBuffer(44 + numSamples);
  const view = new DataView(buffer);
  const writeStr = (offset: number, s: string) => {
    for (let i = 0; i < s.length; i++) view.setUint8(offset + i, s.charCodeAt(i));
  };
  writeStr(0, 'RIFF');
  view.setUint32(4, 36 + numSamples, true);
  writeStr(8, 'WAVE');
  writeStr(12, 'fmt ');
  view.setUint32(16, 16, true);
  view.setUint16(20, 1, true);
  view.setUint16(22, 1, true);
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, sampleRate, true);
  view.setUint16(32, 1, true);
  view.setUint16(34, 8, true);
  writeStr(36, 'data');
  view.setUint32(40, numSamples, true);
  new Uint8Array(buffer, 44).fill(128);
  let binary = '';
  const bytes = new Uint8Array(buffer);
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return `data:audio/wav;base64,${btoa(binary)}`;
}

export default function App() {
  const isMini = typeof window !== 'undefined' && (
    Boolean((window as any).__IS_MINI_PLAYER__) ||
    window.location.hash === '#mini' ||
    window.location.search.includes('mini') ||
    Boolean((window as any).__TAURI_INTERNALS__?.metadata?.currentWindow?.label === 'mini')
  );

  if (isMini) {
    return <StandaloneMiniPlayer />;
  }
  const [tracks, setTracks] = useState<Track[]>([]);
  const [playedOnlineTracks, setPlayedOnlineTracks] = useState<Track[]>(() => loadPlayedOnlineTracks());
  const playedOnlineTracksRef = useRef<Track[]>(playedOnlineTracks);
  playedOnlineTracksRef.current = playedOnlineTracks;
  const [currentTrack, setCurrentTrack] = useState<Track | null>(null);
  const [isPlaying, setIsPlaying] = useState(false);
  const [screenShareFps, setScreenShareFps] = useState<30 | 60>(() => {
    try {
      const saved = localStorage.getItem('spytify_screenshare_fps');
      const val = saved === '30' ? 30 : 60;

      return val;
    } catch {
      return 60;
    }
  });
  const handleUpdateScreenShareFps = (fps: 30 | 60) => {
    setScreenShareFps(fps);
    livekitSetPreferredScreenFps(fps);
    try {
      localStorage.setItem('spytify_screenshare_fps', String(fps));
    } catch {}
  };
  const lastCommittedTimeRef = useRef<number>(-1);
  const isKaraokeModalOpenRef = useRef<boolean>(false);
  const commitDisplayTime = useCallback((nextSecs: number, force = false) => {
    const safeSecs = Number.isFinite(nextSecs) && nextSecs >= 0 ? nextSecs : 0;
    if (force) {
      lastCommittedTimeRef.current = safeSecs;
      setPlaybackClock(safeSecs);
      return;
    }
    const prev = lastCommittedTimeRef.current;
    if (isKaraokeModalOpenRef.current) {
      if (prev < 0 || Math.abs(safeSecs - prev) >= 0.25) {
        lastCommittedTimeRef.current = safeSecs;
        setPlaybackClock(safeSecs);
      }
      return;
    }
    if (prev < 0 || Math.floor(safeSecs) !== Math.floor(prev)) {
      lastCommittedTimeRef.current = safeSecs;
      // Low-priority update: scrolling/typing stays responsive while the
      // clock re-render happens in the background.
      setPlaybackClock(safeSecs);
    }
  }, []);
  const [duration, setDuration] = useState(0);
  const [volume, setVolume] = useState<number>(() => {
    try {
      const saved = localStorage.getItem('spytify_volume');
      return saved !== null ? parseFloat(saved) : 0.8;
    } catch {
      return 0.8;
    }
  });
  const volumeRef = useRef<number>(volume);
  useEffect(() => {
    volumeRef.current = volume;
    try {
      localStorage.setItem('spytify_volume', String(volume));
    } catch {}
  }, [volume]);
  const isWebSpyJamOnly =
    WEB_SPY_JAM_ONLY_MODE &&
    !(
      typeof window !== 'undefined' &&
      Boolean((window as any).__TAURI_INTERNALS__) &&
      !Boolean((window as any).__TAURI_WEB_SHIM__)
    );

  const [currentView, setCurrentView] = useState<ViewType>(isWebSpyJamOnly ? 'community' : 'library');
  const [selectedAlbumId, setSelectedAlbumId] = useState<string | null>(null);
  const mainViewScrollRef = useRef<HTMLDivElement | null>(null);
  const viewScrollTopsRef = useRef<Record<string, number>>({});
  const activeScrollKey = currentView === 'albums' ? `albums:${selectedAlbumId || 'grid'}` : currentView;

  useEffect(() => {
    if (currentView === 'community') return;
    const savedTop = viewScrollTopsRef.current[activeScrollKey] ?? 0;
    let raf2 = 0;
    const raf1 = window.requestAnimationFrame(() => {
      if (mainViewScrollRef.current) {
        mainViewScrollRef.current.scrollTop = savedTop;
      }
      raf2 = window.requestAnimationFrame(() => {
        if (mainViewScrollRef.current) {
          mainViewScrollRef.current.scrollTop = savedTop;
        }
      });
    });
    return () => {
      window.cancelAnimationFrame(raf1);
      if (raf2) window.cancelAnimationFrame(raf2);
    };
  }, [activeScrollKey, currentView]);
  const [hasMountedCommunity, setHasMountedCommunity] = useState<boolean>(
    () => isWebSpyJamOnly || false
  );
  const [showSpyJamSplash, setShowSpyJamSplash] = useState<boolean>(false);
  const [isSpyJamSplashFading, setIsSpyJamSplashFading] = useState<boolean>(false);
  const [isSpyJamSplashReady, setIsSpyJamSplashReady] = useState<boolean>(false);
  const prevMountedCommunityRef = useRef<boolean>(hasMountedCommunity);
  const isSpyJamMountedReadyRef = useRef<boolean>(false);
  const spyJamSplashStartedAtRef = useRef<number>(0);
  const spyJamSplashTimersRef = useRef<{ fade?: ReturnType<typeof setTimeout>; hide?: ReturnType<typeof setTimeout> }>({});

  const clearSpyJamSplashTimers = useCallback(() => {
    if (spyJamSplashTimersRef.current.fade) clearTimeout(spyJamSplashTimersRef.current.fade);
    if (spyJamSplashTimersRef.current.hide) clearTimeout(spyJamSplashTimersRef.current.hide);
    spyJamSplashTimersRef.current = {};
  }, []);

  const scheduleSpyJamSplashDismiss = useCallback((fadeDelayMs = 60, hideDelayMs = 200) => {
    clearSpyJamSplashTimers();
    setIsSpyJamSplashReady(true);
    spyJamSplashTimersRef.current.fade = setTimeout(() => {
      setIsSpyJamSplashFading(true);
    }, fadeDelayMs);
    spyJamSplashTimersRef.current.hide = setTimeout(() => {
      setShowSpyJamSplash(false);
      setIsSpyJamSplashFading(false);
      setIsSpyJamSplashReady(false);
    }, hideDelayMs);
  }, [clearSpyJamSplashTimers]);

  const handleSpyJamReady = useCallback(() => {
    isSpyJamMountedReadyRef.current = true;
  }, []);

  // CommunityView signals this once its initial sync (server config, channel
  // messages, members) settled. The loading screen stays up until then, with a
  // minimum display time so it never flashes.
  const handleSpyJamDataReady = useCallback(() => {
    const startedAt = spyJamSplashStartedAtRef.current || Date.now();
    const remainingMs = Math.max(0, SPYJAM_MIN_LOADING_MS - (Date.now() - startedAt));
    scheduleSpyJamSplashDismiss(remainingMs, remainingMs + 200);
  }, [scheduleSpyJamSplashDismiss]);

  const handleSpyJamUnmount = useCallback(() => {
    isSpyJamMountedReadyRef.current = false;
  }, []);

  // Preload CommunityView JS chunk in background after boot (no React mount, no network/Supabase connections)
  useEffect(() => {
    const preloadCommunity = () => {
      if (typeof document !== 'undefined' && document.visibilityState === 'hidden') return;
      loadCommunityViewModule().catch(() => {});
    };
    const idleWindow = window as unknown as { requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number };
    const t = window.setTimeout(() => {
      if (typeof idleWindow.requestIdleCallback === 'function') {
        idleWindow.requestIdleCallback(preloadCommunity, { timeout: 4000 });
      } else {
        preloadCommunity();
      }
    }, 8000);
    return () => clearTimeout(t);
  }, []);

  useEffect(() => {
    const prev = prevMountedCommunityRef.current;
    prevMountedCommunityRef.current = hasMountedCommunity;
    if (!prev && hasMountedCommunity) {
      spyJamSplashStartedAtRef.current = Date.now();
      setIsSpyJamSplashFading(false);
      setIsSpyJamSplashReady(false);
      setShowSpyJamSplash(true);
      clearSpyJamSplashTimers();
      // Safety fallback so the loading screen can never hang indefinitely.
      spyJamSplashTimersRef.current.hide = setTimeout(() => {
        setShowSpyJamSplash(false);
        setIsSpyJamSplashFading(false);
        setIsSpyJamSplashReady(false);
      }, SPYJAM_MAX_LOADING_MS);
    } else if (prev && !hasMountedCommunity) {
      isSpyJamMountedReadyRef.current = false;
      spyJamSplashStartedAtRef.current = 0;
      clearSpyJamSplashTimers();
      setIsSpyJamSplashFading(false);
      setIsSpyJamSplashReady(false);
      setShowSpyJamSplash(false);
    }
  }, [hasMountedCommunity, clearSpyJamSplashTimers, scheduleSpyJamSplashDismiss]);

  useEffect(() => clearSpyJamSplashTimers, [clearSpyJamSplashTimers]);
  const [isCommunityBackgroundBusy, setIsCommunityBackgroundBusy] = useState<boolean>(false);
  const [miniSpyJamSession, setMiniSpyJamSession] = useState<MiniSpyJamSession | null>(null);
  const communityVoiceActionsRef = useRef<MiniSpyJamActions | null>(null);
  const [communityUnreadCount, setCommunityUnreadCount] = useState<number>(0);
  const [bgVoiceInvites, setBgVoiceInvites] = useState<IncomingVoiceInviteItem[]>([]);
  const primaryBgVoiceInvite = bgVoiceInvites[0] ?? null;
  const [pendingAcceptedVoiceInvite, setPendingAcceptedVoiceInvite] = useState<any | null>(null);
  const [externalDismissInviteNonce, setExternalDismissInviteNonce] = useState<number>(0);
  const [externalDismissInviteKey, setExternalDismissInviteKey] = useState<string | undefined>(undefined);
  const [bgSocialToast, setBgSocialToast] = useState<{
    title: string;
    body: string;
    avatar?: string | null;
  } | null>(null);
  const bgSocialChannelRef = useRef<any>(null);
  const bgSocialToastTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const handleCommunityBackgroundActivityChange = useCallback((busy: boolean) => {
    setIsCommunityBackgroundBusy(busy);
  }, []);
  useEffect(() => {
    if (currentView === 'community' || isWebSpyJamOnly) {
      if (!hasMountedCommunity) setHasMountedCommunity(true);
      setBgSocialToast(null);
      return;
    }
    if (hasMountedCommunity && !isCommunityBackgroundBusy) {
      // Sau 60 giây rời khỏi Spy Jam và không có cuộc gọi thoại, tự động giải phóng RAM (listener nền vẫn giữ thông báo)
      const unmountTimer = setTimeout(() => {
        setHasMountedCommunity(false);
        setCommunityServerColor(null);
      }, 60_000);
      return () => clearTimeout(unmountTimer);
    }
  }, [currentView, isWebSpyJamOnly, hasMountedCommunity, isCommunityBackgroundBusy]);
  const [viewHistory, setViewHistory] = useState<ViewType[]>([isWebSpyJamOnly ? 'community' : 'library']);
  const [viewHistoryIndex, setViewHistoryIndex] = useState<number>(0);
  const [topSearchQuery, setTopSearchQuery] = useState<string>('');

  useEffect(() => {
    if (isWebSpyJamOnly) {
      document.title = 'Spy Jam';
      if (currentView !== 'community') {
        setCurrentView('community');
      }
    }
  }, [isWebSpyJamOnly, currentView]);

  const handleNavigateView = useCallback((nextView: ViewType) => {
    if (isWebSpyJamOnly) {
      setCurrentView('community');
      return;
    }
    setCurrentView(nextView);
    setViewHistory(prev => {
      const sliced = prev.slice(0, viewHistoryIndex + 1);
      if (sliced[sliced.length - 1] === nextView) return sliced;
      return [...sliced, nextView];
    });
    setViewHistoryIndex(prev => prev + 1);
  }, [viewHistoryIndex, isWebSpyJamOnly]);

  const canGoBack = viewHistoryIndex > 0;
  const canGoForward = viewHistoryIndex < viewHistory.length - 1;

  const handleGoBack = useCallback(() => {
    if (isWebSpyJamOnly) return;
    if (viewHistoryIndex > 0) {
      const prevIdx = viewHistoryIndex - 1;
      setViewHistoryIndex(prevIdx);
      setCurrentView(viewHistory[prevIdx]);
    }
  }, [viewHistoryIndex, viewHistory, isWebSpyJamOnly]);

  const handleGoForward = useCallback(() => {
    if (isWebSpyJamOnly) return;
    if (viewHistoryIndex < viewHistory.length - 1) {
      const nextIdx = viewHistoryIndex + 1;
      setViewHistoryIndex(nextIdx);
      setCurrentView(viewHistory[nextIdx]);
    }
  }, [viewHistoryIndex, viewHistory, isWebSpyJamOnly]);

  const handleTopSearchChange = useCallback((q: string) => {
    setTopSearchQuery(q);
    if (currentView !== 'search') {
      handleNavigateView('search');
    }
  }, [currentView, handleNavigateView]);
  const [currentUser, setCurrentUser] = useState<User | null>(null);
  const [spytifyCatalogTracks, setSpytifyCatalogTracks] = useState<CatalogTrack[]>([]);
  const [spytifyCatalogArtists, setSpytifyCatalogArtists] = useState<CatalogArtist[]>([]);
  const [pendingCatalogArtistId, setPendingCatalogArtistId] = useState<string | null>(null);

  useEffect(() => {
    if (!currentUser) return;
    let cancelled = false;
    (async () => {
      // The token now lives in the DPAPI-encrypted desktop store, so wait for it to load.
      await ensureSpytifyApiTokenLoaded().catch(() => {});
      if (cancelled) return;
      // Skip re-minting while the stored 30-day session token still has > 24h left.
      if (isSpytifyApiTokenValid(getStoredSpytifyApiToken(), 24 * 3600, currentUser.id)) {
        return;
      }
      try {
        const saved = await loadQuickLoginProfiles();
        const match = saved.find(account =>
          account.id === currentUser.id ||
          (currentUser.username &&
            account.username.toLowerCase() === currentUser.username.toLowerCase())
        );
        if (!match) return;
        const password = typeof match.savedPassword === 'string' ? match.savedPassword.trim() : '';
        if (!password || cancelled) return;
        await mintSpytifyApiSession(
          match.username || match.email || currentUser.username || currentUser.email || currentUser.id,
          password
        );
      } catch {}
    })();
    return () => {
      cancelled = true;
    };
  }, [currentUser?.id]);

  useEffect(() => {
    if (!currentUser) {
      setSpytifyCatalogTracks([]);
      setSpytifyCatalogArtists([]);
      return;
    }
    if (currentView !== 'search') return;
    let cancelled = false;
    fetchCatalogDetailed(false)
      .then(result => {
        if (cancelled || !result.data) return;
        const albumCoverById = new Map<string, string>();
        result.data.albums.forEach(album => {
          if (album.cover_url && album.id) albumCoverById.set(album.id, album.cover_url);
        });
        setSpytifyCatalogArtists(result.data.artists);
        setSpytifyCatalogTracks(
          result.data.tracks
            .filter(track => track.status === 'published')
            .map(track =>
              track.cover_url
                ? track
                : {
                    ...track,
                    cover_url:
                      (track.album_id ? albumCoverById.get(track.album_id) : null) ||
                      track.cover_url ||
                      null,
                  }
            )
        );
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [currentUser?.id, currentView]);

  const [isAuthModalOpen, setIsAuthModalOpen] = useState(false);
  const [mustSetupCredentialsUser, setMustSetupCredentialsUser] = useState<User | null>(null);
  const [mustSetupRequirements, setMustSetupRequirements] = useState<{
    needsEmail: boolean;
    needsUsername: boolean;
    needsDisplayName: boolean;
    needsPassword: boolean;
  } | null>(null);
  const [smartDjEnabled, setSmartDjEnabled] = useState(true);
  const [recommendMode, setRecommendMode] = useState<'fresh' | 'mix' | 'off'>(() => {
    return (localStorage.getItem('spytify_recommend_mode') as 'fresh' | 'mix' | 'off') || 'fresh';
  });
  const [repeatMode, setRepeatMode] = useState<'all' | 'one' | 'off'>('all'); // default: auto-play next
  const [isShuffle, setIsShuffle] = useState(false);
  const [showSplash, setShowSplash] = useState(true);
  const [isPlayerBarMinimized, setIsPlayerBarMinimized] = useState(false);
  const isPlayerBarMinimizedRef = useRef(isPlayerBarMinimized);
  isPlayerBarMinimizedRef.current = isPlayerBarMinimized;
  const [isMobileSidebarOpen, setIsMobileSidebarOpen] = useState(false);
  const isIpadDevice = useMemo(() => {
    if (typeof window === 'undefined') return false;
    const ua = navigator.userAgent || '';
    return /iPad/.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }, []);
  const [showIosInstallBanner, setShowIosInstallBanner] = useState<boolean>(() => {
    try {
      if (typeof window === 'undefined' || (window as any).__TAURI_INTERNALS__ && !(window as any).__TAURI_WEB_SHIM__) {
        return false;
      }
      const ua = navigator.userAgent || '';
      const isIos = /iPad|iPhone|iPod/.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
      const isStandalone = (window.navigator as any).standalone === true || window.matchMedia('(display-mode: standalone)').matches;
      return isIos && !isStandalone && !localStorage.getItem('spytify_ios_pwa_dismissed');
    } catch {
      return false;
    }
  });
  const userManuallyMinimizedRef = useRef(false);
  const spyJamAutoMinimizeRef = useRef<boolean>(loadSpyJamAutoMinimizePreference());
  const listenRoomIdRef = useRef<string>(getOrCreateListenRoomId());
  const [listenTogetherGuest, setListenTogetherGuest] = useState<{ roomId: string; hostName: string } | null>(null);
  const [listenTogetherHostGuestCount, setListenTogetherHostGuestCount] = useState<number>(0);
  const listenSeekTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const handleListenTogetherDeepLinkRef = useRef<(rawUrl: string) => void>(() => {});
  const previousViewRef = useRef(currentView);

  // Auto-collapse sidebar & respect Spy Jam PlayerBar auto-minimize preference
  useEffect(() => {
    if (currentView === 'community') {
      setIsSidebarCollapsed(true);
    }
    const nextState = applySpyJamViewTransition(
      {
        isMinimized: isPlayerBarMinimizedRef.current,
        autoMinimizeInSpyJam: spyJamAutoMinimizeRef.current,
        manuallyMinimizedOutsideSpyJam: userManuallyMinimizedRef.current,
      },
      previousViewRef.current,
      currentView
    );
    if (nextState.isMinimized !== isPlayerBarMinimizedRef.current) {
      isPlayerBarMinimizedRef.current = nextState.isMinimized;
      setIsPlayerBarMinimized(nextState.isMinimized);
    }
    previousViewRef.current = currentView;
  }, [currentView]);

  // Download & Offline Music Storage State
  const [downloadFolder, setDownloadFolder] = useState<string>(() => {
    return localStorage.getItem('spytify_download_folder') || '';
  });
  const [localFolder, setLocalFolder] = useState<string>(() => {
    const saved = loadSavedLocalFolders();
    return saved.length > 0 ? saved.join(' • ') : '';
  });
  const [downloadingTrackIds, setDownloadingTrackIds] = useState<Set<string>>(new Set());
  const downloadingTrackIdsRef = useRef<Set<string>>(new Set());
  const [downloadingAlbumId, setDownloadingAlbumId] = useState<string | null>(null);
  const cancelledAlbumIdsRef = useRef<Set<string>>(new Set());
  const [pendingDownloadTarget, setPendingDownloadTarget] = useState<PendingDownloadTarget | null>(null);

  // Software Update & Close-to-Tray State
  const [updateInfo, setUpdateInfo] = useState<UpdateInfo | null>(null);
  const [isUpdateModalOpen, setIsUpdateModalOpen] = useState(false);
  const isUpdateModalOpenRef = useRef(false);
  isUpdateModalOpenRef.current = isUpdateModalOpen;
  const [isMandatoryUpdate, setIsMandatoryUpdate] = useState(false);

  // What's New Notification State (Auto-triggers when updated to a new version right after splash finishes)
  const [isWhatsNewOpen, setIsWhatsNewOpen] = useState(false);

  // Interactive First-Time Onboarding Tour State
  const [isOnboardingOpen, setIsOnboardingOpen] = useState(false);
  const [onboardingInitialStepId, setOnboardingInitialStepId] = useState<string | null>(null);
  const [showOnboardingOnStartup, setShowOnboardingOnStartup] = useState<boolean>(() => {
    try {
      return localStorage.getItem(ONBOARDING_AUTO_SHOW_KEY) !== 'false';
    } catch {
      return false;
    }
  });
  const hasAutoTriggeredOnboardingRef = useRef(false);

  // Audio Equalizer (EQ) State
  const [isEqualizerOpen, setIsEqualizerOpen] = useState(false);
  const [isEqualizerActive, setIsEqualizerActive] = useState(() => loadEqualizerState().enabled);

  // Mobile / Web Background Play Mode (giữ nhạc chạy khi tắt màn hình hoặc ẩn app)
  const [isBackgroundPlayEnabled, setIsBackgroundPlayEnabled] = useState<boolean>(() => {
    try {
      return localStorage.getItem('spytify_bg_play_enabled') !== 'false';
    } catch {
      return true;
    }
  });
  const isBackgroundPlayEnabledRef = useRef<boolean>(isBackgroundPlayEnabled);
  isBackgroundPlayEnabledRef.current = isBackgroundPlayEnabled;
  const userInitiatedPauseRef = useRef<boolean>(false);
  const lastHiddenAtRef = useRef<number>(0);
  const bgKeepAliveAudioRef = useRef<HTMLAudioElement | null>(null);
  // Mobile Full-screen Now Playing Sheet
  const [isMobilePlayerOpen, setIsMobilePlayerOpen] = useState(false);

  // Auto-show What's New dialog cleanly after Splash screen finishes on Desktop Tauri
  // On brand-new installs where the user has never seen the onboarding tour or a previous What's New,
  // skip What's New silently so the interactive OnboardingTour introduces the app cleanly first.
  useEffect(() => {
    if (showSplash) return;
    const isDesktopTauri =
      typeof window !== 'undefined' &&
      Boolean((window as any).__TAURI_INTERNALS__) &&
      !Boolean((window as any).__TAURI_WEB_SHIM__);
    if (!isDesktopTauri) return;
    try {
      const lastSeenVer = localStorage.getItem('spytify_last_seen_whatsnew_ver');
      const hasCompletedTour = localStorage.getItem(ONBOARDING_COMPLETED_KEY) === 'true';
      if (!lastSeenVer && !hasCompletedTour) {
        localStorage.setItem('spytify_last_seen_whatsnew_ver', CURRENT_VERSION);
        return;
      }
      if (lastSeenVer !== CURRENT_VERSION) {
        setIsWhatsNewOpen(true);
      }
    } catch {}
  }, [showSplash]);

  const handleCloseWhatsNew = useCallback(() => {
    setIsWhatsNewOpen(false);
    try {
      localStorage.setItem('spytify_last_seen_whatsnew_ver', CURRENT_VERSION);
    } catch {}
  }, []);

  const handleCloseOnboarding = useCallback(() => {
    setIsOnboardingOpen(false);
    setOnboardingInitialStepId(null);
    try {
      localStorage.setItem(ONBOARDING_SEEN_VERSION_KEY, CURRENT_VERSION);
      localStorage.setItem(ONBOARDING_COMPLETED_KEY, 'true');
      setShowOnboardingOnStartup(localStorage.getItem(ONBOARDING_AUTO_SHOW_KEY) !== 'false');
    } catch {}
  }, []);

  const handleStartOnboarding = useCallback(() => {
    setIsWebProfileSettingsOpen(false);
    setOnboardingInitialStepId(null);
    if (currentView === 'profile' || currentView === 'community') {
      setCurrentView('library');
    }
    setIsOnboardingOpen(true);
  }, [currentView]);

  const handleStartSpyJamOnboarding = useCallback(() => {
    setIsWebProfileSettingsOpen(false);
    setOnboardingInitialStepId('spyjam-rail');
    setCurrentView('community');
    setIsOnboardingOpen(true);
  }, []);

  const handleToggleShowOnboardingOnStartup = useCallback((enabled: boolean) => {
    setShowOnboardingOnStartup(enabled);
    try {
      localStorage.setItem(ONBOARDING_AUTO_SHOW_KEY, enabled ? 'true' : 'false');
      if (enabled) {
        localStorage.removeItem(ONBOARDING_SEEN_VERSION_KEY);
        localStorage.removeItem(ONBOARDING_COMPLETED_KEY);
      } else {
        localStorage.setItem(ONBOARDING_SEEN_VERSION_KEY, CURRENT_VERSION);
        localStorage.setItem(ONBOARDING_COMPLETED_KEY, 'true');
      }
    } catch {}
  }, []);

  // Realtime Remote Config & Broadcast Banner
  const [remoteBroadcast, setRemoteBroadcast] = useState<RemoteBroadcastNotification | null>(null);
  const [isBroadcastDismissed, setIsBroadcastDismissed] = useState(false);

  // Initialize Close to Tray, Background Update Check & Remote Config Sync
  useEffect(() => {
    const isDesktopTauri =
      typeof window !== 'undefined' &&
      Boolean((window as any).__TAURI_INTERNALS__) &&
      !Boolean((window as any).__TAURI_WEB_SHIM__);

    const handleBroadcastEvent = (e: any) => {
      const b = e.detail;
      if (b && b.id) {
        const isDismissed = localStorage.getItem(`spytify_dismissed_broadcast_${b.id}`) === 'true';
        if (isDismissed) {
          setRemoteBroadcast(null);
          return;
        }
      }
      setRemoteBroadcast(b || null);
      setIsBroadcastDismissed(false);
    };
    window.addEventListener('spytify:remote-broadcast', handleBroadcastEvent);
    const savedCloseToTray = localStorage.getItem('spytify_close_to_tray');
    const enabled = savedCloseToTray !== 'false';
    invoke('set_close_to_tray', { enabled }).catch(err => {
      console.warn('Failed to initialize close to tray:', err);
    });

    // Web PWA đồng bộ tự động qua GitHub/Vercel -> không bật cảnh báo cập nhật hay vá lỗi thủ công
    let isCancelled = false;
    let lastUpdateCheckAt = 0;
    const performStartupUpdateCheck = async () => {
      lastUpdateCheckAt = Date.now();
      try {
        const policy = await checkStartupUpdatePolicy(false);
        if (isCancelled || !policy) return;

        if (policy.isMandatory) {
          console.log('[Updater] Mandatory update detected:', policy.info.version);
          setIsMandatoryUpdate(true);
          setUpdateInfo(policy.info);
          setIsUpdateModalOpen(true);
        } else if (policy.hasUpdate && isStartupUpdateNotifyEnabled()) {
          setIsMandatoryUpdate(false);
          setUpdateInfo(policy.info);
          setIsUpdateModalOpen(true);
        }
      } catch (e) {
        console.warn('Startup update policy check failed:', e);
      }
    };

    // Listen to real-time remote config updates from Spytify Dashboard
    const handleRemoteConfigUpdated = (e: any) => {
      if (!isDesktopTauri) return;
      const config = e.detail;
      if (!config || !config.version) return;

      // Same-version hotfixes must be verified against GitHub Release asset timestamps
      // so stale/unrebuilt Dashboard hotfix flags never trigger an infinite update loop.
      if (config.isHotfix && compareSemver(config.version, CURRENT_VERSION) === 0) {
        void performStartupUpdateCheck();
        return;
      }

      const policy = evaluateUpdatePolicy(config, null, { force: false });
      if (!policy) {
        setIsMandatoryUpdate(false);
        return;
      }

      if (!policy.isMandatory && !isStartupUpdateNotifyEnabled()) {
        return;
      }

      console.log(
        '[Updater] Real-time release/hotfix update received from Dashboard:',
        policy.info.version,
        policy.info.isHotfix ? '(Hotfix)' : ''
      );
      setIsMandatoryUpdate(policy.isMandatory);
      setUpdateInfo(policy.info);
      setIsUpdateModalOpen(true);
    };

    let startupRetryTimer: ReturnType<typeof setTimeout> | null = null;
    let periodicUpdateTimer: ReturnType<typeof setInterval> | null = null;

    const triggerThrottledUpdateCheck = () => {
      if (isCancelled || isUpdateModalOpenRef.current) return;
      if (Date.now() - lastUpdateCheckAt < 2 * 60 * 1000) return;
      performStartupUpdateCheck();
    };

    const handleVisibilityUpdateCheck = () => {
      if (document.visibilityState === 'visible') {
        triggerThrottledUpdateCheck();
      }
    };

    if (isDesktopTauri) {
      window.addEventListener('spytify:remote-config-updated', handleRemoteConfigUpdated);
      window.addEventListener('focus', triggerThrottledUpdateCheck);
      document.addEventListener('visibilitychange', handleVisibilityUpdateCheck);
      performStartupUpdateCheck();

      // Single retry 12s after mount in case cold boot DNS/network wasn't ready yet
      startupRetryTimer = setTimeout(() => {
        if (!isCancelled && !isUpdateModalOpenRef.current) {
          performStartupUpdateCheck();
        }
      }, 12_000);

      // Periodic background check every 15 minutes for long-running / minimized-to-tray apps
      periodicUpdateTimer = setInterval(() => {
        if (!isCancelled && !isUpdateModalOpenRef.current) {
          performStartupUpdateCheck();
        }
      }, 15 * 60 * 1000);
    }

    // Initialize remote config sync for announcements/broadcasts
    initRemoteConfigSync();

    return () => {
      isCancelled = true;
      if (startupRetryTimer) clearTimeout(startupRetryTimer);
      if (periodicUpdateTimer) clearInterval(periodicUpdateTimer);
      window.removeEventListener('spytify:remote-broadcast', handleBroadcastEvent);
      window.removeEventListener('spytify:remote-config-updated', handleRemoteConfigUpdated);
      window.removeEventListener('focus', triggerThrottledUpdateCheck);
      document.removeEventListener('visibilitychange', handleVisibilityUpdateCheck);
    };
  }, []);

  const isScanningLocalFoldersRef = useRef(false);
  const lastLocalScanAtRef = useRef(0);

  const runScanSavedLocalFolders = async (options?: { notify?: boolean }) => {
    if (isScanningLocalFoldersRef.current) return;
    isScanningLocalFoldersRef.current = true;
    const t0 = performance.now();
    try {
      let dlFolder = localStorage.getItem('spytify_download_folder') || downloadFolder;
      if (!dlFolder) {
        dlFolder = await invoke<string>('get_default_download_directory');
        if (dlFolder) {
          setDownloadFolder(dlFolder);
          localStorage.setItem('spytify_download_folder', dlFolder);
        }
      }

      let defaultMusicDirs: string[] = [];
      try {
        defaultMusicDirs = await invoke<string[]>('get_default_music_directories');
      } catch {
        defaultMusicDirs = [];
      }

      const savedFolders = loadSavedLocalFolders();
      const rawFolders: string[] = [
        ...savedFolders,
        ...(dlFolder && dlFolder.trim() ? [dlFolder.trim()] : []),
        ...defaultMusicDirs,
      ];
      const foldersToScan = pruneRedundantSubfolders(rawFolders);

      if (!localFolder) {
        const displayList = savedFolders.length > 0 ? savedFolders : foldersToScan;
        if (displayList.length > 0) {
          setLocalFolder(displayList.join(' • '));
        }
      }

      const allScanned: Track[] = [];
      for (const f of foldersToScan) {
        try {
          const list = await invoke<Track[]>('scan_music_folder', { folderPath: f });
          if (list && list.length > 0) {
            allScanned.push(...list);
          }
        } catch (e) {
          console.warn(`Scan folder ${f} failed:`, e);
        }
      }

      const savedFiles = loadSavedLocalFiles();
      if (savedFiles.length > 0) {
        try {
          const fileTracks = await invoke<Track[]>('scan_music_files', { filePaths: savedFiles });
          if (fileTracks && fileTracks.length > 0) {
            allScanned.push(...fileTracks);
          }
        } catch (e) {
          console.warn('Scan saved audio files failed:', e);
        }
      }

      if (allScanned.length > 0) {
        try {
          const rawOrder = localStorage.getItem('spytify_local_tracks_order');
          if (rawOrder) {
            const orderKeys: string[] = JSON.parse(rawOrder);
            if (Array.isArray(orderKeys) && orderKeys.length > 0) {
              const orderIndex = new Map<string, number>();
              orderKeys.forEach((key, index) => {
                if (!orderIndex.has(key)) orderIndex.set(key, index);
              });
              allScanned.sort((a, b) => {
                const keyA = a.path_or_url || a.id || a.title;
                const keyB = b.path_or_url || b.id || b.title;
                const idxA = orderIndex.get(keyA) ?? -1;
                const idxB = orderIndex.get(keyB) ?? -1;
                if (idxA !== -1 && idxB !== -1) return idxA - idxB;
                if (idxA !== -1) return -1;
                if (idxB !== -1) return 1;
                return 0;
              });
            }
          }
        } catch {}

        const dedupedScanned = deduplicateTracks(allScanned);
        setTracks(prev => {
          const prevLocalSig = prev
            .filter(t => t.source === 'local')
            .map(t => `${t.id}:${t.path_or_url}`)
            .join('|');
          const nextLocalSig = dedupedScanned
            .map(t => `${t.id}:${t.path_or_url}`)
            .join('|');
          if (prevLocalSig === nextLocalSig) return prev;
          const nonLocalPrev = prev.filter(t => t.source !== 'local');
          return deduplicateTracks([...dedupedScanned, ...nonLocalPrev]);
        });
        if (options?.notify) {
          const elapsed = ((performance.now() - t0) / 1000).toFixed(2);
          showNotification(getTranslation(language, 'toast.folderScanned', { count: dedupedScanned.length, time: elapsed }));
        }
      } else if (options?.notify) {
        const elapsed = ((performance.now() - t0) / 1000).toFixed(2);
        showNotification(getTranslation(language, 'toast.folderScanned', { count: 0, time: elapsed }));
      }
      lastLocalScanAtRef.current = Date.now();
    } catch (err) {
      console.error('Failed to scan local music folders:', err);
    } finally {
      isScanningLocalFoldersRef.current = false;
    }
  };

  const scanSavedLocalFolders = async () => runScanSavedLocalFolders();

  // Automatically scan & load saved local music folders, system Music directory, and download folder on startup & changes
  useEffect(() => {
    scanSavedLocalFolders();
  }, [downloadFolder]);

  // Re-scan saved local music folders automatically when navigating to Local view or returning focus on Desktop
  useEffect(() => {
    if (currentView !== 'local') return;
    const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    if (isWebShim) return;
    scanSavedLocalFolders();

    const handleFocusRescan = () => {
      if (document.visibilityState && document.visibilityState !== 'visible') return;
      if (Date.now() - lastLocalScanAtRef.current < 30_000) return;
      scanSavedLocalFolders();
    };
    window.addEventListener('focus', handleFocusRescan);
    document.addEventListener('visibilitychange', handleFocusRescan);
    return () => {
      window.removeEventListener('focus', handleFocusRescan);
      document.removeEventListener('visibilitychange', handleFocusRescan);
    };
  }, [currentView]);

  const [themeMode, setThemeMode] = useState<'dark' | 'light'>(() => {
    try {
      if (localStorage.getItem('spytify_xmas_default_v133') !== '1') {
        localStorage.setItem('spytify_seasonal_theme', 'christmas');
        localStorage.setItem('spytify_theme_mode', 'dark');
        localStorage.setItem('spytify_xmas_default_v133', '1');
      }
      const saved = localStorage.getItem('spytify_theme_mode');
      return saved === 'dark' || saved === 'light' ? saved : 'dark';
    } catch {
      return 'dark';
    }
  });

  const [seasonalTheme, setSeasonalTheme] = useState<'none' | 'christmas'>(() => {
    try {
      const savedSeasonal = localStorage.getItem('spytify_seasonal_theme');
      return savedSeasonal === 'none' || savedSeasonal === 'christmas' ? savedSeasonal : 'christmas';
    } catch {
      return 'christmas';
    }
  });

  const [liquidGlass, setLiquidGlass] = useState<boolean>(() => {
    try {
      return (
        localStorage.getItem('spytify_liquid_glass') === '1' &&
        localStorage.getItem('spytify_seasonal_theme') !== 'christmas'
      );
    } catch {
      return false;
    }
  });

  const [christmasSnowEnabled, setChristmasSnowEnabled] = useState<boolean>(() => {
    try {
      return localStorage.getItem('spytify_christmas_snow') !== 'false';
    } catch {
      return true;
    }
  });

  const [christmasSnowMeltEnabled, setChristmasSnowMeltEnabled] = useState<boolean>(() => {
    try {
      return localStorage.getItem('spytify_christmas_snow_melt') !== 'false';
    } catch {
      return true;
    }
  });

  useEffect(() => {
    const isLiquidActive = liquidGlass && seasonalTheme !== 'christmas';
    document.documentElement.setAttribute('data-theme', themeMode);
    document.documentElement.setAttribute('data-seasonal-theme', seasonalTheme);
    if (themeMode === 'light') {
      document.documentElement.classList.add('light-mode');
    } else {
      document.documentElement.classList.remove('light-mode');
    }
    if (seasonalTheme === 'christmas') {
      document.documentElement.classList.add('christmas-theme');
    } else {
      document.documentElement.classList.remove('christmas-theme');
    }
    document.documentElement.classList.toggle('liquid-glass', isLiquidActive);
    if (isLiquidActive) {
      document.documentElement.setAttribute('data-liquid-glass', 'true');
    } else {
      document.documentElement.removeAttribute('data-liquid-glass');
    }
    const themeMeta = document.querySelector('meta[name="theme-color"]');
    if (themeMeta) {
      themeMeta.setAttribute(
        'content',
        seasonalTheme === 'christmas'
          ? (themeMode === 'light' ? '#edf2f8' : '#06110d')
          : isLiquidActive
          ? (themeMode === 'light' ? '#e8effa' : '#080b14')
          : (themeMode === 'light' ? '#ece9e2' : '#060608')
      );
    }
  }, [themeMode, seasonalTheme, liquidGlass]);

  useEffect(() => {
    const rawAvatar = currentUser?.avatar;
    if (!currentUser || !rawAvatar) return;
    const themedAvatar = resolveThemedPresetAvatar(rawAvatar, themeMode);
    if (!themedAvatar || themedAvatar === rawAvatar) return;

    setCurrentUser(prev => (prev && prev.avatar === rawAvatar ? { ...prev, avatar: themedAvatar } : prev));
    try {
      localStorage.setItem(`spytify_user_avatar_${currentUser.id}`, themedAvatar);
      if (currentUser.username) {
        localStorage.setItem(`spytify_user_avatar_${currentUser.username.toLowerCase()}`, themedAvatar);
      }
      const cacheRaw = localStorage.getItem('spytify_avatar_cache');
      if (cacheRaw) {
        const cache = JSON.parse(cacheRaw);
        cache[currentUser.id.toLowerCase()] = themedAvatar;
        if (currentUser.username) {
          cache[currentUser.username.toLowerCase()] = themedAvatar;
        }
        localStorage.setItem('spytify_avatar_cache', JSON.stringify(cache));
      }
    } catch {}
  }, [themeMode, currentUser]);

  const [accentColor, setAccentColor] = useState<string>(() => {
    return localStorage.getItem('spytify_accent_color') || '#ff2a55';
  });
  const [communityServerColor, setCommunityServerColor] = useState<string | null>(null);

  // In Station & Chat (Community), the entire app dynamically follows the active server's theme!
  // When leaving Station & Chat, it smoothly reverts back to the user's permanent saved accent color!
  const rawActiveAccentColor = currentView === 'community' && communityServerColor ? communityServerColor : accentColor;
  const activeAccentColor = getReadableAccentColor(rawActiveAccentColor, themeMode);

  useEffect(() => {
    document.documentElement.style.setProperty('--accent-color', activeAccentColor);
    const hex = activeAccentColor.replace('#', '');
    if (hex.length === 6) {
      const r = parseInt(hex.substring(0, 2), 16);
      const g = parseInt(hex.substring(2, 4), 16);
      const b = parseInt(hex.substring(4, 6), 16);
      document.documentElement.style.setProperty('--accent-color-rgb', `${r}, ${g}, ${b}`);
    }
  }, [activeAccentColor]);

  const handleUpdateAccentColor = (newColor: string) => {
    setAccentColor(newColor);
    localStorage.setItem('spytify_accent_color', newColor);
    if (currentUserRef.current?.id) {
      localStorage.setItem(`spytify_accent_color_${currentUserRef.current.id}`, newColor);
      if (isSupabaseConfigured()) {
        cloudSyncPush(currentUserRef.current.id, { accentColor: newColor }).catch(() => {});
      }
    }
    document.documentElement.style.setProperty('--accent-color', getReadableAccentColor(newColor, themeMode));
    showNotification(`${getTranslation(language, 'toast.colorUpdated')} ${newColor}`);
  };

  const [isSidebarCollapsed, setIsSidebarCollapsed] = useState<boolean>(() => {
    try {
      return localStorage.getItem('spytify_sidebar_collapsed') === 'true';
    } catch {
      return false;
    }
  });

  const toggleSidebarCollapse = () => {
    setIsSidebarCollapsed(prev => {
      const next = !prev;
      try {
        localStorage.setItem('spytify_sidebar_collapsed', String(next));
      } catch {}
      return next;
    });
  };

  const persistThemeMode = (next: 'dark' | 'light') => {
    setThemeMode(next);
    try {
      localStorage.setItem('spytify_theme_mode', next);
      localStorage.setItem('spytify_theme_user_chosen_v133', '1');
      if (currentUserRef.current?.id) {
        localStorage.setItem(`spytify_theme_mode_${currentUserRef.current.id}`, next);
        if (isSupabaseConfigured()) {
          cloudSyncPush(currentUserRef.current.id, { themeMode: next }).catch(() => {});
        }
      }
    } catch {}
  };

  const handleToggleThemeMode = () => {
    const next = themeMode === 'dark' ? 'light' : 'dark';
    persistThemeMode(next);
    showNotification(next === 'light' ? getTranslation(language, 'toast.themeLight') : getTranslation(language, 'toast.themeDark'));
  };

  const handleSelectStandardTheme = (mode: 'dark' | 'light') => {
    setSeasonalTheme('none');
    setLiquidGlass(false);
    try {
      localStorage.setItem('spytify_seasonal_theme', 'none');
      localStorage.setItem('spytify_liquid_glass', '0');
    } catch {}
    persistThemeMode(mode);
    showNotification(mode === 'light' ? getTranslation(language, 'toast.themeLight') : getTranslation(language, 'toast.themeDark'));
  };

  const handleSelectChristmasTheme = (subMode?: 'dark' | 'light') => {
    const wasChristmas = seasonalTheme === 'christmas';
    const nextMode = subMode ?? (wasChristmas ? themeMode : 'dark');
    setSeasonalTheme('christmas');
    setLiquidGlass(false);
    try {
      localStorage.setItem('spytify_seasonal_theme', 'christmas');
      localStorage.setItem('spytify_liquid_glass', '0');
    } catch {}
    persistThemeMode(nextMode);
    if (!wasChristmas) {
      const festiveHexes = ['#DC2626', '#FF2A55', '#10B981', '#FFE600'];
      if (!festiveHexes.includes(accentColor.toUpperCase())) {
        handleUpdateAccentColor('#DC2626');
      }
    }
    showNotification(
      language === 'vi'
        ? nextMode === 'light'
          ? 'Đã bật giao diện Giáng sinh (Tuyết Trắng)'
          : 'Đã bật giao diện Giáng sinh (Đêm Noel)'
        : nextMode === 'light'
        ? 'Christmas theme enabled (Winter Frost)'
        : 'Christmas theme enabled (Silent Night)'
    );
  };

  const handleSelectLiquidGlassTheme = (subMode?: 'dark' | 'light') => {
    const isLiquidActive = liquidGlass && seasonalTheme !== 'christmas';
    const nextMode = subMode ?? (isLiquidActive ? themeMode : 'dark');
    setSeasonalTheme('none');
    setLiquidGlass(true);
    try {
      localStorage.setItem('spytify_seasonal_theme', 'none');
      localStorage.setItem('spytify_liquid_glass', '1');
    } catch {}
    persistThemeMode(nextMode);
    showNotification(
      language === 'vi'
        ? nextMode === 'light'
          ? 'Đã bật chế độ Liquid Glass (Kính băng)'
          : 'Đã bật chế độ Liquid Glass (Kính tối)'
        : nextMode === 'light'
        ? 'Liquid Glass enabled (Crystal Frost)'
        : 'Liquid Glass enabled (Obsidian Glass)'
    );
  };

  const handleToggleChristmasSnow = () => {
    setChristmasSnowEnabled(prev => {
      const next = !prev;
      try {
        localStorage.setItem('spytify_christmas_snow', String(next));
      } catch {}
      return next;
    });
  };

  const handleToggleChristmasSnowMelt = () => {
    setChristmasSnowMeltEnabled(prev => {
      const next = !prev;
      try {
        localStorage.setItem('spytify_christmas_snow_melt', String(next));
      } catch {}
      return next;
    });
  };

  const [language, setLanguage] = useState<LanguageCode>(() => {
    const saved = typeof window !== 'undefined' ? localStorage.getItem('spytify_language') : null;
    return normalizeLanguageCode(saved);
  });

  const [showLanguageDropdown, setShowLanguageDropdown] = useState(false);
  const langDropdownRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    // Trap browser history to avoid accidental WebView2 history back/forward navigations
    try {
      history.pushState(null, '', window.location.href);
    } catch {}

    const handlePopState = (e: PopStateEvent) => {
      e.preventDefault();
      try {
        history.pushState(null, '', window.location.href);
      } catch {}
    };

    const handleMouseSideButtons = (e: MouseEvent) => {
      // button 3: Back (XButton1), button 4: Forward (XButton2)
      if (e.button === 3 || e.button === 4) {
        e.preventDefault();
        e.stopPropagation();
        if (e.type === 'mouseup') {
          if (e.button === 3) {
            handleUserPrevRef.current();
          } else if (e.button === 4) {
            handleNextRef.current(true);
          }
        }
      }
    };

    window.addEventListener('popstate', handlePopState);
    window.addEventListener('mouseup', handleMouseSideButtons, true);
    window.addEventListener('mousedown', handleMouseSideButtons, true);
    window.addEventListener('auxclick', handleMouseSideButtons, true);

    const handleOutsideClick = (e: MouseEvent | TouchEvent) => {
      if (langDropdownRef.current && !langDropdownRef.current.contains(e.target as Node)) {
        setShowLanguageDropdown(false);
      }
    };
    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setShowLanguageDropdown(false);
      }
      if ((e.ctrlKey || e.metaKey) && (e.key === 'b' || e.key === 'B')) {
        const target = e.target as HTMLElement | null;
        if (target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable)) {
          return;
        }
        e.preventDefault();
        toggleSidebarCollapse();
        return;
      }
      const keyTarget = e.target as HTMLElement | null;
      const isTypingTarget = Boolean(
        keyTarget &&
          (keyTarget.tagName === 'INPUT' ||
            keyTarget.tagName === 'TEXTAREA' ||
            keyTarget.tagName === 'SELECT' ||
            keyTarget.isContentEditable)
      );
      if (!e.defaultPrevented && !e.ctrlKey && !e.metaKey && !e.altKey && !isTypingTarget) {
        if (e.code === 'Space' || e.key === ' ') {
          e.preventDefault();
          if (!e.repeat) handleTogglePlayRef.current();
          return;
        }
        if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
          e.preventDefault();
          const step = e.repeat ? 2 : 5;
          const direction = e.key === 'ArrowRight' ? 1 : -1;
          const maxDuration = durationRef.current > 0 ? durationRef.current : Number.MAX_SAFE_INTEGER;
          const nextTime = Math.max(
            0,
            Math.min(maxDuration, (currentTimeRef.current || 0) + direction * step)
          );
          handleSeekRef.current(nextTime);
          return;
        }
      }
      if (!e.defaultPrevented && !e.ctrlKey && !e.metaKey && !e.altKey && (e.key === 'ArrowUp' || e.key === 'ArrowDown')) {
        const target = e.target as HTMLElement | null;
        if (
          target &&
          (target.tagName === 'INPUT' ||
            target.tagName === 'TEXTAREA' ||
            target.tagName === 'SELECT' ||
            target.isContentEditable ||
            target.closest('[role="slider"], [role="listbox"], [role="menu"], [role="option"], [data-volume-control="true"]'))
        ) {
          return;
        }
        const next = adjustVolumeByKey(volumeRef.current, e.key, e.shiftKey);
        if (next !== null) {
          e.preventDefault();
          handleVolumeChangeRef.current(next);
        }
      }
    };
    document.addEventListener('mousedown', handleOutsideClick);
    document.addEventListener('touchstart', handleOutsideClick);
    window.addEventListener('keydown', handleKeyDown);
    return () => {
      window.removeEventListener('popstate', handlePopState);
      window.removeEventListener('mouseup', handleMouseSideButtons, true);
      window.removeEventListener('mousedown', handleMouseSideButtons, true);
      window.removeEventListener('auxclick', handleMouseSideButtons, true);
      document.removeEventListener('mousedown', handleOutsideClick);
      document.removeEventListener('touchstart', handleOutsideClick);
      window.removeEventListener('keydown', handleKeyDown);
    };
  }, []);

  useEffect(() => {
    setShowLanguageDropdown(false);
  }, [currentView]);

  const handleUpdateLanguage = (newLang: LanguageCode) => {
    setLanguage(newLang);
    localStorage.setItem('spytify_language', newLang);
    setShowLanguageDropdown(false);
    const langInfo = SUPPORTED_LANGUAGES.find(l => l.code === newLang);
    showNotification(`${getTranslation(newLang, 'toast.langChanged')} ${langInfo ? `${langInfo.flag} ${langInfo.nativeName}` : newLang}`);

    // Instantly update the floating AI Mix popup recommendations for the newly selected language
    if (!currentTrackRef.current) {
      const seeds = getLanguageAiSeeds(newLang);
      const label = getLanguageAiPopupLabel(newLang);
      preloadedNextTrackRef.current = seeds[0];
      setPreloadedNextTrack(seeds[0]);
      preloadedAlternativesRef.current = seeds.slice(1, 11);
      setPreloadedAlternatives(seeds.slice(1, 11));
      if (isNextTrackPopupEnabledRef.current && !isTrayModeRef.current) {
        setNextTrackPopup({
          title: seeds[0].title,
          artist: seeds[0].artist,
          thumbnail: seeds[0].cover_art || undefined,
          source: seeds[0].source,
          modeLabel: label,
          isCountdown: false,
          alternatives: seeds.slice(1, 11),
        });
      }
    }
  };

  // ─── SLEEP TIMER (HẸN GIỜ TẮT NHẠC + FADE-OUT MƯỢT 8 GIÂY CUỐI) ───
  const [sleepTimerMinutes, setSleepTimerMinutes] = useState<number | null>(null);
  const [sleepTimerRemainingSecs, setSleepTimerRemainingSecs] = useState<number | null>(null);
  const sleepTimerMinutesRef = useRef<number | null>(null);
  sleepTimerMinutesRef.current = sleepTimerMinutes;
  const sleepFadeOrigVolumeRef = useRef<number | null>(null);

  const applyFadeOutputVolume = useCallback((linearVol: number) => {
    const clamped = Math.max(0, Math.min(1, linearVol));
    const perceptualGain = toPerceptualVolume(clamped);
    const perceptualPct = toPerceptualPlayerPercent(clamped);
    try { invoke('set_volume', { volume: perceptualGain }).catch(() => {}); } catch {}
    sendYtCmd('setVolume', [perceptualPct], 1);
    sendYtCmd('setVolume', [perceptualPct], 2);
    sendScCmd('setVolume', perceptualPct, 1);
    sendScCmd('setVolume', perceptualPct, 2);
    if (onlineAudio1Ref.current) onlineAudio1Ref.current.volume = perceptualGain;
    if (onlineAudio2Ref.current) onlineAudio2Ref.current.volume = perceptualGain;
    if (onlineAudioRef.current) onlineAudioRef.current.volume = perceptualGain;
  }, []);

  useEffect(() => {
    if (sleepTimerRemainingSecs === null) return;

    if (sleepTimerRemainingSecs <= 0) {
      setIsPlaying(false);
      sendYtCmd('stopVideo');
      sendScCmd('pause');
      onlineAudioRef.current?.pause();
      onlineAudio1Ref.current?.pause();
      onlineAudio2Ref.current?.pause();
      try { invoke('stop_track'); } catch {}

      if (sleepFadeOrigVolumeRef.current !== null) {
        applyFadeOutputVolume(sleepFadeOrigVolumeRef.current);
        sleepFadeOrigVolumeRef.current = null;
      }

      setSleepTimerMinutes(null);
      setSleepTimerRemainingSecs(null);
      showNotification(getTranslation(language, 'timer.timeoutNotification'));
      return;
    }

    if (sleepTimerRemainingSecs <= 8) {
      if (sleepFadeOrigVolumeRef.current === null) {
        sleepFadeOrigVolumeRef.current = volumeRef.current;
      }
      const ratio = sleepTimerRemainingSecs / 8;
      applyFadeOutputVolume(sleepFadeOrigVolumeRef.current * ratio);
    }

    const interval = setInterval(() => {
      setSleepTimerRemainingSecs(prev => {
        if (prev === null) return null;
        if (prev <= 1) return 0;
        return prev - 1;
      });
    }, 1000);

    return () => clearInterval(interval);
  }, [sleepTimerRemainingSecs, language, applyFadeOutputVolume]);

  const handleSetSleepTimer = (minutes: number | null) => {
    if (sleepFadeOrigVolumeRef.current !== null) {
      applyFadeOutputVolume(sleepFadeOrigVolumeRef.current);
      sleepFadeOrigVolumeRef.current = null;
    }

    if (minutes === null) {
      setSleepTimerMinutes(null);
      setSleepTimerRemainingSecs(null);
      showNotification(getTranslation(language, 'timer.canceledNotification'));
      return;
    }

    if (minutes === SLEEP_TIMER_END_OF_TRACK) {
      setSleepTimerMinutes(SLEEP_TIMER_END_OF_TRACK);
      setSleepTimerRemainingSecs(null);
      showNotification(getTranslation(language, 'timer.setEndNotification'));
      return;
    }

    if (minutes === SLEEP_TIMER_END_OF_ALBUM) {
      setSleepTimerMinutes(SLEEP_TIMER_END_OF_ALBUM);
      setSleepTimerRemainingSecs(null);
      showNotification(
        pickLang(language, {
          vi: 'Hẹn giờ: Dừng khi phát hết album hiện tại',
          en: 'Sleep Timer: Will stop at the end of the current album',
          ja: 'スリープタイマー: 現在のアルバム終了時に停止します',
          zh: '睡眠定时：将在当前专辑结束后停止',
          ko: '취침 타이머: 현재 앨범이 끝나면 정지합니다',
        })
      );
      return;
    }

    const clampedMins = Math.min(MAX_CUSTOM_SLEEP_MINUTES, Math.max(1, Math.round(minutes)));
    setSleepTimerMinutes(clampedMins);
    setSleepTimerRemainingSecs(clampedMins * 60);
    showNotification(
      getTranslation(language, 'timer.setNotification', {
        time: formatSleepDurationLabel(clampedMins, language),
      })
    );
  };

  const handleUpdateAvatar = async (newAvatar: string) => {
    if (currentUser) {
      try {
        localStorage.setItem(`spytify_user_avatar_${currentUser.id}`, newAvatar);
        if (currentUser.username) {
          localStorage.setItem(`spytify_user_avatar_${currentUser.username.toLowerCase()}`, newAvatar);
        }
        const cacheRaw = localStorage.getItem('spytify_avatar_cache');
        const cache = cacheRaw ? JSON.parse(cacheRaw) : {};
        cache[currentUser.id.toLowerCase()] = newAvatar;
        if (currentUser.username) {
          cache[currentUser.username.toLowerCase()] = newAvatar;
        }
        localStorage.setItem('spytify_avatar_cache', JSON.stringify(cache));
      } catch {}
      try {
        await invoke('auth_update_avatar', { userId: currentUser.id, avatar: newAvatar });
        setCurrentUser(prev => prev ? { ...prev, avatar: newAvatar } : null);
        showNotification(getTranslation(language, 'toast.avatarUpdated'));
      } catch (e) {
        console.error('Failed to update avatar in DB:', e);
        setCurrentUser(prev => prev ? { ...prev, avatar: newAvatar } : null);
      }
      if (isSupabaseConfigured()) {
        cloudSyncPush(currentUser.id, {
          username: currentUser.username,
          displayName: currentUser.display_name,
          email: currentUser.email || undefined,
          avatar: newAvatar,
        }).catch(() => {});
      }
      try {
        const raw = localStorage.getItem('spytify_registered_users');
        if (raw) {
          const list = JSON.parse(raw);
          const updated = list.map((u: any) =>
            u.id === currentUser.id || (currentUser.username && u.username?.toLowerCase() === currentUser.username.toLowerCase())
              ? { ...u, avatar: newAvatar }
              : u
          );
          localStorage.setItem('spytify_registered_users', JSON.stringify(updated));
        }
      } catch {}
    } else {
      localStorage.setItem('spytify_guest_avatar', newAvatar);
      showNotification(getTranslation(language, 'toast.avatarSaved'));
    }
  };

  const handleUpdateBio = (bio: string) => {
    setCurrentUser(prev => prev ? { ...prev, bio } : null);
    if (currentUser && isSupabaseConfigured()) {
      cloudSyncPush(currentUser.id, { bio })
        .then(synced => {
          if (!synced) console.warn('Failed to sync profile bio to Supabase.');
        })
        .catch(error => console.warn('Failed to sync profile bio to Supabase:', error));
    }
  };

  const handleUpdateThought = (thought: string) => {
    setCurrentUser(prev => prev ? { ...prev, thought } : null);
    if (currentUser && isSupabaseConfigured()) {
      cloudSyncPush(currentUser.id, { thought })
        .then(synced => {
          if (!synced) console.warn('Failed to sync profile thought to Supabase.');
        })
        .catch(error => console.warn('Failed to sync profile thought to Supabase:', error));
    }
  };

  const handleUpdateDisplayName = (newDisplayName: string) => {
    const trimmed = newDisplayName.trim().slice(0, 32);
    if (!trimmed || !currentUser) return;
    setCurrentUser(prev => prev ? { ...prev, display_name: trimmed } : null);
    try {
      localStorage.setItem(`spytify_user_display_name_${currentUser.id}`, trimmed);
      const rawUsers = localStorage.getItem('spytify_registered_users');
      if (rawUsers) {
        const list = JSON.parse(rawUsers);
        const updated = list.map((u: any) =>
          u.id === currentUser.id ? { ...u, display_name: trimmed } : u
        );
        localStorage.setItem('spytify_registered_users', JSON.stringify(updated));
      }
      const rawWebAuth = localStorage.getItem('spytify_web_auth_user');
      if (rawWebAuth) {
        const parsed = JSON.parse(rawWebAuth);
        if (parsed && parsed.id === currentUser.id) {
          localStorage.setItem('spytify_web_auth_user', JSON.stringify({ ...parsed, display_name: trimmed }));
        }
      }
    } catch {}
    if (isSupabaseConfigured()) {
      cloudSyncPush(currentUser.id, {
        username: currentUser.username,
        displayName: trimmed,
        email: currentUser.email || undefined,
      }).catch(error => console.warn('Failed to sync display_name to Supabase:', error));
    }
    showNotification(language === 'vi' ? 'Đã cập nhật tên hiển thị!' : 'Display name updated!');
  };

  const handleUpdateBanner = (
    banner: string | null,
    bannerColor?: string | null,
    localFullResBanner?: string | null
  ) => {
    if (!currentUser) return;
    const displayBanner = banner ? (localFullResBanner || banner) : null;
    setCurrentUser(prev =>
      prev
        ? {
            ...prev,
            banner: displayBanner,
            ...(bannerColor !== undefined ? { banner_color: bannerColor } : {}),
          }
        : null
    );
    try {
      if (banner) {
        localStorage.setItem(`spytify_user_banner_${currentUser.id}`, banner);
      } else {
        localStorage.removeItem(`spytify_user_banner_${currentUser.id}`);
      }
      if (bannerColor !== undefined) {
        if (bannerColor) {
          localStorage.setItem(`spytify_user_banner_color_${currentUser.id}`, bannerColor);
        } else {
          localStorage.removeItem(`spytify_user_banner_color_${currentUser.id}`);
        }
      }
    } catch {}
    saveLocalHdBanner(currentUser.id, displayBanner, banner).catch(() => {});
    if (isSupabaseConfigured()) {
      cloudSyncPush(currentUser.id, {
        username: currentUser.username,
        banner: banner ?? '',
        ...(bannerColor !== undefined ? { bannerColor: bannerColor ?? '' } : {}),
      }).catch(error => console.warn('Failed to sync banner to Supabase:', error));
    }
  };

  useEffect(() => {
    const uid = currentUser?.id;
    const curBanner = currentUser?.banner;
    if (!uid || !curBanner) return;
    let cancelled = false;
    loadLocalHdBannerRecord(uid)
      .then((record) => {
        if (cancelled || !record) return;
        if (shouldUseLocalHdBanner(curBanner, record) && record.hdDataUrl !== curBanner) {
          setCurrentUser(prev =>
            prev && prev.id === uid && prev.banner === curBanner
              ? { ...prev, banner: record.hdDataUrl }
              : prev
          );
        }
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [currentUser?.id, currentUser?.banner]);

  const handleCloudProfileUpdate = (profile: {
    avatar?: string | null;
    bio?: string | null;
    thought?: string | null;
    display_name?: string | null;
    banner?: string | null;
    banner_color?: string | null;
  }) => {
    const userId = currentUser?.id;
    if (!userId) return;

    const trimmedName = profile.display_name?.trim();
    if (trimmedName) {
      try {
        localStorage.setItem(`spytify_user_display_name_${userId}`, trimmedName);
      } catch {}
    }
    if (profile.banner !== undefined) {
      try {
        if (profile.banner) localStorage.setItem(`spytify_user_banner_${userId}`, profile.banner);
        else localStorage.removeItem(`spytify_user_banner_${userId}`);
      } catch {}
    }
    if (profile.banner_color) {
      try {
        localStorage.setItem(`spytify_user_banner_color_${userId}`, profile.banner_color);
      } catch {}
    }
    if (profile.bio !== undefined) {
      localStorage.setItem(`spytify_user_bio_${userId}`, profile.bio ?? '');
      localStorage.setItem('spytify_user_bio', profile.bio ?? '');
    }
    if (profile.thought !== undefined) {
      localStorage.setItem(`spytify_user_thought_${userId}`, profile.thought ?? '');
      localStorage.setItem('spytify_user_thought', profile.thought ?? '');
    }
    if (profile.avatar !== undefined && profile.avatar && profile.avatar.trim() !== '') {
      try {
        localStorage.setItem(`spytify_user_avatar_${userId}`, profile.avatar);
        if (currentUser?.username) {
          localStorage.setItem(`spytify_user_avatar_${currentUser.username.toLowerCase()}`, profile.avatar);
        }
      } catch {}
      invoke('auth_update_avatar', { userId, avatar: profile.avatar })
        .catch(error => console.warn('Failed to update local avatar from cloud profile:', error));
    }

    setCurrentUser(prev => prev ? {
      ...prev,
      ...(trimmedName ? { display_name: trimmedName } : {}),
      ...(profile.banner !== undefined ? { banner: profile.banner || null } : {}),
      ...(profile.banner_color ? { banner_color: profile.banner_color } : {}),
      ...(profile.avatar !== undefined && profile.avatar && profile.avatar.trim() !== '' ? { avatar: profile.avatar } : {}),
      ...(profile.bio !== undefined ? { bio: profile.bio ?? '' } : {}),
      ...(profile.thought !== undefined ? { thought: profile.thought ?? '' } : {}),
    } : null);
  };

  const getAlbumsStorageKey = (userId?: string | null) =>
    userId ? `spytify_user_albums_${userId}` : 'spytify_user_albums_guest';
  const loadAlbumsForUser = (userId?: string | null): UserAlbum[] => {
    try {
      let stored = localStorage.getItem(getAlbumsStorageKey(userId));
      if (!stored && userId) {
        const legacyOwnerKey = 'spytify_user_albums_legacy_owner_id';
        const legacyOwnerId = localStorage.getItem(legacyOwnerKey);
        if (!legacyOwnerId || legacyOwnerId === userId) {
          stored = localStorage.getItem('spytify_user_albums');
          if (stored) {
            localStorage.setItem(getAlbumsStorageKey(userId), stored);
            if (!legacyOwnerId) localStorage.setItem(legacyOwnerKey, userId);
            localStorage.removeItem('spytify_user_albums');
          }
        }
      } else if (!stored && !userId) {
        if (!localStorage.getItem('spytify_user_albums_legacy_owner_id')) {
          stored = localStorage.getItem('spytify_user_albums');
        }
      }
      if (stored) {
        const parsed: UserAlbum[] = JSON.parse(stored);
        const deletedIds = getDeletedAlbumIds(userId);
        return parsed
          .filter(alb => alb && !deletedIds.has(alb.id))
          .map(alb => ({
            ...alb,
            tracks: deduplicateTracks(alb.tracks || [])
          }));
      }
      return [];
    } catch {
      return [];
    }
  };
  const persistAlbumsForUser = (userId: string | null | undefined, userAlbums: UserAlbum[]) => {
    try {
      localStorage.setItem(getAlbumsStorageKey(userId), JSON.stringify(userAlbums));
      if (userId && !localStorage.getItem('spytify_user_albums_legacy_owner_id') &&
          localStorage.getItem('spytify_user_albums')) {
        localStorage.setItem('spytify_user_albums_legacy_owner_id', userId);
        localStorage.removeItem('spytify_user_albums');
      }
    } catch (error) {
      console.error('Failed to persist user albums:', error);
    }
  };
  const [albums, setAlbums] = useState<UserAlbum[]>(() => loadAlbumsForUser());
  useEffect(() => {
    setAlbums(loadAlbumsForUser(currentUser?.id));
  }, [currentUser?.id]);
  const [trackToAddToAlbum, setTrackToAddToAlbum] = useState<Track | null>(null);
  const [isAddToAlbumModalOpen, setIsAddToAlbumModalOpen] = useState(false);
  const [renameTrackTarget, setRenameTrackTarget] = useState<Track | null>(null);
  const [renameTrackTitle, setRenameTrackTitle] = useState('');
  const [renameTrackArtist, setRenameTrackArtist] = useState('');
  const [renameTrackSaving, setRenameTrackSaving] = useState(false);
  const [isCreateAlbumFromSelectionOpen, setIsCreateAlbumFromSelectionOpen] = useState(false);
  const [createAlbumSelectionTracks, setCreateAlbumSelectionTracks] = useState<Track[] | null>(null);
  const [createAlbumInitialTitle, setCreateAlbumInitialTitle] = useState<string>('');
  const [createAlbumInitialSelectAll, setCreateAlbumInitialSelectAll] = useState<boolean>(false);

  const syncAlbumsToRemoteHost = (updatedAlbums: UserAlbum[], deletedAlbumId?: string) => {
    const isDesktopNative =
      typeof window !== 'undefined' &&
      Boolean((window as any).__TAURI_INTERNALS__) &&
      !Boolean((window as any).__TAURI_WEB_SHIM__);
    if (!isDesktopNative) {
      spytifyConnect.sendCommand({
        type: 'SYNC_ALBUMS',
        albums: updatedAlbums,
        ...(deletedAlbumId ? { deletedAlbumId } : {}),
      });
    }
  };

  const handleCreateAlbum = (
    title: string,
    description: string,
    initialTracks?: Track[],
    customCoverArt?: string | null
  ): UserAlbum => {
    const userId = currentUserRef.current?.id;
    const cleanTracks = initialTracks ? deduplicateTracks(initialTracks) : [];
    const newAlbum: UserAlbum = {
      id: 'album_' + Date.now(),
      title,
      description,
      tracks: cleanTracks,
      cover_art: customCoverArt || cleanTracks[0]?.cover_art || undefined,
      created_at: new Date().toISOString(),
    };
    setAlbums(prev => {
      const updated = [newAlbum, ...prev];
      persistAlbumsForUser(userId, updated);
      if (userId && isSupabaseConfigured()) {
        cloudSyncPush(userId, { albums: updated }).catch(console.error);
      }
      syncAlbumsToRemoteHost(updated);
      return updated;
    });
    showNotification(`${getTranslation(language, 'toast.albumCreated')}: ${title}`);
    return newAlbum;
  };

  const handleCreateAlbumFromDownloaded = () => {
    const downloaded = tracks.filter(t => t.source === 'local');
    if (downloaded.length === 0) {
      showNotification(language === 'vi' ? 'Chưa có bài hát nào được tải xuống máy!' : 'No downloaded songs found!');
      return;
    }
    setIsCreateAlbumFromSelectionOpen(true);
  };

  const handleCreateAlbumWithSelectedTracks = (title: string, description: string, selectedTracks: Track[]) => {
    const newAlbum = handleCreateAlbum(title, description || (language === 'vi' ? `Album gồm ${selectedTracks.length} bài hát đã tải về máy` : `${selectedTracks.length} offline downloaded songs`));
    
    // Add selected downloaded tracks into this new album
    const userId = currentUserRef.current?.id;
    setAlbums(prev => {
      const updated = prev.map(a => {
        if (a.id === newAlbum.id) {
          return { ...a, tracks: deduplicateTracks(selectedTracks) };
        }
        return a;
      });
      persistAlbumsForUser(userId, updated);
      if (userId && isSupabaseConfigured()) {
        cloudSyncPush(userId, { albums: updated }).catch(console.error);
      }
      return updated;
    });

    showNotification(language === 'vi' ? `Đã tạo Album "${title}" (${selectedTracks.length} bài hát)!` : `Created Album "${title}" (${selectedTracks.length} songs)!`);
    setCurrentView('albums');
  };

  const handleDeleteAlbum = (albumId: string) => {
    const userId = currentUserRef.current?.id;
    recordDeletedAlbumId(userId, albumId);
    const updated = (albumsRef.current || []).filter(a => a.id !== albumId);
    albumsRef.current = updated;
    persistAlbumsForUser(userId, updated);
    setAlbums(prev => prev.filter(a => a.id !== albumId));
    if (userId && isSupabaseConfigured()) {
      deleteCloudAlbum(userId, albumId).catch(console.error);
    }
    syncAlbumsToRemoteHost(updated, albumId);
    showNotification(getTranslation(language, 'toast.albumDeleted'));
  };

  const handleUpdateAlbum = (albumId: string, updates: Partial<UserAlbum>) => {
    const userId = currentUserRef.current?.id;
    setAlbums(prev => {
      const updated = prev.map(a => a.id === albumId ? { ...a, ...updates } : a);
      persistAlbumsForUser(userId, updated);
      if (userId && isSupabaseConfigured()) {
        cloudSyncPush(userId, { albums: updated }).catch(console.error);
      }
      syncAlbumsToRemoteHost(updated);
      return updated;
    });
    showNotification(getTranslation(language, 'album.updated'));
  };

  const handleSaveArtistMixAsAlbum = (mix: ArtistMix) => {
    const userId = currentUserRef.current?.id;
    const albumTracks: Track[] = (mix.tracks || []).map(r => {
      const safeUrl = r.url_or_id.replace(/[^a-zA-Z0-9_-]/g, '_');
      const deterministicId = `${r.source}_${safeUrl}`;
      const existing = tracks.find(
        t => t.id === deterministicId ||
             (t.path_or_url && t.path_or_url === r.url_or_id) ||
             (t.title.trim().toLowerCase() === r.title.trim().toLowerCase() &&
              t.artist.trim().toLowerCase() === r.artist.trim().toLowerCase())
      );
      return existing || {
        id: deterministicId,
        title: r.title,
        artist: r.artist,
        album: r.album || mix.title,
        duration_secs: r.duration_secs,
        path_or_url: r.url_or_id,
        cover_art: r.thumbnail || mix.cover_art,
        source: r.source,
      };
    });

    const albumTitle = mix.title || `${mix.artist} Album Mix`;
    const existingIndex = albums.findIndex(
      a => a.title.trim().toLowerCase() === albumTitle.trim().toLowerCase() ||
           a.title.trim().toLowerCase() === `${mix.artist} Mix`.toLowerCase()
    );

    if (existingIndex >= 0) {
      const existing = albums[existingIndex];
      const merged = deduplicateTracks([...existing.tracks, ...albumTracks]);
      const updated = [...albums];
      updated[existingIndex] = {
        ...existing,
        cover_art: mix.cover_art || existing.cover_art,
        tracks: merged,
      };
      setAlbums(updated);
      persistAlbumsForUser(userId, updated);
      if (userId && isSupabaseConfigured()) {
        cloudSyncPush(userId, { albums: updated }).catch(console.error);
      }
      showNotification(getTranslation(language, 'toast.artistAlbumAdded', { title: albumTitle }));
    } else {
      const newAlbum: UserAlbum = {
        id: 'album_artist_' + Date.now(),
        title: albumTitle,
        description: mix.description || `Tuyển tập những bài hát được nghe nhiều nhất của ${mix.artist}`,
        cover_art: mix.cover_art || null,
        tracks: deduplicateTracks(albumTracks),
        created_at: new Date().toISOString(),
      };
      const updated = [newAlbum, ...albums];
      setAlbums(updated);
      persistAlbumsForUser(userId, updated);
      if (userId && isSupabaseConfigured()) {
        cloudSyncPush(userId, { albums: updated }).catch(console.error);
      }
      showNotification(getTranslation(language, 'toast.artistAlbumAdded', { title: albumTitle }));
    }
  };

  const handleSaveSharedAlbum = useCallback(
    (shared: SharedAlbumEmbed) => {
      const userId = currentUserRef.current?.id;
      if (!userId) {
        setIsAuthModalOpen(true);
        return;
      }
      const newAlb: UserAlbum = {
        id: 'alb_shared_' + Date.now() + '_' + Math.random().toString(36).slice(2, 6),
        title: shared.name || 'Shared Album',
        description: shared.description || (shared.creator_name ? `Shared by ${shared.creator_name}` : ''),
        cover_art: shared.cover_image || shared.tracks[0]?.cover_art || undefined,
        tracks: deduplicateTracks(shared.tracks || []),
        created_at: new Date().toISOString(),
      };
      setAlbums(prev => {
        const updated = [newAlb, ...prev];
        persistAlbumsForUser(userId, updated);
        if (isSupabaseConfigured()) {
          cloudSyncPush(userId, { albums: updated }).catch(console.error);
        }
        syncAlbumsToRemoteHost(updated);
        return updated;
      });
      showNotification(
        pickLang(language, {
          vi: `Đã lưu album "${newAlb.title}" vào thư viện`,
          en: `Saved album "${newAlb.title}" to library`,
          ja: `アルバム「${newAlb.title}」をライブラリに保存しました`,
          zh: `已将专辑「${newAlb.title}」保存到曲库`,
          ko: `앨범 "${newAlb.title}"을(를) 라이브러리에 저장했습니다`,
        })
      );
    },
    [language]
  );

  const handleAddTrackToAlbum = (albumId: string, track: Track) => {
    const userId = currentUserRef.current?.id;
    let wasAlreadyPresent = false;
    setAlbums(prev => {
      const updated = prev.map(a => {
        if (a.id === albumId) {
          const normTitle = track.title.trim().toLowerCase();
          if (a.tracks.some(t => t.id === track.id || t.title.trim().toLowerCase() === normTitle)) {
            wasAlreadyPresent = true;
            return a;
          }
          return { ...a, tracks: deduplicateTracks([...a.tracks, track]) };
        }
        return a;
      });
      persistAlbumsForUser(userId, updated);
      if (!wasAlreadyPresent && userId && isSupabaseConfigured()) {
        cloudSyncPush(userId, { albums: updated }).catch(console.error);
      }
      if (!wasAlreadyPresent) {
        syncAlbumsToRemoteHost(updated);
      }
      return updated;
    });
    if (wasAlreadyPresent) {
      showNotification(getTranslation(language, 'toast.albumTrackExists'));
    } else {
      showNotification(getTranslation(language, 'toast.addedToAlbum'));
    }
  };

  const handleRemoveTrackFromAlbum = (albumId: string, trackId: string) => {
    const userId = currentUserRef.current?.id;
    setAlbums(prev => {
      const updated = prev.map(a => {
        if (a.id === albumId) {
          return { ...a, tracks: a.tracks.filter(t => t.id !== trackId) };
        }
        return a;
      });
      persistAlbumsForUser(userId, updated);
      if (userId && isSupabaseConfigured()) {
        cloudSyncPush(userId, { albums: updated }).catch(console.error);
      }
      syncAlbumsToRemoteHost(updated);
      return updated;
    });
    showNotification(getTranslation(language, 'toast.trackRemovedFromAlbum'));
  };

  const handlePlayAlbum = (album: UserAlbum) => {
    const clean = deduplicateTracks(album.tracks || []);
    if (clean.length > 0) {
      activeQueueRef.current = clean;
      setActiveQueue(clean);
      activeQueueContextRef.current = 'albums';
      setActiveQueueContext('albums');
      setCustomQueueTitle(album.title ? `Album: ${album.title}` : null);
      playTrackInternal(clean[0]);
      showNotification(`${getTranslation(language, 'toast.playingAlbum')}: ${album.title}`);
    }
  };


  const [favorites, setFavorites] = useState<Set<string>>(() => {
    try { return new Set(JSON.parse(localStorage.getItem('soundify_favorites') || '[]')); }
    catch { return new Set(); }
  });
  const favoritesRef = useRef<Set<string>>(favorites);
  useEffect(() => { favoritesRef.current = favorites; }, [favorites]);

  const albumsRef = useRef<UserAlbum[]>(albums);
  useEffect(() => { albumsRef.current = albums; }, [albums]);

  const [activeQueue, setActiveQueue] = useState<Track[]>([]);
  const activeQueueRef = useRef<Track[]>([]);
  useEffect(() => { activeQueueRef.current = activeQueue; }, [activeQueue]);

  const [activeQueueContext, setActiveQueueContext] = useState<string>('library');
  const activeQueueContextRef = useRef<string>('library');
  useEffect(() => { activeQueueContextRef.current = activeQueueContext; }, [activeQueueContext]);
  const [customQueueTitle, setCustomQueueTitle] = useState<string | null>(null);

  // Tracks whether the next song in 'mix' mode should be a brand-new discovery (true)
  // or the next song from the current playlist (false), strictly alternating 1-by-1.
  const mixNextIsNewRef = useRef<boolean>(true);
  const lastPlaylistIndexRef = useRef<number>(0);
  const lockedPlaylistNextRef = useRef<{
    forTrackId: string | null;
    isShuffle: boolean;
    ctx: string;
    track: Track | null;
  }>({ forTrackId: null, isShuffle: false, ctx: '', track: null });

  const isScopedPlaylistContext = (ctx: string): boolean => {
    return ctx === 'local' || ctx === 'favorites' || ctx === 'albums' || ctx === 'artist_mix';
  };

  // Checks if a candidate track is already in any user playlist (Active Queue, Favorites, User Albums, or Local Music)
  const isTrackInUserPlaylists = (title: string, urlOrId?: string): boolean => {
    const normTitle = title.trim().toLowerCase();
    const normId = (urlOrId || '').trim().toLowerCase();

    const matchesTrack = (t: Track) => {
      const tTitle = t.title.trim().toLowerCase();
      const tId = t.id.toLowerCase();
      const tPath = (t.path_or_url || '').toLowerCase();
      if (tTitle === normTitle || tTitle.includes(normTitle) || normTitle.includes(tTitle)) return true;
      if (normId && (tId === normId || tPath === normId || tId.includes(normId))) return true;
      return false;
    };

    if (activeQueueRef.current.some(matchesTrack)) return true;
    if (tracksRef.current.some(t => (t.source === 'local' || favoritesRef.current.has(t.id)) && matchesTrack(t))) return true;
    for (const alb of albumsRef.current) {
      if ((alb.tracks || []).some(matchesTrack)) return true;
    }
    return false;
  };

  const getEffectiveQueue = (): Track[] => {
    if (activeQueueRef.current.length > 0) {
      return activeQueueRef.current;
    }
    const ctx = activeQueueContextRef.current;
    if (ctx === 'local') {
      return deduplicateTracks(tracksRef.current.filter(t => t.source === 'local'));
    }
    if (ctx === 'favorites') {
      return deduplicateTracks(
        [...tracksRef.current, ...playedOnlineTracksRef.current].filter(t => favoritesRef.current.has(t.id))
      );
    }
    if (ctx === 'albums' || ctx === 'artist_mix') {
      return tracksRef.current;
    }
    return displayedTracksRef.current.length > 0 ? displayedTracksRef.current : tracksRef.current;
  };
  const getEffectiveQueueRef = useRef(getEffectiveQueue);
  getEffectiveQueueRef.current = getEffectiveQueue;

  const getNextPlaylistTrack = (cur: Track | null): Track | null => {
    const queue = getEffectiveQueue();
    if (!queue.length) return null;

    const curId = cur?.id || null;
    const curPath = cur?.path_or_url || null;
    const curTitle = cur?.title?.trim().toLowerCase() || null;
    const curArtist = cur?.artist?.trim().toLowerCase() || null;
    const shuf = isShuffleRef.current;
    const ctx = activeQueueContextRef.current;
    const cached = lockedPlaylistNextRef.current;

    if (
      cached.track &&
      cached.forTrackId === curId &&
      cached.isShuffle === shuf &&
      cached.ctx === ctx &&
      queue.some(t => t.id === cached.track!.id || (t.path_or_url && t.path_or_url === cached.track!.path_or_url)) &&
      (queue.length === 1 || cached.track.id !== curId)
    ) {
      return cached.track;
    }

    let picked: Track | null = null;
    if (shuf && queue.length > 1) {
      const remaining = queue.filter(t => t.id !== curId && (!curPath || t.path_or_url !== curPath));
      picked = (remaining.length > 0 ? remaining : queue)[Math.floor(Math.random() * (remaining.length > 0 ? remaining.length : queue.length))];
    } else {
      const idx = cur ? queue.findIndex(t => 
        t.id === cur.id ||
        (curPath && t.path_or_url && t.path_or_url === curPath) ||
        (curTitle && curArtist && t.title.trim().toLowerCase() === curTitle && t.artist.trim().toLowerCase() === curArtist)
      ) : -1;

      if (idx !== -1) {
        lastPlaylistIndexRef.current = idx;
        picked = queue[(idx + 1) % queue.length];
      } else {
        picked = queue[(lastPlaylistIndexRef.current + 1) % queue.length] || queue[0];
      }
    }

    lockedPlaylistNextRef.current = {
      forTrackId: curId,
      isShuffle: shuf,
      ctx,
      track: picked,
    };
    return picked;
  };

  const shouldNextBeNewDiscovery = (): boolean => {
    if (recommendModeRef.current === 'fresh') return true;
    if (recommendModeRef.current === 'mix') {
      const queue = getEffectiveQueue();
      if (!queue.length) return true;
      return mixNextIsNewRef.current;
    }
    return false;
  };

  const getPlaylistModeLabel = (ctx: string): string => {
    if (recommendModeRef.current === 'fresh') return getTranslation(language, 'mode.freshPopup');
    if (recommendModeRef.current === 'mix') {
      return mixNextIsNewRef.current
        ? `${getTranslation(language, 'mode.mixPopup')} • ${getTranslation(language, 'mode.newTrackTag')}`
        : `${getTranslation(language, 'mode.mixPopup')} • ${getTranslation(language, 'mode.playlistTag')}`;
    }
    if (ctx === 'local') return getTranslation(language, 'nav.localMusic');
    if (ctx === 'favorites') return getTranslation(language, 'nav.favorites');
    if (ctx === 'albums') return getTranslation(language, 'nav.myAlbums');
    return getTranslation(language, 'mode.queuePopup');
  };
  const [showVisualizer, setShowVisualizer] = useState(true);
  const [showYoutubeVideo, setShowYoutubeVideo] = useState(false);
  const showYoutubeVideoRef = useRef(false);
  useEffect(() => {
    showYoutubeVideoRef.current = showYoutubeVideo;
  }, [showYoutubeVideo]);
  const localVideoRef = useRef<HTMLVideoElement | null>(null);
  const [hasLocalMp4Video, setHasLocalMp4Video] = useState(false);
  const [localMp4VideoSrc, setLocalMp4VideoSrc] = useState<string | null>(null);
  const [localVideoAspect, setLocalVideoAspect] = useState(16 / 9);

  useEffect(() => {
    let cancelled = false;
    setHasLocalMp4Video(false);
    setLocalVideoAspect(16 / 9);

    if (currentTrack?.source === 'catalog') {
      const videoUrl = currentTrack.video_url || null;
      setHasLocalMp4Video(Boolean(videoUrl));
      setLocalMp4VideoSrc(videoUrl);
      return;
    }

    if (!isLocalVideoCandidate(currentTrack)) {
      setLocalMp4VideoSrc(null);
      return;
    }

    const rawPath = (currentTrack?.path_or_url || '').trim();
    if (!rawPath) {
      setLocalMp4VideoSrc(null);
      return;
    }

    if (rawPath.startsWith('blob:') || /^https?:\/\//i.test(rawPath)) {
      setLocalMp4VideoSrc(rawPath);
      return;
    }

    if (rawPath.startsWith('indexeddb://')) {
      const offlineId = rawPath.slice('indexeddb://'.length);
      setLocalMp4VideoSrc(null);
      getOfflineAudioBlobUrl(offlineId)
        .then((blobUrl) => {
          if (!cancelled) {
            setLocalMp4VideoSrc(blobUrl);
          }
        })
        .catch(() => {
          if (!cancelled) {
            setLocalMp4VideoSrc(null);
          }
        });
      return () => {
        cancelled = true;
      };
    }

    try {
      setLocalMp4VideoSrc(convertFileSrc(rawPath));
    } catch {
      setLocalMp4VideoSrc(null);
    }

    return () => {
      cancelled = true;
    };
  }, [currentTrack?.id, currentTrack?.path_or_url, currentTrack?.source, currentTrack?.video_url]);

  const syncLocalVideoTime = useCallback(() => {
      const el = localVideoRef.current;
      if (!el || !hasLocalMp4Video) return;
  
      // Audio is strictly output by onlineAudioRef/Rodio; <video> stays permanently muted to avoid double audio.
      el.muted = true;
      el.volume = 0;
  
      if (!showYoutubeVideo || !isPlaying) {
        if (!el.paused) el.pause();
        return;
      }
  
      const activeAudio = onlineAudioRef.current;
      const targetTime =
        activeAudio && activeAudio.src && !Number.isNaN(activeAudio.currentTime)
          ? activeAudio.currentTime
          : getPlaybackClock();
  
      if (
        el.readyState >= 1 &&
        Number.isFinite(targetTime) &&
        Math.abs(el.currentTime - targetTime) > 0.35
      ) {
        const clamped = Number.isFinite(el.duration) && el.duration > 0
          ? Math.min(targetTime, Math.max(0, el.duration - 0.05))
          : Math.max(0, targetTime);
        try {
          el.currentTime = clamped;
        } catch {}
      }
  
      if (el.paused) {
        el.play().catch(() => {});
      }
  }, [isPlaying, showYoutubeVideo, hasLocalMp4Video, localMp4VideoSrc]);

  useEffect(() => {
    syncLocalVideoTime();
    return subscribePlaybackClock(() => syncLocalVideoTime());
  }, [syncLocalVideoTime]);
  const [mobileMvRect, setMobileMvRect] = useState<{ top: number; left: number; width: number; height: number } | null>(null);
  type YtWindowCorner = 'top-left' | 'top-right' | 'bottom-left' | 'bottom-right';
  type YtVideoSizeMode = 'normal' | 'expanded' | 'full' | 'fullscreen';
  const [ytWindowCorner, setYtWindowCorner] = useState<YtWindowCorner>(() => {
    try {
      const saved = localStorage.getItem('spytify_yt_window_corner');
      if (saved === 'top-left' || saved === 'top-right' || saved === 'bottom-left' || saved === 'bottom-right') {
        return saved;
      }
    } catch {}
    return 'bottom-right';
  });
  const [ytVideoSizeMode, setYtVideoSizeMode] = useState<YtVideoSizeMode>(() => {
    try {
      const saved = localStorage.getItem('spytify_yt_video_size_mode');
      if (saved === 'normal' || saved === 'expanded' || saved === 'full' || saved === 'fullscreen') return saved;
      return localStorage.getItem('spytify_yt_video_expanded') === 'true' ? 'expanded' : 'normal';
    } catch {
      return 'normal';
    }
  });
  const [ytDragPos, setYtDragPos] = useState<{ x: number; y: number } | null>(null);
  const [showYtHelp, setShowYtHelp] = useState(false);
  const ytHelpAnchorRef = useRef<DOMRect | null>(null);
  const [ytQuality, setYtQuality] = useState(() => {
    try {
      return localStorage.getItem('spytify_yt_quality') || 'default';
    } catch {
      return 'default';
    }
  });
  const ytQualityRef = useRef(ytQuality);
  ytQualityRef.current = ytQuality;
  const [ytCaptionsEnabled, setYtCaptionsEnabled] = useState(() => {
    try {
      return localStorage.getItem('spytify_yt_captions') === '1';
    } catch {
      return false;
    }
  });
  const ytCaptionsEnabledRef = useRef(ytCaptionsEnabled);
  ytCaptionsEnabledRef.current = ytCaptionsEnabled;
  const [ytDragHoverCorner, setYtDragHoverCorner] = useState<YtWindowCorner | null>(null);
  const ytDragRef = useRef<{
    startMouseX: number;
    startMouseY: number;
    startLeft: number;
    startTop: number;
    width: number;
    height: number;
    moved: boolean;
  } | null>(null);
  const ytDragCleanupRef = useRef<(() => void) | null>(null);
  useEffect(() => () => { ytDragCleanupRef.current?.(); }, []);

  // Spytify Connect state (WebRTC Live Stream to iPhone & Supabase Remote Control)
  // Host is ONLY available on Desktop Tauri App (Rust core backend)
  const isTauriApp = typeof window !== 'undefined' && Boolean((window as any).__TAURI_INTERNALS__) && !Boolean((window as any).__TAURI_WEB_SHIM__);
  const [isConnectHostActive, setIsConnectHostActive] = useState(false);
  const isConnectHostActiveRef = useRef(isConnectHostActive);
  isConnectHostActiveRef.current = isConnectHostActive;
  const [isConnectClientActive, setIsConnectClientActive] = useState(false);
  const [isHostOnline, setIsHostOnline] = useState(false);
  const [isConnectModalOpen, setIsConnectModalOpen] = useState(false);
  const [isKaraokeModalOpen, setIsKaraokeModalOpen] = useState(false);
  isKaraokeModalOpenRef.current = isKaraokeModalOpen;
  const [isQueueModalOpen, setIsQueueModalOpen] = useState(false);
  const [isWebProfileSettingsOpen, setIsWebProfileSettingsOpen] = useState(false);
  const [isWebRemoteOpen, setIsWebRemoteOpen] = useState(false);

  useEffect(() => {
    if (!isWebProfileSettingsOpen) return;
    const handleEsc = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setIsWebProfileSettingsOpen(false);
      }
    };
    window.addEventListener('keydown', handleEsc);
    return () => window.removeEventListener('keydown', handleEsc);
  }, [isWebProfileSettingsOpen]);
  const [remoteQueue, setRemoteQueue] = useState<Track[]>([]);
  const [connectPlaybackTarget, setConnectPlaybackTarget] = useState<'desktop'>('desktop');
  const connectPlaybackTargetRef = useRef<'desktop'>('desktop');
  connectPlaybackTargetRef.current = connectPlaybackTarget;
  const remoteSeekTimestampRef = useRef<number>(0);
  const remoteSeekCooldownRef = useRef<number>(0);
  const mobileSeekTargetRef = useRef<number | null>(null);
  const desktopSeekCooldownRef = useRef<{ targetTime: number; expiresAt: number } | null>(null);
  const mobileVolumeCooldownRef = useRef<number>(0);
  const [connectHostName, setConnectHostName] = useState('Spytify Desktop');
  const [lanStreamBaseUrl, setLanStreamBaseUrl] = useState<string | null>(null);
  const lanStreamBaseUrlRef = useRef<string | null>(null);
  lanStreamBaseUrlRef.current = lanStreamBaseUrl;

  // Playback Rate & Audio FX: Normal (1.0x), Nightcore (1.2x), Slowed + Reverb (0.85x)
  const [playbackRate, setPlaybackRate] = useState<number>(() => {
    const saved = localStorage.getItem('spytify_playback_rate');
    const parsed = saved ? parseFloat(saved) : 1.0;
    return isNaN(parsed) || parsed < 0.5 || parsed > 2.0 ? 1.0 : parsed;
  });
  const playbackRateRef = useRef(playbackRate);
  playbackRateRef.current = playbackRate;

  const [audioFxPreset, setAudioFxPreset] = useState<'normal' | 'nightcore' | 'slowed'>(() => {
    const saved = localStorage.getItem('spytify_audio_fx_preset');
    return (saved === 'nightcore' || saved === 'slowed') ? saved : 'normal';
  });
  const audioFxPresetRef = useRef(audioFxPreset);
  audioFxPresetRef.current = audioFxPreset;

  // HTMLMediaElement resets playbackRate to defaultPlaybackRate whenever a new
  // src/load() is set. Keep Nightcore/Slowed active for every local/downloaded
  // source by applying both values and the matching pitch-preservation mode.
  const applyPlaybackRateToAudio = useCallback((audio: HTMLAudioElement | null | undefined) => {
    if (!audio) return;
    const rate = playbackRateRef.current;
    const preservePitch = audioFxPresetRef.current === 'normal';
    try {
      audio.defaultPlaybackRate = rate;
      audio.playbackRate = rate;
      (audio as any).preservesPitch = preservePitch;
      (audio as any).webkitPreservesPitch = preservePitch;
      (audio as any).mozPreservesPitch = preservePitch;
    } catch {}
  }, []);

  // Desktop Mini Bar Mode (Resizes main window down to a sleek floating bar without titlebar)
  const [isDesktopMiniBar, setIsDesktopMiniBar] = useState(false);
  const preMiniBarSizeRef = useRef<{ width: number; height: number } | null>((() => {
    try {
      const saved = typeof window !== 'undefined' ? localStorage.getItem('spytify_pre_minibar_size') : null;
      if (saved) return JSON.parse(saved);
    } catch {}
    return null;
  })());
  const preMiniBarWasMaximizedRef = useRef<boolean>(false);

  // Track window dimensions to auto-switch into DesktopMiniBar when manually shrunk down by mouse
  const [windowHeight, setWindowHeight] = useState(() => (typeof window !== 'undefined' ? window.innerHeight : 800));
  const [windowWidth, setWindowWidth] = useState(() => (typeof window !== 'undefined' ? window.innerWidth : 1200));

  useEffect(() => {
    const handleResize = () => {
      setWindowHeight(window.innerHeight);
      setWindowWidth(window.innerWidth);
      if (!isDesktopMiniBar && window.innerWidth >= 1040 && window.innerHeight >= 640) {
        preMiniBarSizeRef.current = { width: window.innerWidth, height: window.innerHeight };
        try {
          localStorage.setItem('spytify_pre_minibar_size', JSON.stringify(preMiniBarSizeRef.current));
        } catch {}
      }
    };
    window.addEventListener('resize', handleResize);
    return () => window.removeEventListener('resize', handleResize);
  }, [isDesktopMiniBar]);

  // Enforce comfortable minimum window size on Tauri Desktop startup so all player/header icons remain visible
  useEffect(() => {
    if (!isTauriApp || isDesktopMiniBar) return;
    let cancelled = false;
    (async () => {
      try {
        const { getCurrentWindow } = await import('@tauri-apps/api/window');
        const { LogicalSize } = await import('@tauri-apps/api/dpi');
        if (cancelled) return;
        const win = getCurrentWindow();
        await win.setMinSize(new LogicalSize(1040, 640));
        const isMax = await win.isMaximized();
        if (!isMax && !cancelled) {
          const factor = await win.scaleFactor();
          const outer = await win.outerSize();
          const logical = outer.toLogical(factor);
          if (logical.width < 1040 || logical.height < 640) {
            await win.setSize(
              new LogicalSize(
                Math.max(1040, Math.round(logical.width)),
                Math.max(640, Math.round(logical.height))
              )
            );
          }
        }
      } catch {}
    })();
    return () => {
      cancelled = true;
    };
  }, [isTauriApp]);

  const isWindowShrunkToMini = windowHeight > 0 && windowHeight <= 140;
  const effectiveIsMiniBar = isDesktopMiniBar || isWindowShrunkToMini;

  // Auto-launch Interactive Onboarding Tour on fresh install, each app update, or when enabled in Settings
  useEffect(() => {
    if (showSplash || isWebSpyJamOnly || effectiveIsMiniBar) return;
    if (isWhatsNewOpen || isUpdateModalOpen || isAuthModalOpen) return;
    if (hasAutoTriggeredOnboardingRef.current) return;

    try {
      const explicitAuto = localStorage.getItem(ONBOARDING_AUTO_SHOW_KEY);
      const seenVersion = localStorage.getItem(ONBOARDING_SEEN_VERSION_KEY);
      const shouldShow =
        explicitAuto === 'false'
          ? false
          : explicitAuto === 'true' || seenVersion !== CURRENT_VERSION;

      if (!shouldShow) return;

      hasAutoTriggeredOnboardingRef.current = true;
      const timer = window.setTimeout(() => {
        setIsOnboardingOpen(true);
      }, 450);
      return () => window.clearTimeout(timer);
    } catch {}
  }, [
    showSplash,
    isWebSpyJamOnly,
    effectiveIsMiniBar,
    isWhatsNewOpen,
    isUpdateModalOpen,
    isAuthModalOpen,
  ]);

  // Floating Always-on-Top Mini Player Widget (Picture-in-Picture & Tauri Mini Window)
  const [isMiniWidget, setIsMiniWidget] = useState(false);
  const [pipContainer, setPipContainer] = useState<HTMLElement | null>(null);
  const pipWindowRef = useRef<Window | null>(null);
  const miniActionHandlersRef = useRef<{
    togglePlay: () => void;
    next: () => void;
    prev: () => void;
    seek: (t: number) => void;
  }>({
    togglePlay: () => {},
    next: () => {},
    prev: () => {},
    seek: () => {},
  });

  useEffect(() => {
    if (!isMobilePlayerOpen) {
      setMobileMvRect(null);
      return;
    }
    const updateRect = () => {
      const el = document.getElementById('mobile-cover-art-slot');
      if (el) {
        const r = el.getBoundingClientRect();
        if (r.width > 0 && r.height > 0) {
          setMobileMvRect({ top: r.top, left: r.left, width: r.width, height: r.height });
        }
      }
    };
    updateRect();

    // Smooth frame-by-frame synchronization during CSS transition (450ms)
    let animId: number | null = null;
    const animStart = performance.now();
    const tick = () => {
      updateRect();
      if (performance.now() - animStart < 450) {
        animId = requestAnimationFrame(tick);
      }
    };
    tick();

    const el = document.getElementById('mobile-cover-art-slot');
    let ro: ResizeObserver | null = null;
    if (el && typeof ResizeObserver !== 'undefined') {
      ro = new ResizeObserver(() => {
        updateRect();
      });
      ro.observe(el);
    }
    window.addEventListener('resize', updateRect);
    window.addEventListener('orientationchange', updateRect);
    return () => {
      if (animId) cancelAnimationFrame(animId);
      ro?.disconnect();
      window.removeEventListener('resize', updateRect);
      window.removeEventListener('orientationchange', updateRect);
    };
  }, [isMobilePlayerOpen, showYoutubeVideo]);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);
  const [ytVideoId1, setYtVideoId1] = useState<string | null>(null);
  const [ytVideoId2, setYtVideoId2] = useState<string | null>(null);
  const [ytIframeSrc1, setYtIframeSrc1] = useState<string | null>(null);
  const [ytIframeSrc2, setYtIframeSrc2] = useState<string | null>(null);
  // Dual-channel SoundCloud players for seamless Crossfade overlap
  const [scTrackUrl1, setScTrackUrl1] = useState<string | null>(null);
  const [scTrackUrl2, setScTrackUrl2] = useState<string | null>(null);
  const scIframe1Ref = useRef<HTMLIFrameElement | null>(null);
  const scIframe2Ref = useRef<HTMLIFrameElement | null>(null);
  const activeScChannelRef = useRef<1 | 2>(1);
  const scTrackUrl = activeScChannelRef.current === 1 ? scTrackUrl1 : scTrackUrl2;
  const setScTrackUrl = (url: string | null) => {
    if (activeScChannelRef.current === 1) setScTrackUrl1(url);
    else setScTrackUrl2(url);
  };

  // Spotify-style Equal-Power Crossfade State
  const [crossfadeDuration, setCrossfadeDuration] = useState<number>(() => {
    try {
      const saved = localStorage.getItem('spytify_crossfade_duration');
      return saved !== null ? Number(saved) : 5; // Default 5s like Spotify!
    } catch {
      return 5;
    }
  });
  const crossfadeDurationRef = useRef<number>(crossfadeDuration);
  useEffect(() => {
    crossfadeDurationRef.current = crossfadeDuration;
    try {
      localStorage.setItem('spytify_crossfade_duration', String(crossfadeDuration));
    } catch {}
  }, [crossfadeDuration]);

  const [isCrossfading, setIsCrossfading] = useState<boolean>(false);
  const crossfadeActiveRef = useRef<boolean>(false);
  const crossfadeRemainingSecsRef = useRef<number | null>(null);
  const crossfadeTimerRef = useRef<ReturnType<typeof setInterval> | null>(null);

  // Dual-channel YouTube players
  const ytIframe1Ref = useRef<HTMLIFrameElement | null>(null);
  const ytIframe2Ref = useRef<HTMLIFrameElement | null>(null);
  const [activeYtChannel, setActiveYtChannel] = useState<1 | 2>(1);
  const activeYtChannelRef = useRef<1 | 2>(1);
  const ytIframeRef = useRef<HTMLIFrameElement | null>(null);
  const ytIframeReady1Ref = useRef(false);
  const ytIframeReady2Ref = useRef(false);
  const ytIframeSrc1Ref = useRef<string | null>(null);
  const ytIframeSrc2Ref = useRef<string | null>(null);
  ytIframeSrc1Ref.current = ytIframeSrc1;
  ytIframeSrc2Ref.current = ytIframeSrc2;
  const latestYtVideoId1Ref = useRef<string | null>(null);
  const latestYtVideoId2Ref = useRef<string | null>(null);
  latestYtVideoId1Ref.current = ytVideoId1;
  latestYtVideoId2Ref.current = ytVideoId2;
  const ytLoadTimersRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const ytLastSwitchAtRef = useRef<number>(0);
  const ytExpectStartNearZeroRef = useRef<boolean>(false);
  const ytConfirmedVideoId1Ref = useRef<string | null>(null);
  const ytConfirmedVideoId2Ref = useRef<string | null>(null);
  const scLastSwitchAtRef = useRef<number>(0);
  const scHasStartedPlayingRef = useRef<boolean>(false);

  const ytVideoId = activeYtChannel === 1 ? ytVideoId1 : ytVideoId2;
  const setYtVideoId = (vid: string | null) => {
    if (activeYtChannelRef.current === 1) {
      latestYtVideoId1Ref.current = vid;
      setYtVideoId1(vid);
    } else {
      latestYtVideoId2Ref.current = vid;
      setYtVideoId2(vid);
    }
  };

  const ytUnavailableTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const ytUnavailableRetryTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const ytHasStartedPlayingRef = useRef(false);
  const ytMusicFallbackActiveRef = useRef(false);
  const ytMusicFallbackTriedRef = useRef(false);
  const playSessionIdRef = useRef(0);
  const lastEndedSessionIdRef = useRef(-1);
  const originalYtVideoIdRef = useRef<string | null>(null);
  const triedYtVideoIdsRef = useRef<Set<string>>(new Set());
  const blockedYtVideoIdsRef = useRef<Set<string>>(new Set());
  const verifiedYtPlayableIdsRef = useRef<Set<string>>(new Set());
  const preloadedYtStreamsRef = useRef<Map<string, { streamUrl: string; proxyUrl?: string | null; directUrl?: string | null; durationSecs: number; resolvedVideoId?: string; cachedAt?: number }>>(new Map());
  const prevalidatingIdsRef = useRef<Set<string>>(new Set());
  const prevalidateTrackForSeamlessSwitchRef = useRef<(candidate: Track | null | undefined) => Promise<void>>(async () => {});
  const ytProbeIframeRef = useRef<HTMLIFrameElement | null>(null);
  const [ytProbeVideoId, setYtProbeVideoId] = useState<string | null>(null);
  const ytProbeQueueRef = useRef<Promise<unknown>>(Promise.resolve());
  const ytRecoveringSessionRef = useRef<number | null>(null);
  const ytBufferingExtendedRef = useRef(false);
  const consecutiveAutoSkipsRef = useRef(0);
  const lastAutoSkipTimestampRef = useRef(0);
  const handleYouTubeBlockedOrStalledRef = useRef<(track: Track) => void>(() => {});
  const handleToggleYoutubeVideoRef = useRef<() => Promise<void>>(async () => {});
  const resolvedAltYtVideoIdRef = useRef<string | null>(null);
  const pendingYtSeekRef = useRef<number | null>(null);
  const ytVideoToggleResolvingRef = useRef(false);
  const ytMvHandoffActiveRef = useRef(false);
  const ytMvHandoffSessionRef = useRef(0);
  const ytMvHandoffTimeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const ytMvHandoffFadeTimerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const [isYtMvBuffering, setIsYtMvBuffering] = useState(false);
  const lastSearchResultsRef = useRef<SearchResult[]>([]);

  // Dual-channel HTML5 audio elements
  const onlineAudio1Ref = useRef<HTMLAudioElement | null>(null);
  const onlineAudio2Ref = useRef<HTMLAudioElement | null>(null);
  const activeAudioChannelRef = useRef<1 | 2>(1);
  const onlineAudioRef = useRef<HTMLAudioElement | null>(null);
  const connectAudioRef = useRef<HTMLAudioElement | null>(null);
  const currentTrackRef = useRef<Track | null>(null);
  const isPlayingRef = useRef(false);
  const tracksRef = useRef<Track[]>([]);
  const displayedTracksRef = useRef<Track[]>([]);
  const currentUserRef = useRef<User | null>(null);
  const repeatModeRef = useRef<'all' | 'one' | 'off'>('all');
  const recommendModeRef = useRef<'fresh' | 'mix' | 'off'>('fresh');
  const isShuffleRef = useRef(false);
  const playStartTimestampRef = useRef<number | null>(null);
  const accumulatedTimeRef = useRef<number>(0);

  // Set of all track titles & IDs already listened to (persisted from SQLite & session)
  const listenedHistoryTitlesRef = useRef<Set<string>>(new Set());

  // Next Track Floating Pop-up state & timer
  interface NextTrackPopupData {
    title: string;
    artist: string;
    thumbnail?: string;
    source: string;
    modeLabel: string;
    isCountdown?: boolean;
    remainingSecs?: number;
    alternatives?: Track[];
  }
  const [nextTrackPopup, setNextTrackPopup] = useState<NextTrackPopupData | null>(null);
  const [isAiLoadingNext, setIsAiLoadingNext] = useState<boolean>(false);
  const [isNextTrackPopupCollapsed, setIsNextTrackPopupCollapsed] = useState<boolean>(() => {
    try {
      return typeof window !== 'undefined' && window.innerWidth < 640;
    } catch {
      return false;
    }
  });
  const nextTrackPopupTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const endOfTrackPopupShownForRef = useRef<string | null>(null);
  const initialAiSeeds = useMemo(() => getLanguageAiSeeds(language), [language]);
  const preloadedNextTrackRef = useRef<Track | null>(initialAiSeeds[0] || null);
  const [preloadedNextTrack, setPreloadedNextTrack] = useState<Track | null>(() => initialAiSeeds[0] || null);
  const preloadedAlternativesRef = useRef<Track[]>(initialAiSeeds.slice(1, 11));
  const [preloadedAlternatives, setPreloadedAlternatives] = useState<Track[]>(() => initialAiSeeds.slice(1, 11));
  const [isNextTrackPopupEnabled, setIsNextTrackPopupEnabled] = useState<boolean>(() => {
    return localStorage.getItem('spytify_next_popup_enabled') !== 'false';
  });
  const isNextTrackPopupEnabledRef = useRef(isNextTrackPopupEnabled);
  useEffect(() => {
    isNextTrackPopupEnabledRef.current = isNextTrackPopupEnabled;
  }, [isNextTrackPopupEnabled]);

  // Queue Button Action Mode ('queue' = open QueueModal | 'smart_dj_popup' = toggle Smart DJ popup)
  const [queueButtonMode, setQueueButtonMode] = useState<'queue' | 'smart_dj_popup'>(() => {
    try {
      return (localStorage.getItem('spytify_queue_button_mode') as 'queue' | 'smart_dj_popup') || 'queue';
    } catch {
      return 'queue';
    }
  });

  const handleUpdateQueueButtonMode = useCallback((mode: 'queue' | 'smart_dj_popup') => {
    setQueueButtonMode(mode);
    try {
      localStorage.setItem('spytify_queue_button_mode', mode);
    } catch {}
  }, []);

  const handleToggleQueueButtonMode = useCallback(() => {
    setQueueButtonMode(prev => {
      const next = prev === 'queue' ? 'smart_dj_popup' : 'queue';
      try {
        localStorage.setItem('spytify_queue_button_mode', next);
      } catch {}
      return next;
    });
  }, []);

  const isSkippingRef = useRef(false);
  const playbackHistoryStackRef = useRef<Track[]>([]);
  const playbackForwardStackRef = useRef<Track[]>([]);

  const checkIsLiveTrack = (t: Track | null): boolean => isTrackLiveBroadcast(t);

  const buildImmediatePopupData = (): NextTrackPopupData | null => {
    const allList = getEffectiveQueue();
    const cur = currentTrackRef.current;
    const fallbackNext = getNextPlaylistTrack(cur);
    const useNewDiscovery = shouldNextBeNewDiscovery();

    // In new discovery (Fresh) mode, prioritize preloaded discovery track,
    // but seamlessly fall back to queue/playlist next track so the popup never vanishes
    const nextToUse = useNewDiscovery
      ? (preloadedNextTrackRef.current || fallbackNext)
      : (fallbackNext || preloadedNextTrackRef.current);
    if (!nextToUse || (cur && nextToUse.id === cur.id)) return null;

    const altList = (useNewDiscovery && preloadedAlternativesRef.current.length > 0)
      ? preloadedAlternativesRef.current.slice(0, 10)
      : allList.filter(t => t.id !== cur?.id && t.id !== nextToUse.id).slice(0, 10);

    return {
      title: nextToUse.title,
      artist: nextToUse.artist,
      thumbnail: nextToUse.cover_art || undefined,
      source: nextToUse.source,
      modeLabel: getPlaylistModeLabel(activeQueueContextRef.current),
      isCountdown: false,
      alternatives: altList,
    };
  };

  const handleToggleNextTrackPopupEnabled = () => {
    setIsNextTrackPopupEnabled(prev => {
      const next = !prev;
      isNextTrackPopupEnabledRef.current = next;
      localStorage.setItem('spytify_next_popup_enabled', String(next));
      if (!next) {
        setNextTrackPopup(null);
        setIsAiLoadingNext(false);
        showNotification(getTranslation(language, 'popup.disabledToast'));
      } else {
        setIsNextTrackPopupCollapsed(false);
        const immediateData = buildImmediatePopupData();
        if (immediateData) {
          setNextTrackPopup(immediateData);
        } else if (currentTrackRef.current) {
          setIsAiLoadingNext(true);
          fetchUpcomingForTrack(currentTrackRef.current);
        } else {
          setNextTrackPopup({
            title: 'AI Smart DJ Ready',
            artist: 'Spytify Intelligence',
            source: 'youtube',
            modeLabel: getTranslation(language, 'mode.freshPopup'),
            isCountdown: false,
            alternatives: [],
          });
        }
        showNotification(getTranslation(language, 'popup.enabledToast'));
      }
      return next;
    });
  };

  const currentTimeRef = useRef(0);
  const durationRef = useRef(0);
useEffect(() => subscribePlaybackClock(seconds => { currentTimeRef.current = seconds; }), []);
  useEffect(() => { durationRef.current = duration; }, [duration]);

  const triggerNextTrackPopup = (track: Track, modeLabel?: string) => {
    if (!isNextTrackPopupEnabledRef.current) return;
    setNextTrackPopup({
      title: track.title,
      artist: track.artist,
      thumbnail: track.cover_art || undefined,
      source: track.source,
      modeLabel: modeLabel || (
        recommendModeRef.current === 'fresh' ? getTranslation(language, 'mode.freshPopup') :
        recommendModeRef.current === 'mix' ? getTranslation(language, 'mode.mixPopup') :
        getTranslation(language, 'mode.queuePopup')
      ),
      isCountdown: false,
      alternatives: preloadedAlternativesRef.current.slice(0, 10),
    });
  };

  // Keep refs in sync synchronously during render so useMemo/useEffect always see latest state
  currentTrackRef.current = currentTrack;
  isPlayingRef.current = isPlaying;
  tracksRef.current = tracks;
  currentUserRef.current = currentUser;
  repeatModeRef.current = repeatMode;
  recommendModeRef.current = recommendMode;
  isShuffleRef.current = isShuffle;
  activeQueueRef.current = activeQueue;
  activeQueueContextRef.current = activeQueueContext;
  favoritesRef.current = favorites;
  albumsRef.current = albums;

  // Load history from SQLite to seed listenedHistoryTitlesRef
  useEffect(() => {
    const targetUserId = currentUser?.id || 'guest_spy';
    invoke<any[]>('db_get_history', { userId: targetUserId, limit: 300 })
      .then(hist => {
        if (hist && Array.isArray(hist)) {
          hist.forEach(h => {
            if (h.track_title) listenedHistoryTitlesRef.current.add(h.track_title.trim().toLowerCase());
            if (h.track_id) listenedHistoryTitlesRef.current.add(h.track_id.toLowerCase());
            if (h.path_or_url) listenedHistoryTitlesRef.current.add(h.path_or_url.toLowerCase());
          });
        }
      })
      .catch(() => {});
  }, [currentUser]);


  // Pre-fetch AI Mix recommendations on initial app startup (when !currentTrack)
  // or when language changes, and switch to normal Next Track pre-fetching once a track starts playing
  useEffect(() => {
    if (!currentTrack) {
      const initialAiMixSeeds: Track[] = getLanguageAiSeeds(language);
      const popupModeLabel = getLanguageAiPopupLabel(language);

      // Immediately show AI Mix popup tailored to selected language
      preloadedNextTrackRef.current = initialAiMixSeeds[0];
      setPreloadedNextTrack(initialAiMixSeeds[0]);
      preloadedAlternativesRef.current = initialAiMixSeeds.slice(1, 11);
      setPreloadedAlternatives(initialAiMixSeeds.slice(1, 11));

      if (isNextTrackPopupEnabledRef.current && !isTrayModeRef.current) {
        const topPick = initialAiMixSeeds[0];
        const alts = initialAiMixSeeds.slice(1, 11);
        setNextTrackPopup({
          title: topPick.title,
          artist: topPick.artist,
          thumbnail: topPick.cover_art || undefined,
          source: topPick.source,
          modeLabel: popupModeLabel,
          isCountdown: false,
          alternatives: alts,
        });
      }

      return;
    }
    endOfTrackPopupShownForRef.current = null;
  }, [currentTrack, language]);

  const fetchUpcomingReqIdRef = useRef(0);

  const fetchUpcomingForTrack = async (targetTrack: Track) => {
    const reqId = ++fetchUpcomingReqIdRef.current;
    setIsAiLoadingNext(true);

    try {
      const related = await invoke<SearchResult[]>('get_related_tracks', {
        title: targetTrack.title,
        artist: targetTrack.artist,
      });

      if (reqId !== fetchUpcomingReqIdRef.current) return;

      if (related && related.length > 0) {
        const curTitleLower = targetTrack.title.toLowerCase().trim();
        const curArtistLower = (targetTrack.artist || '').toLowerCase().trim();
        const curUrl = (targetTrack.path_or_url || '').toLowerCase().trim();
        const curId = targetTrack.id.toLowerCase().trim();

        const allowLong = isLongFormMusicTrack(targetTrack) || (targetTrack.duration_secs || 0) > 600;

        // Rust core orders related candidates (same artist / long-form / music signal / playlist match).
        const nativeScoredRelated = await scoreRelatedTracksNative({
          target: targetTrack,
          candidates: related,
          userTracks: [
            ...activeQueueRef.current,
            ...tracksRef.current.filter(t => t.source === 'local' || favoritesRef.current.has(t.id)),
            ...albumsRef.current.flatMap(alb => alb.tracks || []),
          ],
          allowLong,
          recommendModeMix: recommendModeRef.current === 'mix',
        });

        // 1. Filter out the exact track currently playing & any non-music videos
        const validRelated = related.filter(r => {
          if (!isLikelyMusicTrack(r, { allowLongDuration: allowLong })) return false;
          const rTitle = r.title.toLowerCase().trim();
          const rUrl = (r.url_or_id || '').toLowerCase().trim();
          if (curUrl && rUrl === curUrl) return false;
          if (curId && (curId === rUrl || curId.includes(rUrl))) return false;
          if (rTitle === curTitleLower) return false;
          return true;
        });

        // 2. Intelligent Scoring: Prioritize Same Artist + Same Genre + Music Signals + User Preferences
        const scored = validRelated.map(r => {
          let score = 0;
          if (isSameArtistName(targetTrack.artist, r.artist)) {
            score += 100;
          }
          if (allowLong && isLongFormMusicTrack(r)) {
            score += 30;
          }
          if (hasMusicSignal(r)) {
            score += 20;
          }
          if (recommendModeRef.current === 'mix' && isTrackInUserPlaylists(r.title, r.url_or_id)) {
            score += 50;
          }
          return { item: r, score };
        });

        // Sort by relevance score descending so same-artist & matching-genre tracks lead
        scored.sort((a, b) => b.score - a.score);

        let candidates = scored.map(({ item: r }): Track => ({
          id: `${r.source}_rec_${Date.now()}_${Math.random().toString(36).substring(2, 6)}`,
          title: r.title,
          artist: r.artist,
          album: r.album || (isSameArtistName(targetTrack.artist, r.artist) ? 'Cùng nghệ sĩ' : 'Cùng thể loại • Smart DJ'),
          duration_secs: r.duration_secs || 210,
          path_or_url: r.url_or_id,
          cover_art: r.thumbnail,
          source: r.source,
        }));

        // Prefer the Rust ordering when available; JS scoring stays as fallback.
        if (nativeScoredRelated && nativeScoredRelated.length > 0) {
          const candidateKey = (title?: string, url?: string) =>
            `${(url || '').toLowerCase()}|${(title || '').toLowerCase()}`;
          const byKey = new Map(candidates.map(c => [candidateKey(c.title, c.path_or_url), c]));
          const reordered = nativeScoredRelated
            .map(r => byKey.get(candidateKey(r?.title, r?.url_or_id)))
            .filter((track): track is Track => Boolean(track));
          if (reordered.length > 0) candidates = reordered;
        }

        if (candidates.length > 0) {
          preloadedNextTrackRef.current = candidates[0];
          setPreloadedNextTrack(candidates[0]);
          preloadedAlternativesRef.current = candidates.slice(1, 11);
          setPreloadedAlternatives(candidates.slice(1, 11));

          // Populate activeQueue with same-artist & related-genre music when playing from Search or single track
          if (
            !isScopedPlaylistContext(activeQueueContextRef.current) &&
            (activeQueueContextRef.current === 'search' || activeQueueRef.current.length <= 1)
          ) {
            const relatedQueue = deduplicateTracks([targetTrack, ...candidates.slice(0, 15)]);
            activeQueueRef.current = relatedQueue;
            setActiveQueue(relatedQueue);
          }
          if (isNextTrackPopupEnabledRef.current && !isTrayModeRef.current) {
            const popupLabel = recommendModeRef.current === 'fresh'
              ? getTranslation(language, 'mode.freshPopup')
              : recommendModeRef.current === 'mix'
                ? getTranslation(language, 'mode.mixPopup')
                : getTranslation(language, 'mode.queuePopup');

            setNextTrackPopup({
              title: candidates[0].title,
              artist: candidates[0].artist,
              thumbnail: candidates[0].cover_art || undefined,
              source: candidates[0].source,
              modeLabel: popupLabel,
              isCountdown: false,
              alternatives: candidates.slice(1, 11),
            });
          }
        } else if (isNextTrackPopupEnabledRef.current && !isTrayModeRef.current) {
          const fallback = buildImmediatePopupData();
          if (fallback) setNextTrackPopup(fallback);
        }
      }
    } catch (err) {
      console.error('Error prefetching upcoming songs:', err);
    } finally {
      if (reqId === fetchUpcomingReqIdRef.current) {
        setIsAiLoadingNext(false);
      }
    }
  };

  const applyUserTheme = (userId: string, cloudThemeMode?: 'dark' | 'light', cloudAccentColor?: string) => {
    // 1. Theme Mode (Dark / Light)
    const userTheme = cloudThemeMode || (localStorage.getItem(`spytify_theme_mode_${userId}`) as 'dark' | 'light' | null);
    const userHasChosenV133Theme = localStorage.getItem('spytify_theme_user_chosen_v133') === '1';
    const shouldApplyUserTheme = Boolean(
      userTheme && (userTheme === 'dark' || userTheme === 'light') && (userHasChosenV133Theme || seasonalTheme !== 'christmas')
    );
    const resolvedMode: 'dark' | 'light' = shouldApplyUserTheme && userTheme ? userTheme : themeMode;
    if (shouldApplyUserTheme && userTheme) {
      setThemeMode(userTheme);
      localStorage.setItem('spytify_theme_mode', userTheme);
      localStorage.setItem(`spytify_theme_mode_${userId}`, userTheme);
    }
    // 2. Accent Color
    const userColor = cloudAccentColor || localStorage.getItem(`spytify_accent_color_${userId}`);
    if (userColor && userColor.startsWith('#')) {
      setAccentColor(userColor);
      localStorage.setItem('spytify_accent_color', userColor);
      localStorage.setItem(`spytify_accent_color_${userId}`, userColor);
      document.documentElement.style.setProperty('--accent-color', getReadableAccentColor(userColor, resolvedMode));
    }
  };

  // Verify whether a signed-in user has valid Email, Username, Display Name & Password
  const verifyAccountCredentialsSetup = useCallback(async (user: User) => {
    try {
      const creds = await invoke<[string, string] | null>('auth_get_credentials', { userId: user.id }).catch(() => null);
      const localHasPassword = Boolean(creds && isRealPasswordHash(creds[0]));
      let status: Awaited<ReturnType<typeof cloudGetAccountSecurityStatus>> = null;

      if (isSupabaseConfigured()) {
        status = await cloudGetAccountSecurityStatus(user.id);
        if (status && (status.username || status.displayName || status.email)) {
          setCurrentUser(prev =>
            prev && prev.id === user.id
              ? {
                  ...prev,
                  username: status?.username || prev.username,
                  display_name: status?.displayName || prev.display_name,
                  email: status?.email || prev.email,
                }
              : prev
          );
        }
      }

      const effectiveUsername = status?.username || user.username;
      const effectiveDisplayName = status?.displayName || user.display_name;
      const effectiveEmail = status?.email || user.email || null;
      const hasPassword = Boolean(localHasPassword || status?.hasPassword);

      const needsEmail = !hasValidEmail(effectiveEmail);
      const needsUsername = !isValidUsername(effectiveUsername);
      const needsDisplayName = !isValidDisplayName(effectiveDisplayName);
      const needsPassword = !hasPassword;

      if (!needsPassword && !needsEmail && !needsUsername && !needsDisplayName) {
        return;
      }

      const enrichedUser: User = {
        ...user,
        username: effectiveUsername || user.username,
        display_name: effectiveDisplayName || user.display_name,
        email: effectiveEmail,
      };
      setMustSetupRequirements({ needsEmail, needsUsername, needsDisplayName, needsPassword });
      setMustSetupCredentialsUser(enrichedUser);
      setIsAuthModalOpen(true);
    } catch {}
  }, []);

  // ─── RESTORE USER SESSION FROM SQLITE ──────────────────────────────────────
  useEffect(() => {
    const savedUserId = localStorage.getItem('spytify_active_user_id') || localStorage.getItem('soundify_active_user_id');
    if (savedUserId && savedUserId.trim() && savedUserId !== 'null' && savedUserId !== 'undefined') {
      invoke<User | null>('auth_get_current_user', { userId: savedUserId.trim() })
        .then(user => {
          if (user) {
            let hydratedUser = user;
            try {
              const savedDisplayName = localStorage.getItem(`spytify_user_display_name_${user.id}`);
              const savedBanner = localStorage.getItem(`spytify_user_banner_${user.id}`);
              const savedBannerColor = localStorage.getItem(`spytify_user_banner_color_${user.id}`);
              hydratedUser = {
                ...user,
                ...(savedDisplayName && savedDisplayName.trim() ? { display_name: savedDisplayName.trim() } : {}),
                ...(savedBanner ? { banner: savedBanner } : {}),
                ...(savedBannerColor ? { banner_color: savedBannerColor } : {}),
              };
            } catch {}
            setCurrentUser(hydratedUser);
            applyUserTheme(user.id);
            try {
              localStorage.setItem('spytify_active_user_id', user.id);
              localStorage.setItem('soundify_active_user_id', user.id);
            } catch {}
            loadFavoritesFromDb(user.id);
            verifyAccountCredentialsSetup(user);

            // Backfill Google avatar if local user has empty avatar
            if (!user.avatar || !user.avatar.trim()) {
              const sb = getSupabaseClient();
              sb?.auth.getSession().then(async ({ data }) => {
                const sess = data?.session;
                if (sess?.user?.email && (!user.email || sess.user.email.toLowerCase() === user.email.toLowerCase())) {
                  const gAvatar = await extractGoogleAvatarFromSessionUser(sess.user, sess.provider_token);
                  if (gAvatar && currentUserRef.current?.id === user.id) {
                    setCurrentUser(prev => prev ? { ...prev, avatar: gAvatar } : null);
                    invoke('auth_update_avatar', { userId: user.id, avatar: gAvatar }).catch(() => {});
                    cloudSyncPush(user.id, { avatar: gAvatar }).catch(() => {});
                  }
                }
              }).catch(() => {});
            }

            // Ensure Supabase Cloud has credentials & updated data
            if (isSupabaseConfigured()) {
              invoke<[string, string] | null>('auth_get_credentials', { userId: user.id })
                .then(creds => {
                  if (creds) {
                    cloudRegisterUser(user, user.email || null, creds[0], creds[1]);
                  }
                })
                .catch(() => {});

              invoke<Track[]>('db_get_favorites', { userId: user.id }).then(localFavs => {
                const localAlbums = loadAlbumsForUser(user.id);
                cloudSyncPush(user.id, {
                  favorites: localFavs,
                  albums: localAlbums,
                }).catch(() => {});
              }).catch(() => {});
              ensureOfficialCommunityServerForUser(user.id, user.username).catch(() => {});

              cloudSyncPull(user.id).then(cloudData => {
                if (typeof cloudData?.displayName === 'string' && cloudData.displayName.trim()) {
                  const cloudName = cloudData.displayName.trim().slice(0, 32);
                  try {
                    localStorage.setItem(`spytify_user_display_name_${user.id}`, cloudName);
                  } catch {}
                  if (currentUserRef.current?.id === user.id) {
                    setCurrentUser(prev => prev ? { ...prev, display_name: cloudName } : null);
                  }
                }
                if (typeof cloudData?.banner === 'string') {
                  const nextBanner = cloudData.banner || null;
                  try {
                    if (nextBanner) localStorage.setItem(`spytify_user_banner_${user.id}`, nextBanner);
                    else localStorage.removeItem(`spytify_user_banner_${user.id}`);
                  } catch {}
                  if (currentUserRef.current?.id === user.id) {
                    setCurrentUser(prev => prev ? { ...prev, banner: nextBanner } : null);
                  }
                }
                if (typeof cloudData?.bannerColor === 'string' && cloudData.bannerColor) {
                  try {
                    localStorage.setItem(`spytify_user_banner_color_${user.id}`, cloudData.bannerColor);
                  } catch {}
                  if (currentUserRef.current?.id === user.id) {
                    setCurrentUser(prev => prev ? { ...prev, banner_color: cloudData.bannerColor } : null);
                  }
                }
                if (typeof cloudData?.bio === 'string') {
                  localStorage.setItem(`spytify_user_bio_${user.id}`, cloudData.bio);
                  localStorage.setItem('spytify_user_bio', cloudData.bio);
                  if (currentUserRef.current?.id === user.id) {
                    setCurrentUser(prev => prev ? { ...prev, bio: cloudData.bio } : null);
                  }
                }
                if (typeof cloudData?.thought === 'string') {
                  localStorage.setItem(`spytify_user_thought_${user.id}`, cloudData.thought);
                  localStorage.setItem('spytify_user_thought', cloudData.thought);
                  if (currentUserRef.current?.id === user.id) {
                    setCurrentUser(prev => prev ? { ...prev, thought: cloudData.thought } : null);
                  }
                }
                if (cloudData?.albumsLoadedFromCloud || (cloudData?.albums && cloudData.albums.length > 0)) {
                  const localAlbums = loadAlbumsForUser(user.id);
                  const mergedAlbums = mergeCloudAlbumsWithLocal(
                    user.id,
                    localAlbums,
                    cloudData.albums || [],
                    { cloudAlbumsAuthoritative: Boolean(cloudData.albumsLoadedFromCloud) }
                  );
                  persistAlbumsForUser(user.id, mergedAlbums);
                  if (currentUserRef.current?.id === user.id) setAlbums(mergedAlbums);
                }
                if (cloudData?.avatar && cloudData.avatar !== user.avatar) {
                  setCurrentUser(prev => prev ? { ...prev, avatar: cloudData.avatar } : null);
                  invoke('auth_update_avatar', { userId: user.id, avatar: cloudData.avatar }).catch(() => {});
                }
              }).catch(() => {});
            }
          } else {
            // Không tìm thấy phiên đăng nhập trên máy này -> Giữ giao diện chưa đăng nhập
            localStorage.removeItem('spytify_active_user_id');
            localStorage.removeItem('soundify_active_user_id');
            setCurrentUser(null);
          }
        })
        .catch(() => {
          localStorage.removeItem('spytify_active_user_id');
          localStorage.removeItem('soundify_active_user_id');
          setCurrentUser(null);
        });
    } else {
      // Người dùng mới hoặc chưa đăng nhập -> Khởi tạo ở giao diện Logout
      setCurrentUser(null);
    }
  }, []);

  // ─── HANDLE WEB/PWA GOOGLE OAUTH2 CALLBACK (SUPABASE AUTH) ──────────────────
  useEffect(() => {
    const supabase = getSupabaseClient();
    if (!supabase) return;

    let cancelled = false;
    let processingOAuth = false;
    let handledAccessToken: string | null = null;
    // Snapshot OAuth callback query/hash before Supabase's detectSessionInUrl cleans the URL.
    const initialHasOAuthUrlParams = typeof window !== 'undefined' && hasOAuthCallbackParams(window.location);
    const oauthUrlError = typeof window !== 'undefined' ? getOAuthCallbackError(window.location) : null;

    const clearPendingWebOAuthState = () => {
      try {
        sessionStorage.removeItem(WEB_OAUTH_PENDING_KEY);
        sessionStorage.removeItem(WEB_OAUTH_RETURN_PATH_KEY);
      } catch {}
    };

    const cleanupOAuthUrl = () => {
      if (typeof window === 'undefined') return;
      if (initialHasOAuthUrlParams || hasOAuthCallbackParams(window.location)) {
        const cleanUrl = getCleanUrlAfterOAuth(window.location);
        window.history.replaceState({}, document.title, cleanUrl);
      }
    };

    if (oauthUrlError) {
      try {
        sessionStorage.removeItem(PENDING_LINK_GOOGLE_UID_KEY);
        sessionStorage.removeItem(PENDING_GOOGLE_AVATAR_UID_KEY);
      } catch {}
      clearPendingWebOAuthState();
      cleanupOAuthUrl();
      showNotification(`Google OAuth error: ${oauthUrlError}`);
    }

    const completeOAuthSession = async (session: any) => {
      if (cancelled || processingOAuth) return;
      const sessionUser = session?.user;
      if (!sessionUser?.email) return;

      let isPasswordResetOtpActive = false;
      try {
        isPasswordResetOtpActive = sessionStorage.getItem(PASSWORD_RESET_OTP_ACTIVE_KEY) === '1';
      } catch {}
      if (!isGoogleOAuthSessionUser(sessionUser, isPasswordResetOtpActive)) {
        return;
      }

      if (session?.access_token && handledAccessToken === session.access_token) return;

      let hasPendingWebOAuth = false;
      try {
        hasPendingWebOAuth =
          sessionStorage.getItem(WEB_OAUTH_PENDING_KEY) === '1' ||
          Boolean(sessionStorage.getItem(PENDING_LINK_GOOGLE_UID_KEY)) ||
          Boolean(sessionStorage.getItem(PENDING_GOOGLE_AVATAR_UID_KEY));
      } catch {}

      const isOAuthCallback =
        initialHasOAuthUrlParams ||
        (typeof window !== 'undefined' && hasOAuthCallbackParams(window.location)) ||
        hasPendingWebOAuth;

      const savedUserId = localStorage.getItem('spytify_active_user_id');
      // On Desktop Tauri, AuthModal handles the loopback callback directly and sets currentUser.
      // Only auto-complete here if URL/session indicates a Web/PWA redirect callback or no local user is logged in yet.
      if (!isOAuthCallback && (currentUserRef.current || (savedUserId && savedUserId.trim()))) {
        return;
      }

      processingOAuth = true;
      if (session?.access_token) {
        handledAccessToken = session.access_token;
      }
      try {
        const avatar = await extractGoogleAvatarFromSessionUser(sessionUser, session?.provider_token);

        let pendingAvatarUid: string | null = null;
        try {
          pendingAvatarUid = sessionStorage.getItem(PENDING_GOOGLE_AVATAR_UID_KEY);
          if (pendingAvatarUid) sessionStorage.removeItem(PENDING_GOOGLE_AVATAR_UID_KEY);
        } catch {}

        if (pendingAvatarUid) {
          clearPendingWebOAuthState();
          cleanupOAuthUrl();
          if (avatar) {
            await invoke('auth_update_avatar', { userId: pendingAvatarUid, avatar }).catch(() => {});
            setCurrentUser(prev => (prev && prev.id === pendingAvatarUid ? { ...prev, avatar } : prev));
            if (isSupabaseConfigured()) {
              cloudSyncPush(pendingAvatarUid, { avatar }).catch(() => {});
            }
            showNotification(getTranslation(language, 'toast.avatarUpdated'));
          }
          return;
        }

        const googleId =
          sessionUser.user_metadata?.provider_id ||
          sessionUser.user_metadata?.sub ||
          sessionUser.id;
        const displayName = String(
          sessionUser.user_metadata?.full_name ||
          sessionUser.user_metadata?.name ||
          sessionUser.email.split('@')[0] ||
          'Google User'
        );

        let pendingLinkUid: string | null = null;
        try {
          pendingLinkUid = sessionStorage.getItem(PENDING_LINK_GOOGLE_UID_KEY);
          if (pendingLinkUid) sessionStorage.removeItem(PENDING_LINK_GOOGLE_UID_KEY);
        } catch {}

        if (pendingLinkUid) {
          let linkedUser = await invoke<User>('auth_link_google_to_user', {
            userId: pendingLinkUid,
            googleId,
            email: sessionUser.email,
            avatar,
          });
          if (isSupabaseConfigured()) {
            linkedUser = await cloudLinkGoogleToExistingUser(linkedUser, {
              googleId,
              email: sessionUser.email,
              avatar,
            });
          }
          if (cancelled) return;
          clearPendingWebOAuthState();
          cleanupOAuthUrl();
          handleLoginSuccess(linkedUser);
          await verifyAccountCredentialsSetup(linkedUser);
          return;
        }

        const { user, needsCredentialSetup } = await cloudLoginOrLinkGoogleUser({
          googleId,
          email: sessionUser.email,
          displayName,
          avatar,
        });

        if (cancelled) return;

        clearPendingWebOAuthState();
        cleanupOAuthUrl();

        handleLoginSuccess(user);
        if (needsCredentialSetup) {
          await verifyAccountCredentialsSetup(user);
        } else {
          setMustSetupRequirements(null);
          setMustSetupCredentialsUser(null);
          setIsAuthModalOpen(false);
        }
      } catch (err) {
        console.error('[OAuth] Failed to finalize Google session:', err);
        clearPendingWebOAuthState();
      } finally {
        processingOAuth = false;
      }
    };

    const { data: { subscription } } = supabase.auth.onAuthStateChange((event, session) => {
      if ((event === 'SIGNED_IN' || event === 'INITIAL_SESSION') && session) {
        completeOAuthSession(session);
      }
    });

    supabase.auth.getSession().then(({ data }) => {
      if (data?.session) {
        completeOAuthSession(data.session);
      }
    }).catch(() => {});

    return () => {
      cancelled = true;
      subscription.unsubscribe();
    };
  }, []);

  const loadFavoritesFromDb = async (userId: string) => {
    try {
      const dbFavs = await invoke<Track[]>('db_get_favorites', { userId });
      setFavorites(new Set(dbFavs.map(t => t.id)));
      // Merge favorite tracks into current track list
      setTracks(prev => {
        return deduplicateTracks([...dbFavs, ...prev]);
      });
    } catch (e) {
      console.error(e);
    }
  };

  const handleLoginSuccess = (user: User) => {
    setCurrentUser(user);
    applyUserTheme(user.id);
    try {
      localStorage.setItem('spytify_active_user_id', user.id);
      localStorage.setItem('soundify_active_user_id', user.id);
    } catch {
      // Ignore QuotaExceededError if localStorage cache is full
    }
    loadFavoritesFromDb(user.id);
    verifyAccountCredentialsSetup(user);
    showNotification(getTranslation(language, 'toast.welcomeUser', { name: user.display_name }));

    // Auto-sync with Supabase Cloud if configured
    if (isSupabaseConfigured()) {
      cloudGetAccountPauseStatus(user.id)
        .then(status => {
          if (status.paused) {
            cloudSetAccountPaused(user, false).catch(() => {});
            showNotification(
              language === 'vi'
                ? `Tài khoản @${user.username} đã được kích hoạt lại.`
                : `Welcome back! @${user.username} has been reactivated.`
            );
          }
        })
        .catch(() => {});
      invoke<[string, string] | null>('auth_get_credentials', { userId: user.id })
        .then(creds => {
          if (creds) {
            cloudRegisterUser(user, user.email || null, creds[0], creds[1]);
          }
        })
        .catch(() => {});
      ensureOfficialCommunityServerForUser(user.id, user.username).catch(() => {});

      cloudSyncPull(user.id).then(cloudData => {
        if (cloudData) {
          if (typeof cloudData.displayName === 'string' && cloudData.displayName.trim()) {
            const cloudName = cloudData.displayName.trim().slice(0, 32);
            try {
              localStorage.setItem(`spytify_user_display_name_${user.id}`, cloudName);
            } catch {}
            if (currentUserRef.current?.id === user.id) {
              setCurrentUser(prev => prev ? { ...prev, display_name: cloudName } : null);
            }
          }
          if (typeof cloudData.banner === 'string') {
            const nextBanner = cloudData.banner || null;
            try {
              if (nextBanner) localStorage.setItem(`spytify_user_banner_${user.id}`, nextBanner);
              else localStorage.removeItem(`spytify_user_banner_${user.id}`);
            } catch {}
            if (currentUserRef.current?.id === user.id) {
              setCurrentUser(prev => prev ? { ...prev, banner: nextBanner } : null);
            }
          }
          if (typeof cloudData.bannerColor === 'string' && cloudData.bannerColor) {
            try {
              localStorage.setItem(`spytify_user_banner_color_${user.id}`, cloudData.bannerColor);
            } catch {}
            if (currentUserRef.current?.id === user.id) {
              setCurrentUser(prev => prev ? { ...prev, banner_color: cloudData.bannerColor } : null);
            }
          }
          if (typeof cloudData.bio === 'string') {
            localStorage.setItem(`spytify_user_bio_${user.id}`, cloudData.bio);
            localStorage.setItem('spytify_user_bio', cloudData.bio);
            if (currentUserRef.current?.id === user.id) {
              setCurrentUser(prev => prev ? { ...prev, bio: cloudData.bio } : null);
            }
          }
          if (typeof cloudData.thought === 'string') {
            localStorage.setItem(`spytify_user_thought_${user.id}`, cloudData.thought);
            localStorage.setItem('spytify_user_thought', cloudData.thought);
            if (currentUserRef.current?.id === user.id) {
              setCurrentUser(prev => prev ? { ...prev, thought: cloudData.thought } : null);
            }
          }
          if (cloudData.albumsLoadedFromCloud || (cloudData.albums && cloudData.albums.length > 0)) {
            const localAlbums = loadAlbumsForUser(user.id);
            const mergedAlbums = mergeCloudAlbumsWithLocal(
              user.id,
              localAlbums,
              cloudData.albums || [],
              { cloudAlbumsAuthoritative: Boolean(cloudData.albumsLoadedFromCloud) }
            );
            persistAlbumsForUser(user.id, mergedAlbums);
            if (currentUserRef.current?.id === user.id) setAlbums(mergedAlbums);
          }
          if (cloudData.favorites && cloudData.favorites.length > 0) {
            for (const t of cloudData.favorites) {
              invoke('db_add_favorite', { userId: user.id, track: t }).catch(() => {});
            }
            setFavorites(prev => {
              const next = new Set(prev);
              cloudData.favorites.forEach(t => next.add(t.id));
              return next;
            });
            setTracks(prev => deduplicateTracks([...cloudData.favorites, ...prev]));
          }
          if (cloudData.avatar && cloudData.avatar !== user.avatar) {
            setCurrentUser(prev => prev ? { ...prev, avatar: cloudData.avatar } : null);
            invoke('auth_update_avatar', { userId: user.id, avatar: cloudData.avatar }).catch(() => {});
          }
          if (cloudData.accentColor) {
            handleUpdateAccentColor(cloudData.accentColor);
          }
          if (
            cloudData.themeMode &&
            cloudData.themeMode !== themeMode &&
            (localStorage.getItem('spytify_theme_user_chosen_v133') === '1' || seasonalTheme !== 'christmas')
          ) {
            setThemeMode(cloudData.themeMode);
            localStorage.setItem('spytify_theme_mode', cloudData.themeMode);
          }
          if (cloudData.language && cloudData.language !== language) {
            const l = cloudData.language as LanguageCode;
            setLanguage(l);
            localStorage.setItem('spytify_language', l);
          }
          showNotification(`🟢 ${getTranslation(language, 'toast.cloudSynced')} @${user.username}`);
        }
      }).catch(console.error);
    }
  };

  const handleLogout = () => {
    setMustSetupCredentialsUser(null);
    setIsWebProfileSettingsOpen(false);
    setIsWebRemoteOpen(false);
    setCurrentUser(null);
    setSelectedAlbumId(null);
    setCommunityServerColor(null);
    localStorage.removeItem('spytify_active_user_id');
    localStorage.removeItem('soundify_active_user_id');
    clearSpytifyApiToken();
    invalidateCatalogCache();
    getSupabaseClient()?.auth.signOut().catch(() => {});
    showNotification(getTranslation(language, 'toast.loggedOut'));
    setCurrentView(isWebSpyJamOnly ? 'community' : 'library');
  };

  const handleCycleRecommendMode = () => {
    setRecommendMode(prev => {
      let next: 'fresh' | 'mix' | 'off';
      if (prev === 'fresh') next = 'mix';
      else if (prev === 'mix') next = 'off';
      else next = 'fresh';
      recommendModeRef.current = next;
      localStorage.setItem('spytify_recommend_mode', next);
      if (next === 'fresh') {
        showNotification(getTranslation(language, 'toast.modeFresh'));
      } else if (next === 'mix') {
        showNotification(getTranslation(language, 'toast.modeMix'));
      } else {
        showNotification(getTranslation(language, 'toast.modeOff'));
      }
      if (next === 'off') {
        // When Smart DJ mode is switched to OFF, close the popup immediately!
        setNextTrackPopup(null);
        setIsAiLoadingNext(false);
      } else if (isNextTrackPopupEnabledRef.current) {
        setTimeout(() => {
          const immediate = buildImmediatePopupData();
          if (immediate) setNextTrackPopup(immediate);
        }, 0);
      }
      return next;
    });
  };

  const displayedTracks = useMemo(() => {
    switch (currentView) {
      case 'local':
        return deduplicateTracks(tracks.filter(t => t.source === 'local'));
      case 'youtube':
        return filterPlayedTracksByOnlineSource(playedOnlineTracks, 'youtube');
      case 'soundcloud':
        return filterPlayedTracksByOnlineSource(playedOnlineTracks, 'soundcloud');
      case 'audius':
        return filterPlayedTracksByOnlineSource(playedOnlineTracks, 'audius');
      case 'favorites':
        return deduplicateTracksPreferLocal(
          [...tracks, ...playedOnlineTracks].filter(t => favorites.has(t.id))
        );
      default:
        return deduplicateTracksPreferLocal([...tracks, ...playedOnlineTracks]);
    }
  }, [tracks, playedOnlineTracks, currentView, favorites]);

  displayedTracksRef.current = displayedTracks;

  const currentTrackDownloadState = useMemo(
    () => (currentTrack ? getTrackLocalDownloadState(currentTrack, tracks) : null),
    [currentTrack, tracks]
  );

  const upcomingTrack = useMemo(() => {
    return getNextPlaylistTrack(currentTrack);
  }, [currentTrack, displayedTracks, activeQueue, activeQueueContext, isShuffle]);

  const effectiveUpcomingTrack = useMemo(() => {
    const isScoped = isScopedPlaylistContext(activeQueueContext);
    if (isScoped) {
      // Khi đang trong Album / Playlist cụ thể, bài tiếp theo luôn là bài tuần tự tiếp theo trong album
      return upcomingTrack || preloadedNextTrack;
    }
    const useNew = shouldNextBeNewDiscovery();
    if (useNew) {
      return preloadedNextTrack || upcomingTrack;
    }
    return upcomingTrack || preloadedNextTrack;
  }, [recommendMode, preloadedNextTrack, upcomingTrack, currentTrack, isShuffle, activeQueueContext]);

  const effectiveUpcomingTrackRef = useRef<Track | null>(null);
  effectiveUpcomingTrackRef.current = effectiveUpcomingTrack;

  const previousTrack = useMemo(() => {
    if (!isScopedPlaylistContext(activeQueueContext) && playbackHistoryStackRef.current.length > 0) {
      return playbackHistoryStackRef.current[playbackHistoryStackRef.current.length - 1];
    }

    const queue = getEffectiveQueue();
    if (!queue.length || !currentTrack) return null;

    const cur = currentTrack;
    const curPath = cur?.path_or_url || null;
    const curTitle = cur?.title?.trim().toLowerCase() || null;
    const curArtist = cur?.artist?.trim().toLowerCase() || null;

    const idx = queue.findIndex(t => 
      t.id === cur.id ||
      (curPath && t.path_or_url && t.path_or_url === curPath) ||
      (curTitle && curArtist && t.title.trim().toLowerCase() === curTitle && t.artist.trim().toLowerCase() === curArtist)
    );

    if (idx > 0) {
      return queue[idx - 1];
    } else if (idx === 0) {
      return queue.length > 1 ? queue[queue.length - 1] : queue[0];
    } else if (lastPlaylistIndexRef.current > 0) {
      return queue[lastPlaylistIndexRef.current - 1] || queue[0];
    }
    return queue[0];
  }, [currentTrack, displayedTracks, activeQueue, activeQueueContext, tracks, favorites]);

  // Keep Next Track Floating Popup 100% synchronized with effectiveUpcomingTrack once playback has started
  useEffect(() => {
    if (!isNextTrackPopupEnabledRef.current) return;
    if (!currentTrackRef.current) return;
    const useNew = shouldNextBeNewDiscovery();
    const targetTrack = (useNew && preloadedNextTrack) ? preloadedNextTrack : (effectiveUpcomingTrack || upcomingTrack);
    if (!targetTrack) return;

    const allList = getEffectiveQueue();
    const cur = currentTrackRef.current;
    const altList = (useNew && preloadedAlternativesRef.current.length > 0)
      ? preloadedAlternativesRef.current.slice(0, 10)
      : allList.filter(t => t.id !== cur?.id && t.id !== targetTrack.id).slice(0, 10);

    setNextTrackPopup(prev => ({
      title: targetTrack.title,
      artist: targetTrack.artist,
      thumbnail: targetTrack.cover_art || undefined,
      source: targetTrack.source,
      modeLabel: getPlaylistModeLabel(activeQueueContextRef.current),
      isCountdown: prev?.isCountdown || false,
      remainingSecs: prev?.remainingSecs,
      alternatives: altList,
    }));
  }, [effectiveUpcomingTrack, preloadedNextTrack, recommendMode, isShuffle, activeQueueContext, language]);

  // ─── AUTO-PLAY NEXT TRACK & AUTO-RECOMMEND ENGINE ──────────────────────────
  const handleNext = useCallback(async (isManualSkip = false, isCrossfade = false) => {
    if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
    if (ytUnavailableRetryTimerRef.current) clearTimeout(ytUnavailableRetryTimerRef.current);

    const now = Date.now();
    if (!isManualSkip && !isCrossfade) {
      if (now - lastAutoSkipTimestampRef.current < 4500) {
        consecutiveAutoSkipsRef.current += 1;
      } else {
        consecutiveAutoSkipsRef.current = 1;
      }
      lastAutoSkipTimestampRef.current = now;

      if (consecutiveAutoSkipsRef.current >= 3) {
        console.warn('[Playback Guard] Detected rapid skip loop (>= 3 consecutive auto-skips in < 4.5s). Halting auto-advance.');
        consecutiveAutoSkipsRef.current = 0;
        isPlayingRef.current = false;
        setIsPlaying(false);
        showNotification('⚠️ Trình duyệt tạm dừng tự động chuyển bài. Bấm nút Phát để nghe tiếp.');
        return;
      }
    } else {
      consecutiveAutoSkipsRef.current = 0;
    }

    if (isSkippingRef.current) return;
    isSkippingRef.current = true;
    if (!isCrossfade) {
      if (crossfadeTimerRef.current) {
        clearInterval(crossfadeTimerRef.current);
        crossfadeTimerRef.current = null;
      }
      crossfadeActiveRef.current = false;
      setIsCrossfading(false);
      playStartTimestampRef.current = null;
      accumulatedTimeRef.current = 0;
    }

    try {
      const all = getEffectiveQueue();
      const cur = currentTrackRef.current;
      if (!all.length && !cur) return;

      // 0. Check if sleep timer is set to "End of current track"
      if (!isManualSkip && sleepTimerMinutesRef.current === SLEEP_TIMER_END_OF_TRACK) {
        setIsPlaying(false);
        sendYtCmd('stopVideo');
        sendScCmd('pause');
        onlineAudioRef.current?.pause();
        try { invoke('stop_track'); } catch {}
        setSleepTimerMinutes(null);
        setSleepTimerRemainingSecs(null);
        showNotification(getTranslation(language, 'timer.timeoutNotification'));
        return;
      }

      // 0b. Check if sleep timer is set to "End of current album"
      if (
        shouldStopAtEndOfAlbum({
          currentTrack: cur,
          queue: all,
          isManualSkip,
          sleepTimerMinutes: sleepTimerMinutesRef.current,
        })
      ) {
        setIsPlaying(false);
        crossfadeActiveRef.current = false;
        setIsCrossfading(false);
        sendYtCmd('stopVideo');
        sendScCmd('pause');
        onlineAudioRef.current?.pause();
        onlineAudio1Ref.current?.pause();
        onlineAudio2Ref.current?.pause();
        try { invoke('stop_track'); } catch {}
        setSleepTimerMinutes(null);
        setSleepTimerRemainingSecs(null);
        showNotification(getTranslation(language, 'timer.timeoutNotification'));
        return;
      }

      // 1. Repeat single track mode (only when track ends naturally, not on manual skip)
      if (!isManualSkip && repeatModeRef.current === 'one' && cur) {
        if (!isCrossfade) {
          crossfadeActiveRef.current = false;
          setIsCrossfading(false);
        }
        playTrackInternal(cur, false, isCrossfade);
        return;
      }

      // 2. Repeat off and NOT in recommendation mode (stop only when reaching true end of playlist)
      if (!isManualSkip && repeatModeRef.current === 'off' && recommendModeRef.current === 'off') {
        const curPath = cur?.path_or_url;
        const curTitle = cur?.title?.trim().toLowerCase();
        const curArtist = cur?.artist?.trim().toLowerCase();
        const curIdx = cur ? all.findIndex(t => 
          t.id === cur.id ||
          (curPath && t.path_or_url && t.path_or_url === curPath) ||
          (curTitle && curArtist && t.title.trim().toLowerCase() === curTitle && t.artist.trim().toLowerCase() === curArtist)
        ) : -1;
        if (curIdx !== -1 && curIdx >= all.length - 1) {
          setIsPlaying(false);
          crossfadeActiveRef.current = false;
          setIsCrossfading(false);
          return;
        }
      }

      // 3. Shuffle mode within playlist when recommendMode === 'off'
      if (isShuffleRef.current && all.length > 1 && recommendModeRef.current === 'off') {
        const randomTrack = getNextPlaylistTrack(cur);
        if (randomTrack) {
          playTrackInternal(randomTrack, false, isCrossfade);
          return;
        }
      }

      // 4. CHẾ ĐỘ ĐỀ XUẤT NHẠC TIẾP THEO:
      // - 'fresh' (Mới): Bài tiếp theo luôn là bài MỚI hoàn toàn nằm ngoài mọi Playlist (Yêu thích, Album, Local)
      // - 'mix' (Mix): Xen kẽ 1 bài cũ (trong Playlist đang phát) ↔ 1 bài mới hoàn toàn (ngoài Playlist)
      // Lưu ý: Nếu người dùng đang nghe trong Scoped Playlist (Album nghệ sĩ, Album của tôi, Nhạc yêu thích), luôn ưu tiên phát tiếp trong Album/Playlist đó!
      const isScoped = isScopedPlaylistContext(activeQueueContextRef.current);
      if ((recommendModeRef.current !== 'off' && !isScoped) || (isManualSkip && all.length <= 1)) {
        const mode = recommendModeRef.current;

        // 4A. Nếu ở chế độ 'mix' và tới lượt phát bài CŨ trong Playlist:
        if (mode === 'mix' && !mixNextIsNewRef.current && all.length > 0) {
          const nextPlaylistTrack = getNextPlaylistTrack(cur);
          if (nextPlaylistTrack) {
            mixNextIsNewRef.current = true;
            playTrackInternal(nextPlaylistTrack, false, isCrossfade);
            showNotification(`🎵 Mix [${getTranslation(language, 'mode.playlistTag')}]: ${nextPlaylistTrack.title} - ${nextPlaylistTrack.artist}`);
            return;
          }
        }

        // 4B. Lượt phát bài MỚI hoàn toàn ngoài Playlist (áp dụng cho 100% chế độ 'fresh', hoặc lượt bài mới của 'mix'):
        if (preloadedNextTrackRef.current && !isTrackInUserPlaylists(preloadedNextTrackRef.current.title, preloadedNextTrackRef.current.path_or_url)) {
          const next = preloadedNextTrackRef.current;
          preloadedNextTrackRef.current = null;
          mixNextIsNewRef.current = false;
          playTrackInternal(next, false, isCrossfade);
          const srcLabel = next.source === 'soundcloud' ? 'SoundCloud' : next.source === 'audius' ? 'Audius 320K' : next.source === 'catalog' ? 'Spytify Catalog' : 'YouTube';
          showNotification(`🌟 ${mode === 'fresh' ? getTranslation(language, 'toast.newDiscovery') : `Mix [${getTranslation(language, 'mode.newTrackTag')}]`} [${srcLabel}]: ${next.title} - ${next.artist}`);
          return;
        }

        if (cur) {
          const sessionAtNextStart = playSessionIdRef.current;
          try {
            showNotification(`🌟 ${getTranslation(language, 'toast.findingNewTracks')}`);
            const related = await invoke<SearchResult[]>('get_related_tracks', {
              title: cur.title,
              artist: cur.artist,
            });
            // Nếu người dùng đã bấm chọn bài khác trong lúc đang tìm bài liên quan -> hủy kết quả cũ!
            if (playSessionIdRef.current !== sessionAtNextStart || currentTrackRef.current?.id !== cur.id) {
              return;
            }

            if (related && related.length > 0) {
              const listened = listenedHistoryTitlesRef.current;
              const curTitleNorm = cur.title.trim().toLowerCase();

              const allowLong = isLongFormMusicTrack(cur) || (cur.duration_secs || 0) > 600;

              // Lọc nghiêm ngặt: chỉ giữ nhạc hợp lệ, nằm ngoài hoàn toàn Playlist (Yêu thích, Album, Local) và chưa nghe
              const outsideUnlistened = related.filter(r => {
                if (!isLikelyMusicTrack(r, { allowLongDuration: allowLong })) return false;
                const rTitle = r.title.trim().toLowerCase();
                const rId = r.url_or_id.toLowerCase();
                if (rTitle === curTitleNorm || rTitle.includes(curTitleNorm) || curTitleNorm.includes(rTitle)) return false;
                if (listened.has(rTitle) || listened.has(rId)) return false;
                if (isTrackInUserPlaylists(r.title, r.url_or_id)) return false;
                return true;
              });

              const candidate = outsideUnlistened.length > 0 ? outsideUnlistened[0] : (
                related.find(r => isLikelyMusicTrack(r, { allowLongDuration: allowLong }) && !isTrackInUserPlaylists(r.title, r.url_or_id) && r.title.trim().toLowerCase() !== curTitleNorm) || related[0]
              );

              if (candidate) {
                const newTrack: Track = {
                  id: `${candidate.source}_${mode}_${Date.now()}_${Math.random().toString(36).substring(2, 6)}`,
                  title: candidate.title,
                  artist: candidate.artist,
                  album: candidate.album || (mode === 'fresh' ? 'Multi-Source Discovery' : 'Smart Mix Discovery'),
                  duration_secs: candidate.duration_secs || 210,
                  path_or_url: candidate.url_or_id,
                  cover_art: candidate.thumbnail,
                  source: candidate.source,
                };

                mixNextIsNewRef.current = false;
                playTrackInternal(newTrack, false, isCrossfade);
                const srcLabel = newTrack.source === 'soundcloud' ? 'SoundCloud' : newTrack.source === 'audius' ? 'Audius 320K' : newTrack.source === 'catalog' ? 'Spytify Catalog' : 'YouTube';
                showNotification(`🌟 ${mode === 'fresh' ? getTranslation(language, 'toast.newDiscovery') : `Mix [${getTranslation(language, 'mode.newTrackTag')}]`} [${srcLabel}]: ${newTrack.title} - ${newTrack.artist}`);
                return;
              }
            }
          } catch (err) {
            console.error('Error discovering outside-playlist track:', err);
          }
        }
      }

      // 5. Default sequential next within active playlist (when recommendMode === 'off' or fallback)
      if (!cur) {
        if (all[0]) {
          playTrackInternal(all[0], false, isCrossfade);
        }
        return;
      }

      const nextTrack = getNextPlaylistTrack(cur);
      if (nextTrack) {
        playTrackInternal(nextTrack, false, isCrossfade);
      } else if (isCrossfade) {
        crossfadeActiveRef.current = false;
        setIsCrossfading(false);
      } else {
        isPlayingRef.current = false;
        setIsPlaying(false);
      }
    } finally {
      setTimeout(() => {
        isSkippingRef.current = false;
      }, 450);
    }
  }, [language]);

  const handleNextRef = useRef(handleNext);
  handleNextRef.current = handleNext;

  const triggerTrackEndedOnce = useCallback(() => {
    const sessionId = playSessionIdRef.current;
    if (lastEndedSessionIdRef.current === sessionId) return;
    lastEndedSessionIdRef.current = sessionId;
    playStartTimestampRef.current = null;
    accumulatedTimeRef.current = 0;
    handleNextRef.current?.();
  }, []);
  const triggerTrackEndedOnceRef = useRef(triggerTrackEndedOnce);
  triggerTrackEndedOnceRef.current = triggerTrackEndedOnce;

  const [isTrayMode, setIsTrayMode] = useState(false);
  const isTrayModeRef = useRef(false);

  const nextTrackPopupRef = useRef<HTMLDivElement | null>(null);
  const [nextTrackPopupHeight, setNextTrackPopupHeight] = useState<number>(() => {
    return isNextTrackPopupCollapsed ? 44 : 270;
  });

  const nextTrackPopupCallbackRef = useCallback((node: HTMLDivElement | null) => {
    nextTrackPopupRef.current = node;
    if (node) {
      setNextTrackPopupHeight(node.offsetHeight || (isNextTrackPopupCollapsed ? 44 : 170));
    }
  }, [isNextTrackPopupCollapsed]);

  // Smart DJ popup floating widget completely disabled per user preference
  const isNextTrackPopupVisible = false;

  useEffect(() => {
    if (!isNextTrackPopupVisible) {
      setNextTrackPopupHeight(0);
      return;
    }
    const el = nextTrackPopupRef.current;
    if (!el) {
      setNextTrackPopupHeight(isNextTrackPopupCollapsed ? 44 : 170);
      return;
    }
    setNextTrackPopupHeight(el.offsetHeight);

    const observer = new ResizeObserver((entries) => {
      for (const entry of entries) {
        const h = entry.borderBoxSize?.[0]?.blockSize ?? entry.contentRect.height;
        if (h > 0) {
          setNextTrackPopupHeight(Math.round(h));
        }
      }
    });

    observer.observe(el);
    return () => observer.disconnect();
  }, [isNextTrackPopupVisible, isNextTrackPopupCollapsed, nextTrackPopup, isAiLoadingNext]);

  const desktopPlayerBottom = isPlayerBarMinimized ? 34 : 58;
  const desktopYtBottom = isNextTrackPopupVisible && nextTrackPopupHeight > 0
    ? desktopPlayerBottom + nextTrackPopupHeight + 10
    : desktopPlayerBottom;

  const getYtCornerStyle = (corner: YtWindowCorner): React.CSSProperties => {
    switch (corner) {
      case 'top-left':
        return { top: '56px', left: '16px', right: 'auto', bottom: 'auto' };
      case 'top-right':
        return { top: '56px', right: '16px', left: 'auto', bottom: 'auto' };
      case 'bottom-left':
        return { bottom: `${desktopPlayerBottom}px`, left: '16px', top: 'auto', right: 'auto' };
      case 'bottom-right':
      default:
        return { bottom: `${desktopYtBottom}px`, right: '16px', top: 'auto', left: 'auto' };
    }
  };

  const getDesktopYtCssVars = (): React.CSSProperties => {
    if (ytDragPos) {
      return {
        '--desktop-yt-top': `${ytDragPos.y}px`,
        '--desktop-yt-left': `${ytDragPos.x}px`,
        '--desktop-yt-right': 'auto',
        '--desktop-yt-bottom': 'auto',
      } as React.CSSProperties;
    }
    const cornerStyle = getYtCornerStyle(ytWindowCorner);
    return {
      '--desktop-yt-top': String(cornerStyle.top ?? 'auto'),
      '--desktop-yt-right': String(cornerStyle.right ?? 'auto'),
      '--desktop-yt-bottom': String(cornerStyle.bottom ?? 'auto'),
      '--desktop-yt-left': String(cornerStyle.left ?? 'auto'),
    } as React.CSSProperties;
  };

  const selectYtWindowCorner = (corner: YtWindowCorner) => {
    setYtWindowCorner(corner);
    try {
      localStorage.setItem('spytify_yt_window_corner', corner);
    } catch {}
  };

  const ytFloatingPositionClass = 'md:fixed md:top-[var(--desktop-yt-top,auto)] md:right-[var(--desktop-yt-right,auto)] md:bottom-[var(--desktop-yt-bottom,auto)] md:left-[var(--desktop-yt-left,auto)]';
  const ytVideoWindowSizeClass = (mode: YtVideoSizeMode) => {
    if (mode === 'full' || mode === 'fullscreen') {
      // Windowed cinema stage: the video fills the whole app window while the
      // video header (title) and the compact player bar stay visible above it.
      return 'md:inset-0 md:w-auto md:h-auto md:min-h-0 md:rounded-none md:border-0 md:ring-0 md:z-[80]';
    }
    if (mode === 'expanded') {
      return 'md:w-[720px] md:h-[405px]';
    }
    return 'md:w-[300px] md:sm:w-[320px] md:lg:w-[360px] md:h-[169px] md:sm:h-[180px] md:lg:h-[202px] md:min-h-[160px] md:aspect-video';
  };

  const getDesktopYtWindowStyle = (mode: YtVideoSizeMode): React.CSSProperties => {
    if (mode === 'full' || mode === 'fullscreen') {
      // Keep the video strictly between the always-visible header bar (40px)
      // and the compact player bar (52px) so overlays can never be covered by
      // the composited video surface (macOS/WebKit video overlay quirk).
      return {
        top: 40,
        left: 0,
        right: 0,
        bottom: 'var(--spytify-player-bar-h, 52px)',
        width: 'auto',
        height: 'auto',
        zIndex: 80,
        borderRadius: 0,
        border: 'none',
        boxShadow: 'none',
      };
    }
    return getDesktopYtCssVars();
  };

  const toggleYtVideoSizeMode = () => {
    setYtVideoSizeMode(prev => {
      const next: YtVideoSizeMode =
        prev === 'normal'
          ? 'expanded'
          : prev === 'expanded'
          ? 'full'
          : prev === 'full'
          ? 'fullscreen'
          : 'normal';
      try {
        localStorage.setItem('spytify_yt_video_size_mode', next);
        localStorage.setItem('spytify_yt_video_expanded', String(next !== 'normal'));
      } catch {}
      return next;
    });
  };

  useEffect(() => {
    if (ytVideoSizeMode === 'normal') return;
    const handleEscape = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return;
      event.preventDefault();
      setYtVideoSizeMode('normal');
      setYtDragPos(null);
      try {
        localStorage.setItem('spytify_yt_video_size_mode', 'normal');
        localStorage.setItem('spytify_yt_video_expanded', 'false');
      } catch {}
    };
    window.addEventListener('keydown', handleEscape);
    return () => window.removeEventListener('keydown', handleEscape);
  }, [ytVideoSizeMode]);


  const wasFullscreenRef = useRef(false);
  useEffect(() => {
    const shouldFullscreen = ytVideoSizeMode === 'fullscreen' && showYoutubeVideo;
    if (shouldFullscreen === wasFullscreenRef.current) return;
    wasFullscreenRef.current = shouldFullscreen;

    (async () => {
      if (isTauriApp) {
        try {
          const { getCurrentWindow } = await import('@tauri-apps/api/window');
          await getCurrentWindow().setFullscreen(shouldFullscreen);
          // In case a previous attempt used the web Fullscreen API, make sure
          // the document is not left fullscreen when we shrink back.
          if (!shouldFullscreen && document.fullscreenElement) {
            await document.exitFullscreen?.();
          }
          return;
        } catch {}
      }
      try {
        if (shouldFullscreen) {
          await document.documentElement.requestFullscreen?.();
        } else if (document.fullscreenElement) {
          await document.exitFullscreen?.();
        }
      } catch {}
    })();
  }, [ytVideoSizeMode, showYoutubeVideo, isTauriApp]);

  // macOS Tauri runs on WKWebView, where backdrop-filter is expensive during
  // scrolling/playback. Flag the engine so CSS can swap blurs for flat tints.
  useEffect(() => {
    if (typeof navigator === 'undefined') return;
    const ua = navigator.userAgent || '';
    const isAppleWebKit = /AppleWebKit/i.test(ua) && !/Chrome|Chromium|Edg\//i.test(ua);
    document.documentElement.classList.toggle('legacy-webkit', isAppleWebKit);
  }, []);

  // The embedded YouTube player must never hijack the app layout with its own
  // element-fullscreen (that is what hides the video header + player bar). Our
  // fullscreen stage is driven by the Tauri window instead.
  useEffect(() => {
    if (typeof document === 'undefined') return;
    const onFullscreenChange = () => {
      const el = document.fullscreenElement;
      if (el && el !== document.documentElement) {
        document.exitFullscreen?.().catch(() => {});
      }
    };
    document.addEventListener('fullscreenchange', onFullscreenChange);
    return () => document.removeEventListener('fullscreenchange', onFullscreenChange);

  }, []);

  // Expose the real player-bar height to CSS so the theater video area always
  // sits flush against it (no page peeking through when the bar is minimized).
  useEffect(() => {
    if (typeof document === 'undefined') return;
    document.documentElement.style.setProperty(
      '--spytify-player-bar-h',
      isPlayerBarMinimized ? '32px' : '52px'
    );
  }, [isPlayerBarMinimized]);

  // When the MV covers the whole layout, the audio visualizer is invisible
  // behind it. Flag it so the canvas stops drawing frames (saves GPU/CPU).
  useEffect(() => {
    if (typeof document === 'undefined') return;
    const covers =
      Boolean(showYoutubeVideo) &&
      (ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen');
    document.documentElement.classList.toggle('video-covers-layout', covers);
    return () => {
      document.documentElement.classList.remove('video-covers-layout');
    };
  }, [showYoutubeVideo, ytVideoSizeMode]);

  const handleYtWindowDragStart = (e: React.PointerEvent<HTMLDivElement>) => {
    if (e.button !== 0) return;
    setShowYtHelp(false);
    // Only allow dragging from the video header bar (never from buttons/selects or inside the video gesture surface)
    const targetEl = e.target as HTMLElement;
    if (targetEl.closest('button, select, input, textarea, a, [data-no-drag], [data-video-gesture-overlay="true"]')) return;
    if (ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen') {
      if (!targetEl.closest('[data-yt-drag-header="true"]')) return;
      const isNativeTauri =
        typeof window !== 'undefined' &&
        Boolean((window as any).__TAURI_INTERNALS__) &&
        !(window as any).__TAURI_WEB_SHIM__;
      if (e.detail < 2 && isNativeTauri) {
        try {
          getCurrentWindow().startDragging().catch(() => {});
        } catch {}
      }
      return;
    }
    const container = e.currentTarget.closest('[data-yt-floating-window]') as HTMLElement | null;
    if (!container) return;

    e.preventDefault();
    ytDragCleanupRef.current?.();
    const rect = container.getBoundingClientRect();
    ytDragRef.current = {
      startMouseX: e.clientX,
      startMouseY: e.clientY,
      startLeft: rect.left,
      startTop: rect.top,
      width: rect.width,
      height: rect.height,
      moved: false,
    };

    const resolveCornerFromRect = (left: number, top: number, w: number, h: number): YtWindowCorner => {
      const isLeft = left + w / 2 < window.innerWidth / 2;
      const isTop = top + h / 2 < window.innerHeight / 2;
      if (isTop && isLeft) return 'top-left';
      if (isTop && !isLeft) return 'top-right';
      if (!isTop && isLeft) return 'bottom-left';
      return 'bottom-right';
    };

    const onPointerMove = (moveEvent: PointerEvent) => {
      const drag = ytDragRef.current;
      if (!drag) return;
      const dx = moveEvent.clientX - drag.startMouseX;
      const dy = moveEvent.clientY - drag.startMouseY;
      if (!drag.moved && Math.hypot(dx, dy) < 4) return;
      drag.moved = true;

      const maxLeft = Math.max(8, window.innerWidth - drag.width - 8);
      const maxTop = Math.max(44, window.innerHeight - drag.height - 8);
      const nextX = Math.min(maxLeft, Math.max(8, drag.startLeft + dx));
      const nextY = Math.min(maxTop, Math.max(44, drag.startTop + dy));
      setYtDragPos({ x: nextX, y: nextY });
      setYtDragHoverCorner(resolveCornerFromRect(nextX, nextY, drag.width, drag.height));
    };

    const finishDrag = (upEvent: PointerEvent) => {
      const drag = ytDragRef.current;
      ytDragRef.current = null;
      ytDragCleanupRef.current = null;
      window.removeEventListener('pointermove', onPointerMove);
      window.removeEventListener('pointerup', finishDrag);
      window.removeEventListener('pointercancel', finishDrag);

      if (drag?.moved) {
        const dx = upEvent.clientX - drag.startMouseX;
        const dy = upEvent.clientY - drag.startMouseY;
        const maxLeft = Math.max(8, window.innerWidth - drag.width - 8);
        const maxTop = Math.max(44, window.innerHeight - drag.height - 8);
        const finalX = Math.min(maxLeft, Math.max(8, drag.startLeft + dx));
        const finalY = Math.min(maxTop, Math.max(44, drag.startTop + dy));
        const targetCorner = resolveCornerFromRect(finalX, finalY, drag.width, drag.height);
        selectYtWindowCorner(targetCorner);
      }
      setYtDragPos(null);
      setYtDragHoverCorner(null);
    };

    ytDragCleanupRef.current = () => {
      window.removeEventListener('pointermove', onPointerMove);
      window.removeEventListener('pointerup', finishDrag);
      window.removeEventListener('pointercancel', finishDrag);
      ytDragRef.current = null;
      setYtDragPos(null);
      setYtDragHoverCorner(null);
    };

    window.addEventListener('pointermove', onPointerMove);
    window.addEventListener('pointerup', finishDrag);
    window.addEventListener('pointercancel', finishDrag);
  };

  const YT_CORNER_OPTIONS: Array<{ id: YtWindowCorner; labelVi: string; labelEn: string }> = [
    { id: 'top-left', labelVi: 'Góc trên trái', labelEn: 'Top-left corner' },
    { id: 'top-right', labelVi: 'Góc trên phải', labelEn: 'Top-right corner' },
    { id: 'bottom-left', labelVi: 'Góc dưới trái', labelEn: 'Bottom-left corner' },
    { id: 'bottom-right', labelVi: 'Góc dưới phải', labelEn: 'Bottom-right corner' },
  ];

  const renderVideoAmbientLayer = () => {
    if (getPerformanceMode() === 'low') return null;
    if (ytVideoSizeMode !== 'full' && ytVideoSizeMode !== 'fullscreen') return null;
    const videoAspect =
      currentTrack?.source === 'local' || currentTrack?.source === 'catalog'
        ? localVideoAspect
        : 16 / 9;
    const containerAspect =
      typeof window !== 'undefined' && window.innerHeight > 76
        ? window.innerWidth / (window.innerHeight - 76)
        : 16 / 9;
    if (Math.abs(videoAspect - containerAspect) < 0.015) return null;
    return (
      <div aria-hidden="true" className="absolute inset-0 z-0 overflow-hidden pointer-events-none rounded-[inherit]">
        {currentTrack?.cover_art ? (
          <img
            src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id, 'hero')}
            alt=""
            referrerPolicy="no-referrer"
            className="w-full h-full object-cover scale-110 blur-3xl opacity-80"
          />
        ) : (
          <div
            className="w-full h-full"
            style={{
              background: `radial-gradient(circle at 50% 45%, ${activeAccentColor}aa, ${activeAccentColor}33 42%, #050507 100%)`,
            }}
          />
        )}
        <div className="absolute inset-0 bg-black/20" />
      </div>
    );
  };

  const renderDesktopYtHeader = (variant: 'youtube' | 'local-lossless' | 'catalog-spytify' = 'youtube') => {
    const isLightHeader = themeMode === 'light';
    const headerBtnClass = isLightHeader
      ? 'p-1 rounded-full bg-slate-900/[0.06] hover:bg-slate-900/[0.14] text-slate-700 hover:text-slate-950 transition-colors cursor-pointer border border-slate-900/10'
      : 'p-1 rounded-full bg-white/10 hover:bg-white/25 text-white/90 hover:text-white transition-colors cursor-pointer border border-white/10';
    const optionClass = isLightHeader ? 'bg-white text-slate-900' : 'bg-[#111111] text-white';

    return (
    <div
      data-yt-drag-header="true"
      onPointerDown={handleYtWindowDragStart}
      data-tauri-drag-region={ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen' ? true : undefined}
      style={{
        transform: 'translateZ(0)',
        willChange: 'transform',
        isolation: 'isolate',
        WebkitAppRegion: ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen' ? 'drag' : 'no-drag',
      } as any}
      title={
        ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen'
          ? language === 'vi'
            ? 'Kéo để di chuyển cửa sổ'
            : 'Drag to move the window'
          : language === 'vi'
          ? 'Kéo để di chuyển sang 4 góc màn hình'
          : 'Drag to move to any corner'
      }
      className={`hidden md:flex absolute top-0 inset-x-0 px-2.5 py-1.5 backdrop-blur-md border-b items-center justify-between gap-2 z-20 pointer-events-auto shadow-md ${
        isLightHeader
          ? 'bg-white/95 border-slate-200/90 text-slate-900'
          : 'bg-black/85 border-white/10 text-white'
      } ${
        ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen'
          ? 'cursor-default'
          : 'cursor-grab active:cursor-grabbing'
      } select-none`}
    >
      <div className="flex items-center gap-1.5 min-w-0 flex-1 pointer-events-none">
        <GripHorizontal className={`w-3.5 h-3.5 flex-shrink-0 ${isLightHeader ? 'text-slate-400' : 'text-zinc-400'}`} />
        <span
          className={`w-2 h-2 rounded-full animate-pulse flex-shrink-0 ${
            variant === 'catalog-spytify'
              ? 'bg-[#ff7a95]'
              : variant === 'local-lossless'
              ? 'bg-emerald-400'
              : 'bg-rose-500'
          }`}
        />
        {variant === 'local-lossless' && (
          <span className={`px-1.5 py-0.5 rounded border text-[9px] font-bold font-mono tracking-wider flex-shrink-0 ${
            isLightHeader
              ? 'bg-emerald-500/15 text-emerald-700 border-emerald-500/35'
              : 'bg-emerald-500/20 text-emerald-300 border-emerald-400/40'
          }`}>
            LOSSLESS
          </span>
        )}
        {variant === 'catalog-spytify' && (
          <span className={`px-1.5 py-0.5 rounded border text-[9px] font-bold font-mono tracking-wider flex-shrink-0 ${
            isLightHeader
              ? 'bg-rose-500/15 text-rose-700 border-rose-500/35'
              : 'bg-[#ff7a95]/20 text-[#ffc2d0] border-[#ff7a95]/40'
          }`}>
            SPYTIFY
          </span>
        )}
        <span className={`text-[11px] font-semibold truncate ${isLightHeader ? 'text-slate-900' : 'text-white drop-shadow'}`}>
          {currentTrack?.title} • {currentTrack?.artist}
        </span>
      </div>
      <div className="flex items-center gap-1.5 flex-shrink-0" style={{ WebkitAppRegion: 'no-drag' } as any}>
        <button
          type="button"
          onMouseEnter={(e) => {
            ytHelpAnchorRef.current = e.currentTarget.getBoundingClientRect();
            setShowYtHelp(true);
          }}
          onMouseLeave={() => setShowYtHelp(false)}
          onFocus={(e) => {
            ytHelpAnchorRef.current = e.currentTarget.getBoundingClientRect();
            setShowYtHelp(true);
          }}
          onBlur={() => setShowYtHelp(false)}
          onClick={(e) => {
            ytHelpAnchorRef.current = e.currentTarget.getBoundingClientRect();
            setShowYtHelp(prev => !prev);
          }}
          className={headerBtnClass}
          aria-label={language === 'vi' ? 'Hướng dẫn điều khiển video' : 'Video controls help'}
        >
          <HelpCircle className="w-3.5 h-3.5" />
        </button>
        {variant === 'youtube' && (
          <>
            <button
              type="button"
              onClick={handleToggleYtCaptions}
              aria-pressed={ytCaptionsEnabled}
              title={
                ytCaptionsEnabled
                  ? (language === 'vi' ? 'Tắt phụ đề (CC)' : 'Turn off subtitles (CC)')
                  : (language === 'vi' ? 'Bật phụ đề (CC)' : 'Turn on subtitles (CC)')
              }
              style={
                ytCaptionsEnabled
                  ? {
                      backgroundColor: `${accentColor}26`,
                      borderColor: `${accentColor}70`,
                      color: accentColor,
                    }
                  : undefined
              }
              className={headerBtnClass}
            >
              <Subtitles className="w-3.5 h-3.5" />
            </button>
            <select
            value={ytQuality}
            onChange={e => handleYtQualityChange(e.target.value)}
            title={language === 'vi' ? 'Chọn độ phân giải' : 'Video quality'}
            className={`h-6 rounded-md border px-1 text-[10px] outline-none cursor-pointer transition-colors ${
              isLightHeader
                ? 'border-slate-900/12 bg-slate-900/[0.06] text-slate-800 hover:bg-slate-900/[0.12]'
                : 'border-white/10 bg-white/10 text-white/90 hover:bg-white/20'
            }`}
          >
            <option value="default" className={optionClass}>Auto</option>
            <option value="hd2160" className={optionClass}>2160p</option>
            <option value="hd1440" className={optionClass}>1440p</option>
            <option value="hd1080" className={optionClass}>1080p</option>
            <option value="hd720" className={optionClass}>720p</option>
            <option value="large" className={optionClass}>480p</option>
            <option value="medium" className={optionClass}>360p</option>
          </select>
          </>
        )}
        {ytVideoSizeMode !== 'full' && ytVideoSizeMode !== 'fullscreen' && (
          <div
            className={`grid grid-cols-2 gap-[3px] p-1 rounded-md border ${
              isLightHeader
                ? 'bg-slate-900/[0.05] border-slate-900/10'
                : 'bg-white/[0.08] border-white/10'
            }`}
            role="group"
            aria-label={language === 'vi' ? 'Chọn góc hiển thị video' : 'Select video corner'}
          >
            {YT_CORNER_OPTIONS.map((opt) => {
              const isCornerActive = ytWindowCorner === opt.id;
              return (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => selectYtWindowCorner(opt.id)}
                  title={language === 'vi' ? opt.labelVi : opt.labelEn}
                  className={`w-2 h-2 rounded-[2px] transition-colors cursor-pointer ${
                    isLightHeader
                      ? isCornerActive
                        ? 'bg-slate-900'
                        : 'bg-slate-900/25 hover:bg-slate-900/60'
                      : isCornerActive
                      ? 'bg-white'
                      : 'bg-white/30 hover:bg-white/75'
                  }`}
                />
              );
            })}
          </div>
        )}
        <button
          type="button"
          onClick={toggleYtVideoSizeMode}
          className={headerBtnClass}
          title={
            ytVideoSizeMode === 'fullscreen'
              ? language === 'vi'
                ? 'Thu nhỏ video'
                : 'Shrink video'
              : ytVideoSizeMode === 'full'
              ? language === 'vi'
                ? 'Phóng to toàn màn hình'
                : 'Fullscreen'
              : ytVideoSizeMode === 'expanded'
              ? language === 'vi'
                ? 'Phóng to toàn bộ layout'
                : 'Expand to full layout'
              : language === 'vi'
              ? 'Phóng to video'
              : 'Enlarge video'
          }
        >
          {ytVideoSizeMode === 'fullscreen' ? (
            <Minimize2 className="w-3.5 h-3.5" />
          ) : ytVideoSizeMode === 'full' ? (
            <Maximize className="w-3.5 h-3.5" />
          ) : (
            <Maximize2 className="w-3.5 h-3.5" />
          )}
        </button>
        <button
          type="button"
          onClick={handleToggleYoutubeVideo}
          className={headerBtnClass}
          title={
            variant === 'local-lossless'
              ? language === 'vi'
                ? 'Thu nhỏ Video'
                : 'Minimize Video'
              : language === 'vi'
              ? 'Thu nhỏ MV'
              : 'Minimize MV'
          }
        >
          <X className="w-3.5 h-3.5" />
        </button>
      </div>
      {showYtHelp && typeof document !== 'undefined' && (() => {
        const rect = ytHelpAnchorRef.current;
        const popW = 288;
        const left = rect
          ? Math.max(12, Math.min(Math.round(rect.right - popW), window.innerWidth - popW - 12))
          : Math.max(12, window.innerWidth - popW - 12);
        const openAbove = rect ? rect.bottom + 215 > window.innerHeight : false;
        const posStyle: React.CSSProperties = rect
          ? openAbove
            ? { left, bottom: Math.max(12, Math.round(window.innerHeight - rect.top + 8)) }
            : { left, top: Math.max(12, Math.round(rect.bottom + 8)) }
          : { top: 56, right: 12 };

        return createPortal(
          <div
            style={posStyle}
            className={`fixed z-[300] w-72 rounded-2xl border p-3.5 shadow-2xl backdrop-blur-xl pointer-events-none ${
              isLightHeader
                ? 'border-slate-200 bg-white/95 text-slate-900'
                : 'border-white/15 bg-[#0a0a0a]/95 text-white'
            }`}
          >
            <div className="mb-2 flex items-center gap-2 text-xs font-semibold">
              <HelpCircle className="w-4 h-4" />
              {language === 'vi' ? 'Điều khiển video' : 'Video controls'}
            </div>
            <div className={`space-y-1.5 text-[11px] leading-relaxed ${isLightHeader ? 'text-slate-600' : 'text-zinc-300'}`}>
              <p>{language === 'vi' ? 'Nút lưới: mở rộng layout' : 'Grid button: expand layout'}</p>
              <p>{language === 'vi' ? 'Nút mũi tên: phóng to toàn màn hình' : 'Arrow button: fullscreen'}</p>
              <p>{language === 'vi' ? 'Escape: thu nhỏ về ban đầu' : 'Escape: reset to original layout'}</p>
              <p>{language === 'vi' ? 'Space: dừng / phát' : 'Space: pause / play'}</p>
              <p>{language === 'vi' ? '← / →: tua 5 giây, giữ để tua nhanh' : '← / →: seek 5s, hold to seek fast'}</p>
              <p>{language === 'vi' ? 'Kéo thanh tiêu đề video để di chuyển cửa sổ' : 'Drag the video title bar to move the window'}</p>
            </div>
          </div>,
          document.body
        );
      })()}
    </div>
    );
  };

  // ─── WALL-CLOCK TIME TICKER (IMMUNE TO BACKGROUND TAB THROTTLING) ────────
  useEffect(() => {
    if (!isPlaying) return;
    const interval = setInterval(() => {
      const track = currentTrackRef.current;
      if (!track || !isPlayingRef.current) return;

      // On Mobile Remote Client: smoothly advance timeline locally while Desktop is playing
      if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
        const maxDur = Math.max(durationRef.current || 0, track.duration_secs || 0);
        const nextTime = (currentTimeRef.current || 0) + 0.5;
        if (maxDur <= 0 || nextTime <= maxDur) {
          currentTimeRef.current = nextTime;
          commitDisplayTime(nextTime);
        }
        return;
      }

      let curTime = 0;
      const trueDur = Math.max(durationRef.current || 0, track.duration_secs || 0);

      const isAudioElement =
        track.source === 'local' ||
        track.source === 'audius' ||
        (track.source === 'youtube' && ytMusicFallbackActiveRef.current);

      if (isAudioElement) {
        const audio = activeAudioChannelRef.current === 1 ? onlineAudio1Ref.current : onlineAudio2Ref.current;
        if (audio && !audio.paused) {
          if (desktopSeekCooldownRef.current && Date.now() < desktopSeekCooldownRef.current.expiresAt) {
            if (Math.abs(audio.currentTime - desktopSeekCooldownRef.current.targetTime) > 3.0) {
              curTime = desktopSeekCooldownRef.current.targetTime;
            } else {
              desktopSeekCooldownRef.current = null;
              curTime = audio.currentTime;
            }
          } else {
            curTime = audio.currentTime;
          }
          currentTimeRef.current = curTime;
          if (!isTrayModeRef.current) {
            commitDisplayTime(curTime);
          }
          if (audio.duration > 0 && isFinite(audio.duration) && Math.abs(audio.duration - durationRef.current) > 0.5) {
            durationRef.current = audio.duration;
            if (!isTrayModeRef.current) setDuration(audio.duration);
          }
        } else {
          if (audio && audio.ended && audio.currentTime > 3 && !crossfadeActiveRef.current) {
            triggerTrackEndedOnceRef.current();
            return;
          }
          curTime = currentTimeRef.current || 0;
        }
      } else if (track.source === 'youtube' || track.source === 'soundcloud') {
        const hasStreamStarted =
          track.source === 'youtube'
            ? ytHasStartedPlayingRef.current
            : scHasStartedPlayingRef.current;
        if (!hasStreamStarted) {
          curTime = currentTimeRef.current || 0;
        } else if (desktopSeekCooldownRef.current && Date.now() < desktopSeekCooldownRef.current.expiresAt) {
          // Hold target position while YouTube/SoundCloud finishes buffering the seek
          curTime = desktopSeekCooldownRef.current.targetTime;
          currentTimeRef.current = curTime;
          accumulatedTimeRef.current = curTime;
          if (isPlayingRef.current) playStartTimestampRef.current = Date.now();
        } else {
          if (!playStartTimestampRef.current && isPlayingRef.current) {
            playStartTimestampRef.current = Date.now();
          }
          if (playStartTimestampRef.current) {
            const elapsed = accumulatedTimeRef.current + (Date.now() - playStartTimestampRef.current) / 1000;
            curTime = elapsed;
            currentTimeRef.current = elapsed;
            if (!isTrayModeRef.current) {
              commitDisplayTime(elapsed);
            }

            // Safety fallback: auto-skip cleanly when elapsed exceeds true duration (+2.0s grace period)
            if (trueDur > 0 && elapsed >= (trueDur + 2.0)) {
              triggerTrackEndedOnceRef.current();
              return;
            }
          }
        }
      } else {
        curTime = currentTimeRef.current || 0;
      }

      // On Desktop Host, broadcast lightweight playback state ticks regularly so Mobile Remote stays in sync
      if ((isConnectHostActiveRef.current || spytifyConnect.getIsHostRunning()) && isPlayingRef.current) {
        spytifyConnect.broadcastPlaybackState({
          currentTrack: currentTrackRef.current,
          isPlaying: true,
          currentTime: curTime,
          duration: trueDur > 0 ? trueDur : (durationRef.current || 0),
          volume: volumeRef.current,
          lanStreamBaseUrl: lanStreamBaseUrlRef.current,
          activeDeviceId: 'desktop',
          activeDeviceName: 'Spytify Desktop',
          timestamp: Date.now(),
        }, false);
      }

      if (isTrayModeRef.current) return;

      // ─── SPOTIFY-STYLE EQUAL-POWER CROSSFADE TRIGGER ───
      const cfSecs = crossfadeDurationRef.current;
      const isMobileWeb = typeof window !== 'undefined' && (
        Boolean((window as any).__TAURI_WEB_SHIM__) ||
        window.innerWidth < 768 ||
        /iPhone|iPad|iPod|Android/i.test(navigator.userAgent)
      );
      const isPlayingViaIframe = currentTrack?.source === 'youtube' && !ytMusicFallbackActiveRef.current;
      
      // On mobile web when using a single YouTube iframe, you CANNOT overlap two audios in one iframe!
      // Triggering 12s early would abruptly cut off the last 12s of the song!
      // Only trigger early if we have true dual audio channels (desktop) or dual HTML5 audio elements.
      const canDoEarlyOverlap = !isMobileWeb || !isPlayingViaIframe;
      const isRepeatOne = repeatModeRef.current === 'one';
      const effectiveCfSecs = computeEffectiveCrossfadeSecs(cfSecs, trueDur, canDoEarlyOverlap);
      const remaining = trueDur - curTime;
      const upcomingCandidate =
        effectiveUpcomingTrackRef.current ||
        (shouldNextBeNewDiscovery()
          ? (preloadedNextTrackRef.current || upcomingTrack)
          : (upcomingTrack || preloadedNextTrackRef.current));
      const nextCrossfadeCandidate = selectCrossfadeCandidate(
        repeatModeRef.current,
        currentTrack,
        upcomingCandidate
      );

      // Proactive pre-crossfade runway (up to max 12s crossfade + 15s runway): pre-verify & resolve blocked track before overlap begins
      if (
        !isRepeatOne &&
        !crossfadeActiveRef.current &&
        !isSkippingRef.current &&
        trueDur > 12 &&
        curTime > 3 &&
        remaining <= Math.max(effectiveCfSecs + 15, 22) &&
        remaining > 1.5 &&
        nextCrossfadeCandidate?.source === 'youtube' &&
        !checkIsLiveTrack(nextCrossfadeCandidate)
      ) {
        prevalidateTrackForSeamlessSwitchRef.current(nextCrossfadeCandidate);
      }

      if (
        cfSecs > 0 &&
        !crossfadeActiveRef.current &&
        !isSkippingRef.current &&
        trueDur > 10 &&
        curTime > 5 &&
        remaining <= effectiveCfSecs &&
        remaining >= 0.2
      ) {
        let shouldWaitForPrecheck = false;
        if (!isRepeatOne && nextCrossfadeCandidate?.source === 'youtube' && !checkIsLiveTrack(nextCrossfadeCandidate)) {
          const nextVid = extractCleanYtId(nextCrossfadeCandidate.path_or_url || nextCrossfadeCandidate.id);
          if (nextVid) {
            const existingAlt = blockedYtVideoIdsRef.current.has(nextVid)
              ? getCachedUnblockedVideoId(nextCrossfadeCandidate.title, nextCrossfadeCandidate.artist, nextVid, blockedYtVideoIdsRef.current)
              : null;
            const isNextReady =
              verifiedYtPlayableIdsRef.current.has(nextVid) ||
              (blockedYtVideoIdsRef.current.has(nextVid) &&
                Boolean((existingAlt && verifiedYtPlayableIdsRef.current.has(existingAlt)) || preloadedYtStreamsRef.current.has(nextVid)));
            if (!isNextReady && remaining > 3.5) {
              shouldWaitForPrecheck = true;
              prevalidateTrackForSeamlessSwitchRef.current(nextCrossfadeCandidate);
            }
          }
        }
        if (!shouldWaitForPrecheck) {
          crossfadeRemainingSecsRef.current = remaining;
          crossfadeActiveRef.current = true;
          handleNextRef.current?.(false, canDoEarlyOverlap);
        }
      }

      // Update real-time countdown when 10s or less remains
      if (!isRepeatOne && trueDur > 15 && curTime > 5) {
        const remaining = trueDur - curTime;
        if (remaining <= 10 && remaining >= 1) {
          if (isNextTrackPopupEnabledRef.current) {
            const useNew = shouldNextBeNewDiscovery();
            const nextOne = useNew
              ? (preloadedNextTrackRef.current || upcomingTrack)
              : (upcomingTrack || preloadedNextTrackRef.current);
            if (nextOne) {
              setNextTrackPopup(prev => ({
                title: nextOne.title,
                artist: nextOne.artist,
                thumbnail: nextOne.cover_art || undefined,
                source: nextOne.source,
                modeLabel: getPlaylistModeLabel(activeQueueContextRef.current),
                isCountdown: true,
                remainingSecs: Math.round(remaining),
                alternatives: prev?.alternatives || preloadedAlternativesRef.current.slice(0, 10),
              }));
            }
          }
        }
      }
    }, 500);
    return () => clearInterval(interval);
  }, [isPlaying, upcomingTrack, commitDisplayTime]);

  // ─── AUTO-SUSPEND WEB AUDIO CONTEXT WHEN PAUSED ──────────────────────────
  useEffect(() => {
    if (isPlaying) {
      resumeAudioContextIfCreated();
      return;
    }
    const sessionAtPause = playSessionIdRef.current;
    const timer = window.setTimeout(() => {
      if (!isPlayingRef.current && playSessionIdRef.current === sessionAtPause) {
        suspendAudioContextIfIdle();
      }
    }, 10_000);
    return () => window.clearTimeout(timer);
  }, [isPlaying]);

  // ─── INSTANT RESYNC WHEN SWITCHING BACK TO APP WINDOW ────────────────────
  const syncPlaybackStateNow = useCallback(async () => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') return;
    const track = currentTrackRef.current;
    if (!track) return;

    if (track.source === 'local') {
      if (onlineAudioRef.current && onlineAudioRef.current.src) {
        const playing = !onlineAudioRef.current.paused;
        isPlayingRef.current = playing;
        setIsPlaying(playing);
        currentTimeRef.current = onlineAudioRef.current.currentTime;
        commitDisplayTime(onlineAudioRef.current.currentTime, true);
        if (onlineAudioRef.current.duration > 0 && !isNaN(onlineAudioRef.current.duration)) {
          durationRef.current = onlineAudioRef.current.duration;
          setDuration(onlineAudioRef.current.duration);
        }
      } else {
        try {
          const status = await invoke<PlaybackStatus>('get_playback_status');
          isPlayingRef.current = status.is_playing;
          setIsPlaying(status.is_playing);
          currentTimeRef.current = status.current_time_secs;
          commitDisplayTime(status.current_time_secs, true);
          if (status.duration_secs > 0) {
            durationRef.current = status.duration_secs;
            setDuration(status.duration_secs);
          }
        } catch {}
      }
    } else if (track.source === 'audius' || (track.source === 'youtube' && ytMusicFallbackActiveRef.current)) {
      if (onlineAudioRef.current) {
        const playing = !onlineAudioRef.current.paused;
        isPlayingRef.current = playing;
        setIsPlaying(playing);
        currentTimeRef.current = onlineAudioRef.current.currentTime;
        commitDisplayTime(onlineAudioRef.current.currentTime, true);
        if (onlineAudioRef.current.duration > 0 && !isNaN(onlineAudioRef.current.duration)) {
          durationRef.current = onlineAudioRef.current.duration;
          setDuration(onlineAudioRef.current.duration);
        }
      }
    } else if (isPlayingRef.current && playStartTimestampRef.current) {
      // Instantly recalculate true elapsed time from real system clock!
      const elapsed = accumulatedTimeRef.current + (Date.now() - playStartTimestampRef.current) / 1000;
      currentTimeRef.current = elapsed;
      commitDisplayTime(elapsed, true);
      // Ping YouTube to ensure state is fresh
      const activeYtTarget = activeYtChannelRef.current === 1 ? ytIframe1Ref.current : ytIframe2Ref.current;
      if (track.source === 'youtube' && activeYtTarget?.contentWindow) {
        activeYtTarget.contentWindow.postMessage(
          JSON.stringify({ event: 'listening', id: activeYtChannelRef.current, channel: 'widget' }), '*'
        );
      }
    } else {
      commitDisplayTime(currentTimeRef.current || accumulatedTimeRef.current || 0, true);
      setIsPlaying(isPlayingRef.current);
      if (durationRef.current > 0) setDuration(durationRef.current);
    }
  }, [commitDisplayTime]);

  useEffect(() => {
    window.addEventListener('focus', syncPlaybackStateNow);
    return () => {
      window.removeEventListener('focus', syncPlaybackStateNow);
    };
  }, [syncPlaybackStateNow]);

  useEffect(() => {
    const onMsg = (event: MessageEvent) => {
      try {
        // If this device is acting as a remote control for Desktop, ignore local dormant iframe messages
        if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
          return;
        }

        const isFrom1 = ytIframe1Ref.current && event.source === ytIframe1Ref.current.contentWindow;
        const isFrom2 = ytIframe2Ref.current && event.source === ytIframe2Ref.current.contentWindow;
        const isFromSc1 = scIframe1Ref.current && event.source === scIframe1Ref.current.contentWindow;
        const isFromSc2 = scIframe2Ref.current && event.source === scIframe2Ref.current.contentWindow;
        const isFromSc = isFromSc1 || isFromSc2;
        const scChannel: 1 | 2 = isFromSc1 ? 1 : 2;

        // Bỏ qua tin nhắn không phải từ iframe của Spytify
        if (!isFrom1 && !isFrom2 && !isFromSc) {
          return;
        }

        const ytChannel: 1 | 2 = isFrom1 ? 1 : 2;
        if (isFrom1) ytIframeReady1Ref.current = true;
        if (isFrom2) ytIframeReady2Ref.current = true;
        const data = typeof event.data === 'string' ? JSON.parse(event.data) : event.data;
        if (!data) return;

        const tryRecoverBackgroundPause = () => {
          if (
            isBackgroundPlayEnabledRef.current &&
            !userInitiatedPauseRef.current &&
            !ytMusicFallbackActiveRef.current &&
            (document.hidden || Date.now() - lastHiddenAtRef.current < 3500)
          ) {
            sendYtCmd('playVideo', [], ytChannel);
            setTimeout(() => {
              if (isPlayingRef.current && !userInitiatedPauseRef.current && currentTrackRef.current?.source === 'youtube') {
                sendYtCmd('playVideo', [], ytChannel);
              }
            }, 150);
            setTimeout(() => {
              if (isPlayingRef.current && !userInitiatedPauseRef.current && currentTrackRef.current?.source === 'youtube') {
                sendYtCmd('playVideo', [], ytChannel);
              }
            }, 450);
            return true;
          }
          return false;
        };

        // YouTube events: onReady
        if (data.event === 'onReady') {
          if (ytChannel === activeYtChannelRef.current && currentTrackRef.current?.source === 'youtube') {
            if (ytMvHandoffActiveRef.current) {
              sendYtCmd('mute', [], ytChannel);
              sendYtCmd('setVolume', [0], ytChannel);
            } else {
              const curVol = volumeRef.current;
              if (curVol > 0) {
                sendYtCmd('unMute', [], ytChannel);
              } else {
                sendYtCmd('mute', [], ytChannel);
              }
              if (!crossfadeActiveRef.current) {
                sendYtCmd('setVolume', [toPerceptualPlayerPercent(curVol)], ytChannel);
              }
            }
            if (isPlayingRef.current) {
              sendYtCmd('playVideo', [], ytChannel);
            }
            sendYtCmd('setPlaybackRate', [playbackRateRef.current], ytChannel);
            // onReady simply confirms iframe widget initialization.
            // Do NOT mark ytHasStartedPlayingRef or cancel watchdog timer here,
            // as embed-blocked videos also fire onReady before showing error screen.
          }
        }

        // Tự động giải phóng khi video ở trạng thái CUED (info: 5) hoặc UNSTARTED (info: -1)
        if (data.event === 'onStateChange' && (data.info === 5 || data.info === -1)) {
          if (
            ytChannel === activeYtChannelRef.current &&
            currentTrackRef.current?.source === 'youtube' &&
            isPlayingRef.current &&
            (!ytMusicFallbackActiveRef.current || ytMvHandoffActiveRef.current)
          ) {
            if (ytMvHandoffActiveRef.current) {
              sendYtCmd('mute', [], ytChannel);
              sendYtCmd('setVolume', [0], ytChannel);
            } else {
              const curVol = volumeRef.current;
              if (curVol > 0) {
                sendYtCmd('unMute', [], ytChannel);
              } else {
                sendYtCmd('mute', [], ytChannel);
              }
              if (!crossfadeActiveRef.current) {
                sendYtCmd('setVolume', [toPerceptualPlayerPercent(curVol)], ytChannel);
              }
            }
            sendYtCmd('playVideo', [], ytChannel);
          }
        }

        if (data.event === 'onError') {
          if (ytChannel !== activeYtChannelRef.current || currentTrackRef.current?.source !== 'youtube') return;
          if (ytMvHandoffActiveRef.current) {
            const failedVid = ytChannel === 1 ? latestYtVideoId1Ref.current : latestYtVideoId2Ref.current;
            if (failedVid) {
              blockedYtVideoIdsRef.current.add(failedVid);
            }
            const wasOriginalVid = Boolean(
              failedVid && originalYtVideoIdRef.current && failedVid === originalYtVideoIdRef.current
            );
            clearYtMvHandoff();
            unmountAllYtIframes();
            if (wasOriginalVid && ytMusicFallbackActiveRef.current) {
              void handleToggleYoutubeVideoRef.current();
            } else if (ytMusicFallbackActiveRef.current) {
              showNotification(
                language === 'vi'
                  ? '⚠️ Video bị chặn nhúng — đang giữ nguyên âm thanh.'
                  : '⚠️ Video is embed-blocked — keeping audio playing.'
              );
            }
            return;
          }
          const erroredTrack = currentTrackRef.current;
          console.warn('[YouTube Player] Embed blocked or unavailable, code:', data.info);
          handleYouTubeBlockedOrStalledRef.current(erroredTrack);
        }

        if (data.event === 'onStateChange') {
          if (ytChannel === activeYtChannelRef.current && currentTrackRef.current?.source === 'youtube') {
            if (data.info === 1) {
              // State 1: PLAYING - genuine playback began
              const activeVidPlaying = ytChannel === 1 ? latestYtVideoId1Ref.current : latestYtVideoId2Ref.current;
              if (activeVidPlaying) {
                verifiedYtPlayableIdsRef.current.add(activeVidPlaying);
                if (
                  currentTrackRef.current &&
                  originalYtVideoIdRef.current &&
                  activeVidPlaying !== originalYtVideoIdRef.current
                ) {
                  resolvedAltYtVideoIdRef.current = activeVidPlaying;
                  setCachedUnblockedVideoId(currentTrackRef.current.title, currentTrackRef.current.artist, activeVidPlaying);
                }
              }
              if (ytMvHandoffActiveRef.current) {
                completeYtMvHandoff(ytChannel);
                if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
                if (ytUnavailableRetryTimerRef.current) clearTimeout(ytUnavailableRetryTimerRef.current);
                return;
              }
              if (pendingYtSeekRef.current && pendingYtSeekRef.current > 2) {
                const seekSec = pendingYtSeekRef.current;
                pendingYtSeekRef.current = null;
                sendYtCmd('seekTo', [seekSec, true], ytChannel);
              }
              isPlayingRef.current = true;
              setIsPlaying(true);
              sendYtCmd('setPlaybackRate', [playbackRateRef.current], ytChannel);
              if (!playStartTimestampRef.current) {
                playStartTimestampRef.current = Date.now();
              }
              ytHasStartedPlayingRef.current = true;
              if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
              if (ytUnavailableRetryTimerRef.current) clearTimeout(ytUnavailableRetryTimerRef.current);
            } else if (data.info === 3) {
              // State 3: BUFFERING - gia hạn watchdog thêm 1 lần để tránh skip oan khi mạng chậm
              if (!ytHasStartedPlayingRef.current && !ytBufferingExtendedRef.current && ytUnavailableTimerRef.current) {
                ytBufferingExtendedRef.current = true;
                clearTimeout(ytUnavailableTimerRef.current);
                const bufferedTrack = currentTrackRef.current;
                const sessionAtBuffer = playSessionIdRef.current;
                ytUnavailableTimerRef.current = setTimeout(() => {
                  if (
                    playSessionIdRef.current === sessionAtBuffer &&
                    !ytHasStartedPlayingRef.current &&
                    currentTrackRef.current?.source === 'youtube' &&
                    currentTrackRef.current?.id === bufferedTrack?.id &&
                    !ytMusicFallbackActiveRef.current
                  ) {
                    console.warn('[YouTube Watchdog] Buffering timed out after 4s. Triggering recovery...');
                    handleYouTubeBlockedOrStalledRef.current(currentTrackRef.current);
                  }
                }, 3200);
              }
            } else if (data.info === 2) {
              // State 2: PAUSED
              // Bỏ qua trạng thái pause thoáng qua ngay sau khi chuyển bài (YouTube phát tín hiệu cued/buffering)
              const elapsedSinceSwitchMs = Date.now() - ytLastSwitchAtRef.current;
              const expectedVid = ytChannel === 1 ? latestYtVideoId1Ref.current : latestYtVideoId2Ref.current;
              const confirmedVid = ytChannel === 1 ? ytConfirmedVideoId1Ref.current : ytConfirmedVideoId2Ref.current;
              const isVideoConfirmed = !expectedVid || confirmedVid === expectedVid;
              if (
                shouldIgnoreYouTubePauseEvent({
                  userInitiatedPause: userInitiatedPauseRef.current,
                  elapsedSinceSwitchMs,
                  hasStartedPlaying: ytHasStartedPlayingRef.current,
                  isVideoConfirmed,
                  isInfoDelivery: false,
                })
              ) {
                return;
              }
              if (tryRecoverBackgroundPause()) return;

              // If YouTube pauses right at the last 2.5s of the track (e.g. 4:17/4:18 freeze), treat as ended
              const nearEndCur = currentTimeRef.current;
              const nearEndDur = Math.max(durationRef.current || 0, currentTrackRef.current?.duration_secs || 0);
              if (
                !userInitiatedPauseRef.current &&
                !crossfadeActiveRef.current &&
                !ytExpectStartNearZeroRef.current &&
                nearEndDur > 5 &&
                nearEndCur >= nearEndDur - 2.5 &&
                (Date.now() - ytLastSwitchAtRef.current) > 1200
              ) {
                triggerTrackEndedOnceRef.current();
                return;
              }

              // If YouTube self-paused right after mount without user action and video has not played:
              // this means YouTube halted due to embed-restriction (101/150) or playback failure!
              if (!userInitiatedPauseRef.current && (!ytHasStartedPlayingRef.current || currentTimeRef.current === 0)) {
                console.warn('[YouTube Player] Self-paused at 0:00 without user input. Triggering unblocked fallback...');
                handleYouTubeBlockedOrStalledRef.current(currentTrackRef.current);
                return;
              }

              isPlayingRef.current = false;
              setIsPlaying(false);
              if (playStartTimestampRef.current) {
                accumulatedTimeRef.current += (Date.now() - playStartTimestampRef.current) / 1000;
                playStartTimestampRef.current = null;
              }
            } else if (data.info === 0) {
              // Bỏ qua nếu crossfade đang chuyển bài chéo, vừa chuyển bài, hoặc đang đợi video tua lại về 0:00
              if (
                !crossfadeActiveRef.current &&
                !ytExpectStartNearZeroRef.current &&
                (Date.now() - ytLastSwitchAtRef.current) > 1200
              ) {
                const cur = currentTimeRef.current;
                const dur = durationRef.current;
                if (dur > 8 && dur - cur > 6) {
                  console.warn('[YouTube] info=0 fired prematurely before finish. Ignoring.');
                  return;
                }
                triggerTrackEndedOnceRef.current();
              }
            }
          }
        }
        if (data.event === 'infoDelivery' && data.info) {
          if (ytChannel === activeYtChannelRef.current && currentTrackRef.current?.source === 'youtube') {
            const expectedVid = ytChannel === 1 ? latestYtVideoId1Ref.current : latestYtVideoId2Ref.current;
            const infoVid = data.info?.videoData?.video_id;
            if (infoVid && expectedVid && infoVid !== expectedVid) {
              return;
            }
            if (infoVid && expectedVid && infoVid === expectedVid) {
              if (ytChannel === 1) ytConfirmedVideoId1Ref.current = expectedVid;
              else ytConfirmedVideoId2Ref.current = expectedVid;
            }
            const confirmedVid = ytChannel === 1 ? ytConfirmedVideoId1Ref.current : ytConfirmedVideoId2Ref.current;
            const isVideoConfirmed = !expectedVid || confirmedVid === expectedVid;
            const elapsedSinceSwitchMs = Date.now() - ytLastSwitchAtRef.current;
            const withinSwitchWindow = elapsedSinceSwitchMs < 4000;
            const hasMatchingVideoId = Boolean(infoVid && expectedVid && infoVid === expectedVid);
            const isCurLive = checkIsLiveTrack(currentTrackRef.current);
            if (typeof data.info.currentTime === 'number' && !ytMvHandoffActiveRef.current) {
              const rawCur = data.info.currentTime;
              if (
                shouldAcceptYouTubeInfoTime({
                  rawCurrentTime: rawCur,
                  isVideoConfirmed,
                  hasMatchingVideoId,
                  elapsedSinceSwitchMs,
                  expectStartNearZero: ytExpectStartNearZeroRef.current,
                })
              ) {
                if (
                  rawCur > 0 &&
                  (isVideoConfirmed ||
                    canConfirmYouTubeVideoFromTime({
                      rawCurrentTime: rawCur,
                      elapsedSinceSwitchMs,
                      hasMatchingVideoId,
                    }))
                ) {
                  ytHasStartedPlayingRef.current = true;
                  if (expectedVid) {
                    if (ytChannel === 1) ytConfirmedVideoId1Ref.current = expectedVid;
                    else ytConfirmedVideoId2Ref.current = expectedVid;
                  }
                  if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
                  if (ytUnavailableRetryTimerRef.current) clearTimeout(ytUnavailableRetryTimerRef.current);
                }
                // Guard against YouTube Live streams sending DVR/epoch timestamps
                if (isCurLive || rawCur > 86400) {
                  durationRef.current = 0;
                  if (!isTrayModeRef.current) setDuration(0);
                } else if (rawCur >= 0) {
                  if (desktopSeekCooldownRef.current && Date.now() < desktopSeekCooldownRef.current.expiresAt) {
                    if (Math.abs(rawCur - desktopSeekCooldownRef.current.targetTime) > 3.0) {
                      // Stale pre-seek packet from YouTube iframe! Ignore it so we don't snap back!
                      return;
                    } else {
                      desktopSeekCooldownRef.current = null;
                    }
                  }
                  if (rawCur <= 3.0 && (rawCur > 0 || elapsedSinceSwitchMs >= 200)) {
                    ytExpectStartNearZeroRef.current = false;
                  }
                  if (rawCur >= 3.0) {
                    consecutiveAutoSkipsRef.current = 0;
                  }
                  currentTimeRef.current = rawCur;
                  accumulatedTimeRef.current = rawCur;
                  if (isPlayingRef.current) playStartTimestampRef.current = Date.now();
                  if (!isTrayModeRef.current) commitDisplayTime(rawCur);
                }
              }
            }
            if (typeof data.info.duration === 'number') {
              const ignoreStaleDuration =
                ytExpectStartNearZeroRef.current && !hasMatchingVideoId && elapsedSinceSwitchMs < 1500;
              if (isCurLive) {
                const durChanged = durationRef.current !== 0;
                durationRef.current = 0;
                if (!isTrayModeRef.current && durChanged) setDuration(0);
              } else if (!ignoreStaleDuration && (isVideoConfirmed || !withinSwitchWindow) && data.info.duration > 0 && data.info.duration < 86400) {
                const durChanged = Math.abs(data.info.duration - durationRef.current) > 0.5;
                durationRef.current = data.info.duration;
                if (!isTrayModeRef.current && durChanged) setDuration(data.info.duration);
              }
            }
            if (data.info.muted === true && volumeRef.current > 0 && !crossfadeActiveRef.current && !ytMvHandoffActiveRef.current) {
              sendYtCmd('unMute', [], ytChannel);
              sendYtCmd('setVolume', [toPerceptualPlayerPercent(volumeRef.current)], ytChannel);
            }
            if (data.info.playerState === 1) {
              if (isVideoConfirmed || hasMatchingVideoId || elapsedSinceSwitchMs >= 450) {
                if (ytMvHandoffActiveRef.current) {
                  completeYtMvHandoff(ytChannel);
                  if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
                  if (ytUnavailableRetryTimerRef.current) clearTimeout(ytUnavailableRetryTimerRef.current);
                  return;
                }
                ytHasStartedPlayingRef.current = true;
                if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
                if (ytUnavailableRetryTimerRef.current) clearTimeout(ytUnavailableRetryTimerRef.current);
                const wasPlaying = isPlayingRef.current;
                isPlayingRef.current = true;
                if (!playStartTimestampRef.current) playStartTimestampRef.current = Date.now();
                if (!isTrayModeRef.current && !wasPlaying) setIsPlaying(true);
                if (!crossfadeActiveRef.current) {
                  const curVol = volumeRef.current;
                  const volPct = toPerceptualPlayerPercent(curVol);
                  sendYtCmd(curVol === 0 ? 'mute' : 'unMute', [], ytChannel);
                  sendYtCmd('setVolume', [volPct], ytChannel);
                }
              }
            }
            if (data.info.playerState === 0) {
              if (
                !crossfadeActiveRef.current &&
                !ytExpectStartNearZeroRef.current &&
                (Date.now() - ytLastSwitchAtRef.current) > 1200
              ) {
                const cur = currentTimeRef.current;
                const dur = durationRef.current;
                if (dur > 8 && dur - cur > 6) {
                  console.warn('[YouTube infoDelivery] playerState=0 fired prematurely before finish. Ignoring.');
                  return;
                }
                triggerTrackEndedOnceRef.current();
              }
            }
            if (data.info.playerState === 2) {
              if (
                shouldIgnoreYouTubePauseEvent({
                  userInitiatedPause: userInitiatedPauseRef.current,
                  elapsedSinceSwitchMs,
                  hasStartedPlaying: ytHasStartedPlayingRef.current,
                  isVideoConfirmed,
                  isInfoDelivery: true,
                })
              ) {
                return;
              }
              if (tryRecoverBackgroundPause()) return;
              const nearEndCur = currentTimeRef.current;
              const nearEndDur = Math.max(durationRef.current || 0, currentTrackRef.current?.duration_secs || 0);
              if (
                !userInitiatedPauseRef.current &&
                !crossfadeActiveRef.current &&
                !ytExpectStartNearZeroRef.current &&
                nearEndDur > 5 &&
                nearEndCur >= nearEndDur - 2.5 &&
                (Date.now() - ytLastSwitchAtRef.current) > 1200
              ) {
                triggerTrackEndedOnceRef.current();
                return;
              }
              isPlayingRef.current = false;
              if (playStartTimestampRef.current) {
                accumulatedTimeRef.current += (Date.now() - playStartTimestampRef.current) / 1000;
                playStartTimestampRef.current = null;
              }
              if (!isTrayModeRef.current) setIsPlaying(false);
            }
          }
        }

        // SoundCloud Widget events
        const scEvent = data.soundcloudEvent || (typeof data.method === 'string' && ['ready', 'play', 'pause', 'finish', 'playProgress', 'seek'].includes(data.method) ? data.method : null);
        if (scEvent) {
          if (currentTrackRef.current?.source !== 'soundcloud') return;

          if (scEvent === 'ready') {
            if (scChannel === activeScChannelRef.current) {
              sendScCmd('addEventListener', 'play', scChannel);
              sendScCmd('addEventListener', 'pause', scChannel);
              sendScCmd('addEventListener', 'finish', scChannel);
              sendScCmd('addEventListener', 'playProgress', scChannel);
              sendScCmd('addEventListener', 'seek', scChannel);
              if (!crossfadeActiveRef.current) {
                sendScCmd('setVolume', toPerceptualPlayerPercent(volumeRef.current), scChannel);
              }
              if (isPlayingRef.current) {
                sendScCmd('play', undefined, scChannel);
              }
            }
          }

          // Extract duration from SoundCloud widget events if provided
          const rawDur = data.data?.duration ?? data.value?.duration ?? data.duration;
          if (typeof rawDur === 'number' && rawDur > 0) {
            const durSecs = Math.round(rawDur / 1000);
            if (durSecs > 0 && durSecs < 86400) {
              durationRef.current = durSecs;
              if (!isTrayModeRef.current) setDuration(durSecs);
            }
          }
          if (scEvent === 'play') {
            if (scChannel === activeScChannelRef.current) {
              scHasStartedPlayingRef.current = true;
              isPlayingRef.current = true;
              setIsPlaying(true);
              playStartTimestampRef.current = Date.now();
              if (!crossfadeActiveRef.current) {
                sendScCmd('setVolume', toPerceptualPlayerPercent(volumeRef.current), scChannel);
              }
            }
          }
          if (scEvent === 'pause') {
            if (scChannel === activeScChannelRef.current) {
              isPlayingRef.current = false;
              setIsPlaying(false);
              if (playStartTimestampRef.current) {
                accumulatedTimeRef.current += (Date.now() - playStartTimestampRef.current) / 1000;
                playStartTimestampRef.current = null;
              }
            }
          }
          if (scEvent === 'finish') {
            if (scChannel === activeScChannelRef.current && !crossfadeActiveRef.current) {
              isPlayingRef.current = false;
              setIsPlaying(false);
              playStartTimestampRef.current = null;
              accumulatedTimeRef.current = 0;
              handleNext();
            }
          }
          if (scEvent === 'playProgress') {
            if (scChannel === activeScChannelRef.current) {
              const rawPos = data.data?.currentPosition ?? data.value?.currentPosition ?? 0;
              const posSecs = rawPos / 1000;
              if (!scHasStartedPlayingRef.current && (Date.now() - scLastSwitchAtRef.current) < 3500 && posSecs > 2.0) {
                return;
              }
              if (posSecs > 0) {
                if (desktopSeekCooldownRef.current && Date.now() < desktopSeekCooldownRef.current.expiresAt) {
                  if (Math.abs(posSecs - desktopSeekCooldownRef.current.targetTime) > 3.0) {
                    return;
                  } else {
                    desktopSeekCooldownRef.current = null;
                  }
                }
                scHasStartedPlayingRef.current = true;
                currentTimeRef.current = posSecs;
                accumulatedTimeRef.current = posSecs;
                if (isPlayingRef.current) playStartTimestampRef.current = Date.now();
                if (!isTrayModeRef.current) commitDisplayTime(posSecs);
              }
            }
          }
        }
      } catch { /* ignore non-JSON messages */ }
    };
    window.addEventListener('message', onMsg);
    return () => window.removeEventListener('message', onMsg);
  }, [handleNext]);

  // Subscribe to YouTube iframe events and proactively sync volume & playback after video loads
  useEffect(() => {
    const ch = activeYtChannelRef.current;
    const vid = ch === 1 ? ytVideoId1 : ytVideoId2;
    if (!vid) return;
    const syncYt = () => {
      try {
        const targetIframe = ch === 1 ? ytIframe1Ref.current : ytIframe2Ref.current;
        targetIframe?.contentWindow?.postMessage(
          JSON.stringify({ event: 'listening', id: ch, channel: 'widget' }), '*'
        );
        if (!crossfadeActiveRef.current) {
          const curVol = volumeRef.current;
          if (curVol === 0) {
            sendYtCmd('mute', [], ch);
          } else {
            sendYtCmd('unMute', [], ch);
          }
          sendYtCmd('setVolume', [toPerceptualPlayerPercent(curVol)], ch);
        }
        if (
          isPlayingRef.current &&
          currentTrackRef.current?.source === 'youtube' &&
          !ytMusicFallbackActiveRef.current &&
          !ytHasStartedPlayingRef.current
        ) {
          sendYtCmd('playVideo', [], ch);
        }
      } catch {}
    };
    syncYt();
    const timer1 = setTimeout(syncYt, 250);
    const timer2 = setTimeout(syncYt, 600);
    const timer3 = setTimeout(syncYt, 1200);
    const timer4 = setTimeout(syncYt, 2200);
    return () => {
      clearTimeout(timer1);
      clearTimeout(timer2);
      clearTimeout(timer3);
      clearTimeout(timer4);
    };
  }, [ytVideoId1, ytVideoId2]);

  // Helpers for safely resetting & playing HTML5 <audio> without spurious src='' error races or Audius CORS blocks
  const clearAudioElement = (el: HTMLAudioElement | null) => {
    if (!el) return;
    try {
      el.pause();
      el.removeAttribute('src');
      el.load();
    } catch {}
  };

  const audiusToYoutubeCacheRef = useRef<Map<string, SearchResult>>(new Map());
  const audiusYtFallbackInFlightRef = useRef<string | null>(null);
  const audiusResolvingSessionRef = useRef<number | null>(null);
  const fallbackAudiusToYoutubeRef = useRef<(failedTrack: Track, expectedSession?: number) => Promise<boolean>>(
    async () => false
  );

  const playAudiusInAudioElement = async (
    audio: HTMLAudioElement,
    url: string,
    initialVolume: number
  ): Promise<boolean> => {
    const isWebAudioShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    const attemptPlay = async (useCrossOrigin: boolean): Promise<boolean> => {
      try {
        audio.pause();
        ensureAudioContextRunning();
        if (useCrossOrigin && !isWebAudioShim) {
          audio.crossOrigin = 'anonymous';
        } else {
          audio.removeAttribute('crossorigin');
        }
        audio.src = url;
        audio.volume = initialVolume;
        audio.load();
        applyPlaybackRateToAudio(audio);
        await audio.play();
        return true;
      } catch (err) {
        console.warn(`Audius <audio> play failed (crossOrigin=${useCrossOrigin}):`, err);
        return false;
      }
    };

    if (!isWebAudioShim) {
      if (await attemptPlay(true)) return true;
    }
    return attemptPlay(false);
  };

  // ─── DUAL HTML5 AUDIO ELEMENTS (CHANNEL 1 & 2 FOR SEAMLESS EQUAL-POWER CROSSFADE) ───
  useEffect(() => {
    const audio1 = new Audio();
    const audio2 = new Audio();
    (audio1 as any).playsInline = true;
    (audio2 as any).playsInline = true;
    audio1.setAttribute('playsinline', 'true');
    audio2.setAttribute('playsinline', 'true');
    audio1.setAttribute('webkit-playsinline', 'true');
    audio2.setAttribute('webkit-playsinline', 'true');
    audio1.preload = 'auto';
    audio2.preload = 'auto';

    if (!(window as any).__TAURI_WEB_SHIM__) {
      audio1.crossOrigin = 'anonymous';
      audio2.crossOrigin = 'anonymous';
    }
    onlineAudio1Ref.current = audio1;
    onlineAudio2Ref.current = audio2;
    onlineAudioRef.current = audio1;
    applyPlaybackRateToAudio(audio1);
    applyPlaybackRateToAudio(audio2);

    // Mobile / Web WebKit Audio Session unlocker on first gesture
    const unlockAudioOnTouch = () => {
      resumeAudioContextIfCreated();
      if (bgKeepAliveAudioRef.current && isBackgroundPlayEnabledRef.current) {
        bgKeepAliveAudioRef.current.play().catch(() => {});
      }
      if (audio1 && audio1.paused && !audio1.src) {
        audio1.src = createSilentKeepAliveWavUri();
        audio1.play().catch(() => {});
      }
      window.removeEventListener('touchstart', unlockAudioOnTouch);
      window.removeEventListener('touchend', unlockAudioOnTouch);
      window.removeEventListener('click', unlockAudioOnTouch);
    };
    window.addEventListener('touchstart', unlockAudioOnTouch, { passive: true });
    window.addEventListener('touchend', unlockAudioOnTouch, { passive: true });
    window.addEventListener('click', unlockAudioOnTouch, { passive: true });

    const setupAudioListeners = (audio: HTMLAudioElement, channel: 1 | 2) => {
      const onTimeUpdate = () => {
        if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') return;
        if (activeAudioChannelRef.current !== channel) return;
        if (audio.paused || !isPlayingRef.current) return;
        if (
          currentTrackRef.current?.source === 'audius' ||
          currentTrackRef.current?.source === 'catalog' ||
          currentTrackRef.current?.source === 'local' ||
          (currentTrackRef.current?.source === 'youtube' && ytMusicFallbackActiveRef.current)
        ) {
          if (desktopSeekCooldownRef.current && Date.now() < desktopSeekCooldownRef.current.expiresAt) {
            if (Math.abs(audio.currentTime - desktopSeekCooldownRef.current.targetTime) > 2.0) {
              return;
            }
            desktopSeekCooldownRef.current = null;
          }
          currentTimeRef.current = audio.currentTime;
          if (!isTrayModeRef.current) {
            commitDisplayTime(audio.currentTime);
          }
          const validDur = (audio.duration > 0 && isFinite(audio.duration)) 
            ? audio.duration 
            : (currentTrackRef.current?.duration_secs || 0);
          if (validDur > 0) {
            const durChanged = Math.abs(validDur - durationRef.current) > 0.5;
            durationRef.current = validDur;
            if (!isTrayModeRef.current && durChanged) {
              setDuration(validDur);
            }
          }
        }
      };

      const onEnded = () => {
        if (activeAudioChannelRef.current !== channel) return;
        const cur = audio.currentTime;
        const dur = audio.duration;
        // Consider naturally ended when browser reports audio.ended past intro or within 5s of metadata duration
        const isActuallyFinished =
          (audio.ended && cur > 3) ||
          (cur > 3 && dur > 5 && (Math.abs(cur - dur) < 6 || cur >= dur - 5));
        if (!isActuallyFinished) {
          console.warn(`[Audio Ch${channel}] premature onEnded ignored: currentTime=${cur}, duration=${dur}`);
          return;
        }
        if (!crossfadeActiveRef.current) {
          triggerTrackEndedOnceRef.current();
        }
      };

      const onError = () => {
        if (activeAudioChannelRef.current !== channel) return;
        // Ignore intentional clears (removeAttribute('src') / empty src)
        if (!audio.getAttribute('src')) return;
        // Ignore late errors if the active track has already switched away from HTML5 <audio> (e.g. SoundCloud)
        const cur = currentTrackRef.current;
        const usesHtmlAudio =
          cur?.source === 'local' ||
          cur?.source === 'audius' ||
          cur?.source === 'catalog' ||
          (cur?.source === 'youtube' && ytMusicFallbackActiveRef.current);
        if (!usesHtmlAudio) return;

        console.warn(`[Audio Ch${channel}] HTML5 Audio playback error:`, audio.error);
        const erroredTrack = currentTrackRef.current;
        if (erroredTrack && erroredTrack.source === 'youtube' && ytMusicFallbackActiveRef.current) {
          // If direct audio stream errored, evict cached stream and switch back to YouTube iframe embed
          const vid = extractCleanYtId(erroredTrack.path_or_url || erroredTrack.id);
          if (vid) preloadedYtStreamsRef.current.delete(vid);
          ytMusicFallbackActiveRef.current = false;
          ytMusicFallbackTriedRef.current = true;
          if (vid) {
            loadOrMountYtChannel(vid, activeYtChannelRef.current, toPerceptualPlayerPercent(volumeRef.current));
            return;
          }
        }
        if (erroredTrack && erroredTrack.source === 'audius') {
          if (audiusResolvingSessionRef.current === playSessionIdRef.current) {
            return;
          }
          clearAudioElement(audio);
          const activeSession = playSessionIdRef.current;
          fallbackAudiusToYoutubeRef.current(erroredTrack, activeSession).then(switched => {
            if (!switched && playSessionIdRef.current === activeSession && currentTrackRef.current?.id === erroredTrack.id) {
              isPlayingRef.current = false;
              setIsPlaying(false);
              showNotification(getTranslation(language, 'toast.audiusError'));
            }
          }).catch(() => {
            if (playSessionIdRef.current === activeSession) {
              isPlayingRef.current = false;
              setIsPlaying(false);
            }
          });
          return;
        }
        isPlayingRef.current = false;
        setIsPlaying(false);
      };

      const onDuration = () => {
        if (activeAudioChannelRef.current !== channel) return;
        const validDur = (audio.duration > 0 && isFinite(audio.duration)) 
          ? audio.duration 
          : (currentTrackRef.current?.duration_secs || 0);
        if (validDur > 0) {
          durationRef.current = validDur;
          if (!isTrayModeRef.current) setDuration(validDur);
        }
      };

      audio.addEventListener('timeupdate', onTimeUpdate);
      audio.addEventListener('loadedmetadata', onDuration);
      audio.addEventListener('durationchange', onDuration);
      audio.addEventListener('ended', onEnded);
      audio.addEventListener('error', onError);
      return () => {
        audio.pause();
        audio.removeEventListener('timeupdate', onTimeUpdate);
        audio.removeEventListener('loadedmetadata', onDuration);
        audio.removeEventListener('durationchange', onDuration);
        audio.removeEventListener('ended', onEnded);
        audio.removeEventListener('error', onError);
      };
    };

    const cleanup1 = setupAudioListeners(audio1, 1);
    const cleanup2 = setupAudioListeners(audio2, 2);

    return () => {
      cleanup1();
      cleanup2();
    };
  }, []);

  // ─── LOCAL playback polling ───────────────────────────────────────────────
  useEffect(() => {
    if (!isPlaying || (currentTrack?.source !== 'local' && currentTrack?.source !== 'audius')) return;
    const interval = setInterval(async () => {
      if (currentTrackRef.current?.source !== 'local' && currentTrackRef.current?.source !== 'audius') return;
      // If native browser HTML5 audio is currently playing, it manages its own timeupdate & isPlaying
      if (onlineAudioRef.current && onlineAudioRef.current.src) {
        return;
      }
      try {
        const status = await invoke<PlaybackStatus>('get_playback_status');
        if (desktopSeekCooldownRef.current && Date.now() < desktopSeekCooldownRef.current.expiresAt) {
          if (Math.abs(status.current_time_secs - desktopSeekCooldownRef.current.targetTime) > 2.0) {
            return;
          }
          desktopSeekCooldownRef.current = null;
        }
        const prevPlaying = isPlayingRef.current;
        const prevDur = durationRef.current;
        isPlayingRef.current = status.is_playing;
        currentTimeRef.current = status.current_time_secs;
        if (status.duration_secs > 0) durationRef.current = status.duration_secs;
        if (!isTrayModeRef.current) {
          if (prevPlaying !== status.is_playing) setIsPlaying(status.is_playing);
          commitDisplayTime(status.current_time_secs);
          if (status.duration_secs > 0 && Math.abs(status.duration_secs - prevDur) > 0.5) {
            setDuration(status.duration_secs);
          }
        }

        // Auto-play next track when local audio finishes
        if (
          status.duration_secs > 0 &&
          status.current_time_secs >= (status.duration_secs - 2.0) &&
          !status.is_playing
        ) {
          triggerTrackEndedOnceRef.current();
        }
      } catch (e) { console.error(e); }
    }, 500);
    return () => clearInterval(interval);
  }, [isPlaying, currentTrack?.source, handleNext, commitDisplayTime]);

  const showNotification = useCallback((msg: string) => {
    const cleanMsg = formatCleanNotificationText(msg);
    if (!cleanMsg) return;
    setStatusMessage(cleanMsg);
    setTimeout(() => setStatusMessage(prev => (prev === cleanMsg ? null : prev)), 3500);
  }, []);

  const clearYtLoadTimers = () => {
    if (ytLoadTimersRef.current.length > 0) {
      ytLoadTimersRef.current.forEach(t => clearTimeout(t));
      ytLoadTimersRef.current = [];
    }
    if (ytUnavailableRetryTimerRef.current) {
      clearTimeout(ytUnavailableRetryTimerRef.current);
      ytUnavailableRetryTimerRef.current = null;
    }
    if (ytUnavailableTimerRef.current) {
      clearTimeout(ytUnavailableTimerRef.current);
      ytUnavailableTimerRef.current = null;
    }
  };

  const extractCleanYtId = (raw: string): string => {
    let vid = (raw || '').trim();
    if (vid.startsWith('youtube_')) vid = vid.slice('youtube_'.length);
    if (vid.startsWith('yt_')) vid = vid.slice('yt_'.length);
    if (vid.includes('v=')) vid = vid.split('v=')[1].split('&')[0];
    if (vid.includes('youtu.be/')) vid = vid.split('youtu.be/')[1].split('?')[0];
    if (vid.includes('/embed/')) vid = vid.split('/embed/')[1].split('?')[0];
    if (vid.includes('/shorts/')) vid = vid.split('/shorts/')[1].split('?')[0];
    return vid.trim();
  };

  const pickBestYoutubeReplacementForAudius = (
    failedTrack: Track,
    results: SearchResult[],
    blockedIds: Set<string>
  ): SearchResult | null => {
    const normalizeTokens = (text?: string): string[] =>
      (text || '')
        .toLowerCase()
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .replace(/[^a-z0-9\s]/g, ' ')
        .split(/\s+/)
        .filter(t => t.length >= 2);

    const artistLower = (failedTrack.artist || '').trim().toLowerCase();
    const isGenericArtist = !artistLower || artistLower === 'audius' || artistLower === 'unknown' || artistLower === 'unknown artist';
    const titleTokens = normalizeTokens(failedTrack.title);
    const artistTokens = isGenericArtist ? [] : normalizeTokens(failedTrack.artist);

    let bestHit: SearchResult | null = null;
    let bestScore = -Infinity;

    for (const r of results) {
      if (r.source !== 'youtube' || !r.url_or_id) continue;
      const vid = extractCleanYtId(r.url_or_id);
      if (vid && blockedIds.has(vid)) continue;

      const candText = `${r.title || ''} ${r.artist || ''}`.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
      let score = 0;
      for (const tok of titleTokens) {
        if (candText.includes(tok)) score += 2;
      }
      for (const tok of artistTokens) {
        if (candText.includes(tok)) score += 1;
      }
      if ((failedTrack.duration_secs || 0) > 30 && (r.duration_secs || 0) > 0 && Math.abs(r.duration_secs - failedTrack.duration_secs) <= 60) {
        score += 3;
      }
      if ((r.duration_secs || 0) > 1200 && (failedTrack.duration_secs || 0) < 900) {
        score -= 4;
      }

      if (score > bestScore) {
        bestScore = score;
        bestHit = r;
      }
    }

    return bestHit;
  };

  const fallbackAudiusToYoutube = async (failedTrack: Track, expectedSession?: number): Promise<boolean> => {
    const cacheKey = `${failedTrack.id}|${failedTrack.path_or_url || ''}`;
    const sessionAtStart = expectedSession ?? playSessionIdRef.current;

    if (audiusYtFallbackInFlightRef.current === cacheKey) {
      return true;
    }
    audiusYtFallbackInFlightRef.current = cacheKey;

    try {
      let hit = audiusToYoutubeCacheRef.current.get(cacheKey) || null;
      if (!hit) {
        const cleanTitle = (failedTrack.title || '').trim();
        const rawArtist = (failedTrack.artist || '').trim();
        const artistLower = rawArtist.toLowerCase();
        const cleanArtist =
          !rawArtist || artistLower === 'audius' || artistLower === 'unknown' || artistLower === 'unknown artist'
            ? ''
            : rawArtist;
        const hasCompositeTitle = cleanTitle.includes(' - ');
        const primaryQuery = hasCompositeTitle
          ? `${cleanTitle} audio`.trim()
          : `${cleanTitle} ${cleanArtist}`.trim();
        if (!primaryQuery) return false;

        showNotification(
          language === 'vi'
            ? `🔄 Audius bị lỗi, đang tìm bản thay thế trên YouTube: ${failedTrack.title}...`
            : `🔄 Audius failed, finding YouTube replacement: ${failedTrack.title}...`
        );

        let results = await invoke<SearchResult[]>('search_online', {
          query: hasCompositeTitle ? primaryQuery : `${primaryQuery} audio`.trim(),
          source: 'youtube',
        }).catch(() => [] as SearchResult[]);

        hit = pickBestYoutubeReplacementForAudius(failedTrack, results || [], blockedYtVideoIdsRef.current);

        if (!hit && cleanTitle) {
          results = await invoke<SearchResult[]>('search_online', {
            query: cleanTitle,
            source: 'youtube',
          }).catch(() => [] as SearchResult[]);
          hit = pickBestYoutubeReplacementForAudius(failedTrack, results || [], blockedYtVideoIdsRef.current);
        }
        if (hit) {
          audiusToYoutubeCacheRef.current.set(cacheKey, hit);
        }
      }

      if (playSessionIdRef.current !== sessionAtStart || currentTrackRef.current?.id !== failedTrack.id) {
        return false;
      }
      if (!hit) return false;

      const cleanVid = extractCleanYtId(hit.url_or_id) || hit.url_or_id;
      const ytReplacement: Track = {
        ...failedTrack,
        id: `yt_${cleanVid}`,
        source: 'youtube',
        path_or_url: hit.url_or_id,
        cover_art: failedTrack.cover_art || hit.thumbnail,
        duration_secs: hit.duration_secs || failedTrack.duration_secs || 200,
        is_downloaded: false,
      };

      clearAudioElement(onlineAudio1Ref.current);
      clearAudioElement(onlineAudio2Ref.current);
      try { invoke('stop_track').catch(() => {}); } catch {}

      showNotification(
        language === 'vi'
          ? `▶ Đã chuyển sang bản YouTube thay thế: ${failedTrack.title}`
          : `▶ Switched to YouTube replacement: ${failedTrack.title}`
      );
      playTrackInternalRef.current(ytReplacement, true, false);
      return true;
    } catch (err) {
      console.warn('Audius -> YouTube fallback failed:', err);
      return false;
    } finally {
      if (audiusYtFallbackInFlightRef.current === cacheKey) {
        audiusYtFallbackInFlightRef.current = null;
      }
    }
  };
  fallbackAudiusToYoutubeRef.current = fallbackAudiusToYoutube;

  const fallbackMissingLocalTrackToOnline = async (failedTrack: Track, expectedSession: number): Promise<boolean> => {
    try {
      const combined = `${failedTrack.id || ''} ${failedTrack.path_or_url || ''}`;
      const idMatch = combined.match(/(?:youtube_|yt_)([A-Za-z0-9_-]{11})(?:$|[^A-Za-z0-9_-])/);
      let onlineTrack: Track | null = null;

      if (idMatch?.[1]) {
        onlineTrack = {
          ...failedTrack,
          id: `yt_${idMatch[1]}`,
          source: 'youtube',
          path_or_url: idMatch[1],
          is_downloaded: false,
        };
      } else {
        const cleanTitle = (failedTrack.title || '').trim();
        const rawArtist = (failedTrack.artist || '').trim();
        const artistLower = rawArtist.toLowerCase();
        const cleanArtist =
          !rawArtist || artistLower === 'unknown' || artistLower === 'unknown artist' || artistLower === 'local'
            ? ''
            : rawArtist;
        const baseQuery = `${cleanTitle} ${cleanArtist}`.trim();
        if (!baseQuery) return false;

        showNotification(
          language === 'vi'
            ? `☁️ Không có file trên máy — đang tìm bản trực tuyến: ${failedTrack.title}...`
            : `☁️ Local file unavailable — finding online stream: ${failedTrack.title}...`
        );

        let results = await invoke<SearchResult[]>('search_online', {
          query: baseQuery,
          source: 'youtube',
        }).catch(() => [] as SearchResult[]);
        if (!results || results.length === 0) {
          results = await invoke<SearchResult[]>('search_online', {
            query: baseQuery,
            source: 'all',
          }).catch(() => [] as SearchResult[]);
        }
        if ((!results || results.length === 0) && cleanTitle) {
          results = await invoke<SearchResult[]>('search_online', {
            query: cleanTitle,
            source: 'youtube',
          }).catch(() => [] as SearchResult[]);
        }

        const hit =
          pickBestYoutubeReplacementForAudius(failedTrack, results || [], blockedYtVideoIdsRef.current) ||
          (results || []).find(r => r?.url_or_id && (r.source === 'youtube' || r.source === 'soundcloud' || r.source === 'audius')) ||
          null;

        if (hit) {
          const cleanVid = hit.source === 'youtube' ? (extractCleanYtId(hit.url_or_id) || hit.url_or_id) : hit.url_or_id;
          onlineTrack = {
            ...failedTrack,
            id: `${hit.source === 'youtube' ? 'yt' : hit.source}_${cleanVid}`,
            source: hit.source,
            path_or_url: cleanVid,
            cover_art: failedTrack.cover_art || hit.thumbnail || null,
            duration_secs: hit.duration_secs || failedTrack.duration_secs || 180,
            is_downloaded: false,
          };
        }
      }

      if (playSessionIdRef.current !== expectedSession || currentTrackRef.current?.id !== failedTrack.id) {
        return false;
      }
      if (!onlineTrack) return false;

      clearAudioElement(onlineAudio1Ref.current);
      clearAudioElement(onlineAudio2Ref.current);
      try { invoke('stop_track').catch(() => {}); } catch {}

      showNotification(
        language === 'vi'
          ? `▶ Đã chuyển sang phát trực tuyến: ${failedTrack.title}`
          : `▶ Switched to online stream: ${failedTrack.title}`
      );
      playTrackInternalRef.current(onlineTrack, true, false);
      return true;
    } catch (err) {
      console.warn('Missing local file -> online fallback failed:', err);
      return false;
    }
  };

  const sendYtCmd = (func: string, args: unknown[] = [], channel?: 1 | 2) => {
    const ch = channel ?? activeYtChannelRef.current;
    const target = ch === 1 ? ytIframe1Ref.current : ytIframe2Ref.current;
    if (target?.contentWindow) {
      target.contentWindow.postMessage(
        JSON.stringify({ event: 'command', func, args }), '*'
      );
    }
  };

  const applyYtCaptions = (enabled: boolean, channel?: 1 | 2) => {
    const ccLang =
      language === 'vi'
        ? 'vi'
        : language === 'ja'
        ? 'ja'
        : language === 'zh-CN'
        ? 'zh-Hans'
        : language === 'ko'
        ? 'ko'
        : 'en';
    const channels: Array<1 | 2> = channel ? [channel] : [1, 2];
    for (const ch of channels) {
      if (enabled) {
        sendYtCmd('loadModule', ['captions'], ch);
        sendYtCmd('setOption', ['captions', 'track', { languageCode: ccLang }], ch);
        sendYtCmd('setOption', ['captions', 'reload', true], ch);
      } else {
        sendYtCmd('setOption', ['captions', 'track', {}], ch);
        sendYtCmd('unloadModule', ['captions'], ch);
      }
    }
  };

  const handleToggleYtCaptions = () => {
    const next = !ytCaptionsEnabledRef.current;
    ytCaptionsEnabledRef.current = next;
    setYtCaptionsEnabled(next);
    try {
      localStorage.setItem('spytify_yt_captions', next ? '1' : '0');
    } catch {}
    applyYtCaptions(next);
  };

  const handleYtQualityChange = (quality: string) => {
    setYtQuality(quality);
    ytQualityRef.current = quality;
    try {
      localStorage.setItem('spytify_yt_quality', quality);
    } catch {}
    sendYtCmd('setPlaybackQuality', [quality], 1);
    sendYtCmd('setPlaybackQuality', [quality], 2);
  };

  const handleUpdatePlaybackRate = useCallback((rate: number) => {
    setPlaybackRate(rate);
    playbackRateRef.current = rate;
    localStorage.setItem('spytify_playback_rate', String(rate));

    const audios = [onlineAudio1Ref.current, onlineAudio2Ref.current, onlineAudioRef.current];
    audios.forEach((audio) => {
      applyPlaybackRateToAudio(audio);
    });

    sendYtCmd('setPlaybackRate', [rate], 1);
    sendYtCmd('setPlaybackRate', [rate], 2);
  }, [applyPlaybackRateToAudio]);

  const handleUpdateAudioFxPreset = useCallback((preset: 'normal' | 'nightcore' | 'slowed') => {
    setAudioFxPreset(preset);
    audioFxPresetRef.current = preset;
    localStorage.setItem('spytify_audio_fx_preset', preset);
    setAudioReverbMix(preset === 'slowed' ? 0.42 : 0);

    const rate = playbackRateRef.current;
    const audios = [onlineAudio1Ref.current, onlineAudio2Ref.current, onlineAudioRef.current];
    audios.forEach((audio) => {
      applyPlaybackRateToAudio(audio);
    });

    sendYtCmd('setPlaybackRate', [rate], 1);
    sendYtCmd('setPlaybackRate', [rate], 2);
  }, [applyPlaybackRateToAudio]);

  useEffect(() => {
    setAudioReverbMix(audioFxPreset === 'slowed' ? 0.42 : 0);
  }, [audioFxPreset]);

  // Real-time synchronization with Standalone Mini Player window
  const miniSyncChannelRef = useRef<BroadcastChannel | null>(null);

  useEffect(() => {
    let bc: BroadcastChannel | null = null;
    try {
      bc = new BroadcastChannel('spytify_mini_sync');
      miniSyncChannelRef.current = bc;

      bc.onmessage = (e) => {
        const data = e.data;
        if (!data) return;
        if (data.type === 'REQUEST_SYNC') {
          bc?.postMessage({
            type: 'SYNC',
            track: currentTrackRef.current,
            isPlaying: isPlayingRef.current,
            currentTime: currentTimeRef.current,
            duration: durationRef.current,
            accentColor: activeAccentColor,
          });
        } else if (data.type === 'TOGGLE_PLAY') {
          miniActionHandlersRef.current.togglePlay();
        } else if (data.type === 'NEXT') {
          miniActionHandlersRef.current.next();
        } else if (data.type === 'PREV') {
          miniActionHandlersRef.current.prev();
        } else if (data.type === 'SEEK') {
          miniActionHandlersRef.current.seek(data.time);
        } else if (data.type === 'MINI_CLOSED') {
          setIsMiniWidget(false);
        }
      };
    } catch {}

    return () => {
      bc?.close();
    };
  }, [activeAccentColor]);

  // Broadcast state updates to mini window only when active
  useEffect(() => {
    if (!isMiniWidget) return;
    const postSync = () => {
      try {
        miniSyncChannelRef.current?.postMessage({
          type: 'SYNC',
          track: currentTrack,
          isPlaying,
          currentTime: getPlaybackClock(),
          duration,
          accentColor: activeAccentColor,
        });
      } catch {}
    };
    postSync();
    return subscribePlaybackClock(postSync);
  }, [isMiniWidget, currentTrack, isPlaying, duration, activeAccentColor]);

  // Persist last playback snapshot on discrete metadata/state changes (not every time tick)
  useEffect(() => {
    try {
      localStorage.setItem('spytify_last_playback_sync', JSON.stringify({
        track: currentTrack,
        isPlaying,
        currentTime: currentTimeRef.current,
        duration,
        accentColor: activeAccentColor,
      }));
    } catch {}
  }, [currentTrack, isPlaying, duration, activeAccentColor]);

  const handleEnterDesktopMiniBar = useCallback(async () => {
    setIsKaraokeModalOpen(false);
    setIsQueueModalOpen(false);
    setIsDesktopMiniBar(true);
    if (isTauriApp) {
      try {
        const { getCurrentWindow } = await import('@tauri-apps/api/window');
        const { LogicalSize } = await import('@tauri-apps/api/dpi');
        const win = getCurrentWindow();

        // 1. Remember if window was maximized before entering pin mode
        const isMax = await win.isMaximized();
        preMiniBarWasMaximizedRef.current = isMax;

        // 2. Remember current window scale / dimensions
        try {
          const factor = await win.scaleFactor();
          const outerSize = await win.outerSize();
          const logical = outerSize.toLogical(factor);
          if (logical.width >= 1000 && logical.height >= 600) {
            preMiniBarSizeRef.current = { width: Math.round(logical.width), height: Math.round(logical.height) };
            try {
              localStorage.setItem('spytify_pre_minibar_size', JSON.stringify(preMiniBarSizeRef.current));
            } catch {}
          }
        } catch {
          if (typeof window !== 'undefined' && window.innerWidth >= 1000 && window.innerHeight >= 600) {
            preMiniBarSizeRef.current = { width: window.innerWidth, height: window.innerHeight };
          }
        }

        if (isMax) {
          await win.unmaximize();
        }
        await win.setMinSize(new LogicalSize(480, 78));
        await win.setSize(new LogicalSize(500, 80));
        await win.setAlwaysOnTop(true);
        await win.setResizable(false);
      } catch (err) {
        console.warn('Error entering mini bar:', err);
      }
    }
  }, [isTauriApp]);

  const handleRestoreFromDesktopMiniBar = useCallback(async () => {
    setIsDesktopMiniBar(false);
    if (isTauriApp) {
      try {
        const { getCurrentWindow } = await import('@tauri-apps/api/window');
        const { LogicalSize } = await import('@tauri-apps/api/dpi');
        const win = getCurrentWindow();
        await win.setMinSize(new LogicalSize(1040, 640));
        await win.setAlwaysOnTop(false);
        await win.setResizable(true);

        if (preMiniBarWasMaximizedRef.current) {
          // If window was maximized before entering pin mode, re-maximize
          await win.maximize();
        } else {
          // Restore exact window scale and dimensions saved before pin mode
          const targetW = Math.max(1040, preMiniBarSizeRef.current?.width || 1280);
          const targetH = Math.max(640, preMiniBarSizeRef.current?.height || 820);
          await win.setSize(new LogicalSize(targetW, targetH));
          // Center restored window on screen as requested
          await win.center();
        }
      } catch (err) {
        console.warn('Error restoring from mini bar:', err);
      }
    }
  }, [isTauriApp]);

  const handleCloseMiniBar = useCallback(async () => {
    if (isTauriApp) {
      try {
        const { getCurrentWindow } = await import('@tauri-apps/api/window');
        await getCurrentWindow().close();
        return;
      } catch {}
    }
    handleRestoreFromDesktopMiniBar();
  }, [isTauriApp, handleRestoreFromDesktopMiniBar]);

  const playSoftNotifyChime = useCallback((kind: 'invite' | 'message') => {
    try {
      const AudioCtx = window.AudioContext || (window as any).webkitAudioContext;
      if (!AudioCtx) return;
      const ctx = new AudioCtx();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(kind === 'invite' ? 784 : 587.33, ctx.currentTime);
      osc.frequency.exponentialRampToValueAtTime(kind === 'invite' ? 1046.5 : 880, ctx.currentTime + 0.14);
      gain.gain.setValueAtTime(0.06, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.32);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      osc.stop(ctx.currentTime + 0.34);
      setTimeout(() => {
        ctx.close().catch(() => {});
      }, 450);
    } catch {}
  }, []);

  const triggerBgSocialToast = useCallback((toast: { title: string; body: string; avatar?: string | null }) => {
    if (bgSocialToastTimerRef.current) {
      clearTimeout(bgSocialToastTimerRef.current);
      bgSocialToastTimerRef.current = null;
    }
    setBgSocialToast(toast);
    bgSocialToastTimerRef.current = setTimeout(() => {
      setBgSocialToast(null);
      bgSocialToastTimerRef.current = null;
    }, 5500);
  }, []);

  // Tự động ẩn từng thẻ lời mời cuộc gọi nền nếu quá 30 giây chưa phản hồi & phát nhạc chuông lặp
  useEffect(() => {
    if (bgVoiceInvites.length === 0) {
      stopIncomingRingtone('app');
      return;
    }
    const variant = bgVoiceInvites.some(isDmVoiceInvite) ? 'dm' : 'voice';
    startIncomingRingtone(variant, 'app');
    const t = setInterval(() => {
      setBgVoiceInvites(prev => {
        const next = pruneExpiredVoiceInvites(prev);
        return next.length === prev.length ? prev : next;
      });
    }, 1000);
    return () => {
      clearInterval(t);
      if (bgVoiceInvites.length === 0) {
        stopIncomingRingtone('app');
      }
    };
  }, [bgVoiceInvites]);

  useEffect(() => {
    return () => {
      stopIncomingRingtone('app');
    };
  }, []);

  // Seed unread badge từ localStorage + đối chiếu Read-State từ Cloud khi đăng nhập / khởi động
  useEffect(() => {
    if (!currentUser?.id) {
      setCommunityUnreadCount(0);
      setBgVoiceInvites([]);
      setBgSocialToast(null);
      return;
    }
    const uid = currentUser.id;
    let cancelled = false;

    const recomputeUnreadFromStorage = () => {
      try {
        const rawDm = localStorage.getItem(`spytify_unread_dm_${uid}`);
        const rawCh = localStorage.getItem(`spytify_unread_ch_${uid}`);
        const rawSrvs = localStorage.getItem(`spytify_user_servers_${uid}`);
        const dmMap = rawDm ? JSON.parse(rawDm) : {};
        const chMap = rawCh ? JSON.parse(rawCh) : {};
        const validChIds = new Set<string>();
        if (rawSrvs) {
          const parsedSrvs = JSON.parse(rawSrvs);
          if (Array.isArray(parsedSrvs)) {
            parsedSrvs.forEach((s: any) => {
              if (!s || (s.auto_delete_hours && s.auto_delete_hours > 0)) return;
              (s.channels || []).forEach((c: any) => {
                if (c?.id) validChIds.add(c.id);
              });
            });
          }
        }
        const dmSum = Object.entries(dmMap).reduce((acc: number, [fid, v]: [string, any]) => {
          if (!fid || fid === uid || fid === 'usr_me') return acc;
          return acc + (Number(v) || 0);
        }, 0);
        const chSum = Object.entries(chMap).reduce((acc: number, [chId, v]: [string, any]) => {
          if (validChIds.size > 0 && !validChIds.has(chId)) return acc;
          return acc + (Number(v) || 0);
        }, 0);
        setCommunityUnreadCount(dmSum + chSum);
      } catch {}
    };

    recomputeUnreadFromStorage();

    const prevLocalState = loadLocalReadState(uid);
    cloudFetchReadState(uid)
      .then(({ state: remoteMerged, existsInCloud }) => {
        if (cancelled || !existsInCloud) return;
        const clearedDmIds = findAdvancedReadTargets(prevLocalState.dmReadAt, remoteMerged.dmReadAt);
        const clearedChIds = findAdvancedReadTargets(prevLocalState.channelReadAt, remoteMerged.channelReadAt);
        if (clearedDmIds.length > 0) {
          try {
            const rawDm = localStorage.getItem(`spytify_unread_dm_${uid}`);
            const dmMap = rawDm ? JSON.parse(rawDm) : {};
            let changed = false;
            for (const fid of clearedDmIds) {
              if (fid in dmMap) {
                delete dmMap[fid];
                changed = true;
              }
            }
            if (changed) localStorage.setItem(`spytify_unread_dm_${uid}`, JSON.stringify(dmMap));
          } catch {}
        }
        if (clearedChIds.length > 0) {
          try {
            const rawCh = localStorage.getItem(`spytify_unread_ch_${uid}`);
            const chMap = rawCh ? JSON.parse(rawCh) : {};
            let changed = false;
            for (const chId of clearedChIds) {
              if (chId in chMap) {
                delete chMap[chId];
                changed = true;
              }
            }
            if (changed) localStorage.setItem(`spytify_unread_ch_${uid}`, JSON.stringify(chMap));
          } catch {}
        }
        if (clearedDmIds.length > 0 || clearedChIds.length > 0) {
          recomputeUnreadFromStorage();
        }
      })
      .catch(() => {});

    return () => {
      cancelled = true;
    };
  }, [currentUser?.id]);

  const bgPresenceContextRef = useRef({
    currentUser,
    currentTrack,
    isPlaying,
    albums,
  });
  bgPresenceContextRef.current = {
    currentUser,
    currentTrack,
    isPlaying,
    albums,
  };

  const buildBgUserPresencePayload = useCallback(() => {
    const { currentUser: cu, currentTrack: ct, isPlaying: playing, albums: userAlbums } = bgPresenceContextRef.current;
    if (!cu?.id) return null;
    let savedStatus: 'online' | 'dnd' | 'invisible' = 'online';
    try {
      const raw = localStorage.getItem('spytify_user_status');
      if (raw === 'online' || raw === 'dnd' || raw === 'invisible') savedStatus = raw;
    } catch {}

    const showListening = savedStatus !== 'invisible' && Boolean(ct);
    let listeningAlbumId: string | null = null;
    if (showListening && ct && Array.isArray(userAlbums)) {
      const curTitle = ct.title.trim().toLowerCase();
      const curArtist = ct.artist.trim().toLowerCase();
      const matched = userAlbums.find(a =>
        (a.tracks || []).some(
          t =>
            t.id === ct.id ||
            (Boolean(t.path_or_url) && t.path_or_url === ct.path_or_url) ||
            (t.title.trim().toLowerCase() === curTitle && t.artist.trim().toLowerCase() === curArtist)
        )
      );
      listeningAlbumId = matched?.id || null;
    }

    return {
      id: cu.id,
      username: cu.username || cu.email?.split('@')[0] || 'operative',
      display_name: cu.display_name || cu.username || 'Operative',
      avatar: null,
      status: savedStatus === 'invisible' ? 'offline' : savedStatus,
      bio: cu.bio || '',
      thought: cu.thought || null,
      custom_status: cu.thought || null,
      listening: showListening && ct ? `${ct.title} - ${ct.artist}` : null,
      listeningTrack: showListening ? ct : null,
      listeningAlbumId: showListening ? listeningAlbumId : null,
    };
  }, []);

  // Listener nền siêu nhẹ trên spytify_global_social khi CommunityView đang lazy / đã unmount
  // Vừa nhận thông báo + lời mời thoại, vừa giữ trạng thái Online & bài hát đang nghe cho bạn bè thấy
  useEffect(() => {
    if (hasMountedCommunity || !currentUser?.id) return;
    const client = getSupabaseClient();
    if (!client) return;

    const myUserId = currentUser.id;
    const myUsernameLower = (currentUser.username || '').toLowerCase();
    let disposed = false;
    let socialCh: any = null;
    let bgHeartbeat: ReturnType<typeof setInterval> | null = null;

    const handleBeforeUnload = () => {
      const payload = buildBgUserPresencePayload();
      if (payload && socialCh) {
        try {
          socialCh.send({
            type: 'broadcast',
            event: 'user_presence',
            payload: { ...payload, status: 'offline', listening: null, listeningTrack: null },
          });
        } catch {}
      }
    };
    window.addEventListener('beforeunload', handleBeforeUnload);

    // Chờ nhẹ 180ms để CommunityView.removeChannel() cũ hoàn tất hẳn trước khi mở listener nền mới
    const attachTimer = setTimeout(() => {
      if (disposed) return;
      socialCh = client.channel('spytify_global_social', {
        config: { broadcast: { ack: false } },
      });
      bgSocialChannelRef.current = socialCh;

      socialCh.on('broadcast', { event: 'user_presence_sync_request' }, () => {
        const payload = buildBgUserPresencePayload();
        if (payload && payload.status !== 'offline') {
          socialCh.send({ type: 'broadcast', event: 'user_presence', payload });
        }
      });

      socialCh.on('broadcast', { event: 'voice_call_invite' }, ({ payload }: { payload: any }) => {
        if (!payload || payload.targetUserId !== myUserId) return;
        setBgVoiceInvites(prev => upsertVoiceInviteQueue(prev, payload));
        setCommunityUnreadCount(prev => prev + 1);
      });

      socialCh.on('broadcast', { event: 'voice_call_cancel' }, ({ payload }: { payload: any }) => {
        if (!payload || payload.targetUserId !== myUserId) return;
        setBgVoiceInvites(prev =>
          removeVoiceInviteFromQueue(prev, {
            callId: payload.callId,
            channelId: payload.channelId,
            fromUserId: payload.fromUserId,
          })
        );
      });

      socialCh.on('broadcast', { event: 'dm_message_notify' }, ({ payload }: { payload: any }) => {
        if (!payload || payload.receiverId !== myUserId || !payload.message) return;
        const senderId = payload.senderId || payload.message.user_id;
        if (senderId === myUserId) return;
        setCommunityUnreadCount(prev => prev + 1);
        playSoftNotifyChime('message');
        triggerBgSocialToast({
          title: payload.message.display_name || payload.message.username || 'Tin nhắn riêng mới',
          body: payload.message.content || 'Đã gửi tệp đính kèm',
          avatar: payload.message.avatar || null,
        });
      });

      socialCh.on('broadcast', { event: 'read_state_sync' }, ({ payload }: { payload: any }) => {
        if (!payload || payload.userId !== myUserId || !payload.targetId || !payload.readAt) return;
        try {
          const prevLocal = loadLocalReadState(myUserId);
          const merged = mergeReadStates(prevLocal, {
            dmReadAt: payload.kind === 'dm' ? { [payload.targetId]: payload.readAt } : {},
            channelReadAt: payload.kind === 'channel' ? { [payload.targetId]: payload.readAt } : {},
            updatedAt: payload.readAt,
          });
          saveLocalReadState(myUserId, merged);

          if (payload.kind === 'dm') {
            const rawDm = localStorage.getItem(`spytify_unread_dm_${myUserId}`);
            const dmMap = rawDm ? JSON.parse(rawDm) : {};
            if (payload.targetId in dmMap) {
              delete dmMap[payload.targetId];
              localStorage.setItem(`spytify_unread_dm_${myUserId}`, JSON.stringify(dmMap));
            }
          } else if (payload.kind === 'channel') {
            const rawCh = localStorage.getItem(`spytify_unread_ch_${myUserId}`);
            const chMap = rawCh ? JSON.parse(rawCh) : {};
            if (payload.targetId in chMap) {
              delete chMap[payload.targetId];
              localStorage.setItem(`spytify_unread_ch_${myUserId}`, JSON.stringify(chMap));
            }
          }

          const rawDm = localStorage.getItem(`spytify_unread_dm_${myUserId}`);
          const rawCh = localStorage.getItem(`spytify_unread_ch_${myUserId}`);
          const dmMap = rawDm ? JSON.parse(rawDm) : {};
          const chMap = rawCh ? JSON.parse(rawCh) : {};
          const dmSum = Object.entries(dmMap).reduce((acc: number, [fid, v]: [string, any]) => {
            if (!fid || fid === myUserId || fid === 'usr_me') return acc;
            return acc + (Number(v) || 0);
          }, 0);
          const chSum = Object.values(chMap).reduce((acc: number, v: any) => acc + (Number(v) || 0), 0);
          setCommunityUnreadCount(dmSum + chSum);
        } catch {}
      });

      socialCh.on('broadcast', { event: 'server_message_notify' }, ({ payload }: { payload: any }) => {
        if (!payload || !payload.message || payload.senderId === myUserId) return;
        const srvId = payload.serverId || payload.message.server_id;
        if (!srvId) return;
        let matchedServer: any = null;
        try {
          const rawSrvs = localStorage.getItem(`spytify_user_servers_${myUserId}`);
          if (rawSrvs) {
            const parsed = JSON.parse(rawSrvs);
            if (Array.isArray(parsed)) {
              matchedServer = parsed.find((s: any) => s?.id === srvId) || null;
            }
          }
        } catch {}
        if (!matchedServer) return;

        if (!(matchedServer.auto_delete_hours && matchedServer.auto_delete_hours > 0)) {
          setCommunityUnreadCount(prev => prev + 1);
        }
        const rawText = String(payload.message.content || '').toLowerCase();
        if (rawText.includes('@everyone') || (myUsernameLower && rawText.includes(`@${myUsernameLower}`))) {
          playSoftNotifyChime('message');
          triggerBgSocialToast({
            title: `${payload.message.display_name || payload.message.username || 'Operative'} đã nhắc đến bạn`,
            body: payload.message.content || 'Có tin nhắn mới trong Spy Jam',
            avatar: payload.message.avatar || null,
          });
        }
      });

      socialCh.on('broadcast', { event: 'follow_update' }, ({ payload }: { payload: any }) => {
        if (!payload || payload.targetId !== myUserId) return;
        if (payload.action === 'follow') {
          setCommunityUnreadCount(prev => prev + 1);
          triggerBgSocialToast({
            title: payload.followerDisplayName || payload.followerUsername || 'Spy Jam',
            body: 'Đã gửi lời mời kết bạn / theo dõi bạn',
            avatar: payload.followerAvatar || null,
          });
        }
      });

      socialCh.subscribe((status: string) => {
        if (status === 'SUBSCRIBED') {
          const payload = buildBgUserPresencePayload();
          if (payload && payload.status !== 'offline') {
            socialCh.send({ type: 'broadcast', event: 'user_presence', payload });
          }
        }
      });

      bgHeartbeat = setInterval(() => {
        const payload = buildBgUserPresencePayload();
        if (payload && payload.status !== 'offline' && socialCh) {
          socialCh.send({
            type: 'broadcast',
            event: 'user_presence_heartbeat',
            payload: { id: myUserId },
          });
        }
      }, 50_000);
    }, 180);

    return () => {
      disposed = true;
      clearTimeout(attachTimer);
      if (bgHeartbeat) clearInterval(bgHeartbeat);
      window.removeEventListener('beforeunload', handleBeforeUnload);
      bgSocialChannelRef.current = null;
      if (socialCh) {
        client.removeChannel(socialCh).catch(() => {
          try { socialCh.unsubscribe(); } catch {}
        });
      }
    };
  }, [hasMountedCommunity, currentUser?.id, currentUser?.username, playSoftNotifyChime, triggerBgSocialToast, buildBgUserPresencePayload]);

  // Cập nhật bài hát đang nghe real-time lên presence khi CommunityView đang ở chế độ lazy
  useEffect(() => {
    if (hasMountedCommunity || !bgSocialChannelRef.current) return;
    const payload = buildBgUserPresencePayload();
    if (payload && payload.status !== 'offline') {
      bgSocialChannelRef.current.send({
        type: 'broadcast',
        event: 'user_presence',
        payload,
      });
    }
  }, [hasMountedCommunity, currentTrack?.id, isPlaying, currentUser?.thought, currentUser?.bio, buildBgUserPresencePayload]);

  const handleAcceptBgVoiceInvite = useCallback((targetInvite?: IncomingVoiceInviteItem) => {
    const inv = targetInvite || primaryBgVoiceInvite;
    if (!inv) return;
    const invKey = getVoiceInviteKey(inv);
    setBgVoiceInvites(prev => removeVoiceInviteFromQueue(prev, { key: invKey }));
    setBgSocialToast(null);
    setPendingAcceptedVoiceInvite(inv);
    if (effectiveIsMiniBar) {
      handleRestoreFromDesktopMiniBar();
    }
    setHasMountedCommunity(true);
    setCurrentView('community');
  }, [primaryBgVoiceInvite, effectiveIsMiniBar, handleRestoreFromDesktopMiniBar]);

  const handleDeclineBgVoiceInvite = useCallback((targetInvite?: IncomingVoiceInviteItem) => {
    const inv = targetInvite || primaryBgVoiceInvite;
    if (!inv) return;
    const invKey = getVoiceInviteKey(inv);
    setBgVoiceInvites(prev => removeVoiceInviteFromQueue(prev, { key: invKey }));
    setExternalDismissInviteKey(invKey);
    setExternalDismissInviteNonce(n => n + 1);
    if (currentUser && bgSocialChannelRef.current) {
      try {
        bgSocialChannelRef.current.send({
          type: 'broadcast',
          event: 'voice_call_declined',
          payload: {
            callId: inv.callId,
            channelId: inv.channelId,
            serverId: inv.serverId,
            isDmCall: isDmVoiceInvite(inv),
            fromUserId: inv.fromUserId,
            declinedByUserId: currentUser.id,
            declinedByName: currentUser.display_name || currentUser.username || 'Người dùng',
          },
        });
      } catch {}
    }
  }, [primaryBgVoiceInvite, currentUser]);

  const handleOpenCommunityFromToast = useCallback(() => {
    setBgSocialToast(null);
    if (effectiveIsMiniBar) {
      handleRestoreFromDesktopMiniBar();
    }
    setHasMountedCommunity(true);
    setCurrentView('community');
  }, [effectiveIsMiniBar, handleRestoreFromDesktopMiniBar]);

  const handleCommunityBackgroundSocialAlert = useCallback(
    (alert: {
      kind: 'voice_invite' | 'voice_cancel' | 'dm' | 'mention' | 'follow';
      invite?: any;
      title?: string;
      body?: string;
      avatar?: string | null;
    }) => {
      const isUserFocusedInSpyJam = currentView === 'community' && !effectiveIsMiniBar;
      if (isUserFocusedInSpyJam) return;

      if (alert.kind === 'voice_invite' && alert.invite) {
        setBgVoiceInvites(prev => upsertVoiceInviteQueue(prev, alert.invite));
      } else if (alert.kind === 'voice_cancel') {
        setBgVoiceInvites(prev =>
          removeVoiceInviteFromQueue(prev, {
            callId: alert.invite?.callId,
            channelId: alert.invite?.channelId,
            fromUserId: alert.invite?.fromUserId,
          })
        );
      } else if (alert.title && alert.body) {
        if (alert.kind === 'dm' || alert.kind === 'mention') {
          playSoftNotifyChime('message');
        }
        triggerBgSocialToast({
          title: alert.title,
          body: alert.body,
          avatar: alert.avatar || null,
        });
      }
    },
    [currentView, effectiveIsMiniBar, playSoftNotifyChime, triggerBgSocialToast]
  );

  const handleToggleMiniWidget = useCallback(async () => {
    if (isTauriApp) {
      if (isDesktopMiniBar) {
        handleRestoreFromDesktopMiniBar();
      } else {
        handleEnterDesktopMiniBar();
      }
      return;
    }

    // On Web Browser: open native popup window
    const miniUrl = window.location.href.split('#')[0].split('?')[0] + '#mini';
    const popup = window.open(
      miniUrl,
      'SpytifyMini',
      'width=500,height=130,menubar=no,toolbar=no,location=no,status=no,resizable=no'
    );
    if (popup) {
      popup.focus();
    }
  }, [isTauriApp, isDesktopMiniBar, handleRestoreFromDesktopMiniBar, handleEnterDesktopMiniBar]);

  const clearYtMvHandoff = () => {
    ytMvHandoffActiveRef.current = false;
    setIsYtMvBuffering(false);
    if (ytMvHandoffTimeoutRef.current) {
      clearTimeout(ytMvHandoffTimeoutRef.current);
      ytMvHandoffTimeoutRef.current = null;
    }
    if (ytMvHandoffFadeTimerRef.current) {
      clearInterval(ytMvHandoffFadeTimerRef.current);
      ytMvHandoffFadeTimerRef.current = null;
    }
  };

  const completeYtMvHandoff = (ytChannel: 1 | 2) => {
    if (!ytMvHandoffActiveRef.current) return;
    ytMvHandoffActiveRef.current = false;
    if (ytMvHandoffTimeoutRef.current) {
      clearTimeout(ytMvHandoffTimeoutRef.current);
      ytMvHandoffTimeoutRef.current = null;
    }
    if (ytMvHandoffFadeTimerRef.current) {
      clearInterval(ytMvHandoffFadeTimerRef.current);
      ytMvHandoffFadeTimerRef.current = null;
    }

    const handoffSession = playSessionIdRef.current;
    const handoffTrackId = currentTrackRef.current?.id;
    const activeAudio = onlineAudioRef.current;
    const exactTime =
      activeAudio && !activeAudio.paused && Number.isFinite(activeAudio.currentTime)
        ? activeAudio.currentTime
        : (currentTimeRef.current || 0);

    pendingYtSeekRef.current = null;
    if (exactTime > 1) {
      sendYtCmd('seekTo', [exactTime + 0.15, true], ytChannel);
    }

    ytHasStartedPlayingRef.current = true;
    const targetYtPct = toPerceptualPlayerPercent(volumeRef.current);
    const startAudioVol = activeAudio ? activeAudio.volume : 0;

    let step = 0;
    const TOTAL_STEPS = 3;
    const finishHandoff = () => {
      if (ytMvHandoffFadeTimerRef.current) {
        clearInterval(ytMvHandoffFadeTimerRef.current);
        ytMvHandoffFadeTimerRef.current = null;
      }
      setIsYtMvBuffering(false);
      if (playSessionIdRef.current !== handoffSession || currentTrackRef.current?.id !== handoffTrackId) {
        return;
      }
      sendYtCmd(volumeRef.current === 0 ? 'mute' : 'unMute', [], ytChannel);
      sendYtCmd('setVolume', [toPerceptualPlayerPercent(volumeRef.current)], ytChannel);
      clearAudioElement(onlineAudio1Ref.current);
      clearAudioElement(onlineAudio2Ref.current);
      ytMusicFallbackActiveRef.current = false;
      ytMusicFallbackTriedRef.current = false;
    };

    if (volumeRef.current > 0) {
      sendYtCmd('unMute', [], ytChannel);
    } else {
      sendYtCmd('mute', [], ytChannel);
    }

    ytMvHandoffFadeTimerRef.current = setInterval(() => {
      if (
        playSessionIdRef.current !== handoffSession ||
        currentTrackRef.current?.id !== handoffTrackId ||
        !showYoutubeVideoRef.current
      ) {
        if (ytMvHandoffFadeTimerRef.current) {
          clearInterval(ytMvHandoffFadeTimerRef.current);
          ytMvHandoffFadeTimerRef.current = null;
        }
        setIsYtMvBuffering(false);
        return;
      }
      step += 1;
      const t = step / TOTAL_STEPS;
      sendYtCmd('setVolume', [Math.round(targetYtPct * t)], ytChannel);
      if (activeAudio && !activeAudio.paused) {
        activeAudio.volume = Math.max(0, startAudioVol * (1 - t));
      }
      if (step >= TOTAL_STEPS) {
        finishHandoff();
      }
    }, 40);
  };

  const unmountAllYtIframes = () => {
    clearYtMvHandoff();
    sendYtCmd('pauseVideo', [], 1);
    sendYtCmd('stopVideo', [], 1);
    sendYtCmd('pauseVideo', [], 2);
    sendYtCmd('stopVideo', [], 2);
    latestYtVideoId1Ref.current = null;
    latestYtVideoId2Ref.current = null;
    ytIframeSrc1Ref.current = null;
    ytIframeSrc2Ref.current = null;
    setYtVideoId1(null);
    setYtVideoId2(null);
    setYtIframeSrc1(null);
    setYtIframeSrc2(null);
    setYtProbeVideoId(null);
    showYoutubeVideoRef.current = false;
    setShowYoutubeVideo(false);
  };

  const loadOrMountYtChannel = (
    videoId: string,
    channel: 1 | 2,
    volPct: number,
    forceRemount = false,
    prevHadStartedPlaying = ytHasStartedPlayingRef.current
  ) => {
    clearYtLoadTimers();
    ytLastSwitchAtRef.current = Date.now();
    if (!ytMvHandoffActiveRef.current) {
      ytExpectStartNearZeroRef.current = true;
      desktopSeekCooldownRef.current = { targetTime: 0, expiresAt: Date.now() + 2800 };
    }
    if (channel === 1) {
      ytConfirmedVideoId1Ref.current = null;
    } else {
      ytConfirmedVideoId2Ref.current = null;
    }

    if (channel === 1) {
      latestYtVideoId1Ref.current = videoId;
      setYtVideoId1(videoId);
    } else {
      latestYtVideoId2Ref.current = videoId;
      setYtVideoId2(videoId);
    }

    const currentSrcId = channel === 1 ? ytIframeSrc1Ref.current : ytIframeSrc2Ref.current;
    const target = channel === 1 ? ytIframe1Ref.current : ytIframe2Ref.current;
    const isIframeReady = channel === 1 ? ytIframeReady1Ref.current : ytIframeReady2Ref.current;

    const shouldUpdateSrc = shouldRemountYouTubeIframe({
      currentSrcId,
      isIframeReady,
      hadStartedPlaying: prevHadStartedPlaying,
      forceRemount,
    });

    const useSeekToZero = shouldUseSeekToZeroForYouTubeRepeat({
      currentSrcId,
      targetVideoId: videoId,
      isIframeReady,
      isSameChannel: true,
    });

    if (shouldUpdateSrc) {
      if (channel === 1) {
        ytIframeReady1Ref.current = false;
        ytIframeSrc1Ref.current = videoId;
        setYtIframeSrc1(videoId);
      } else {
        ytIframeReady2Ref.current = false;
        ytIframeSrc2Ref.current = videoId;
        setYtIframeSrc2(videoId);
      }
    } else if (target?.contentWindow) {
      // Reuse the already-mounted and ready iframe cleanly
      target.contentWindow.postMessage(
        JSON.stringify({ event: 'listening', id: channel, channel: 'widget' }), '*'
      );
      if (useSeekToZero) {
        if (channel === 1) ytConfirmedVideoId1Ref.current = videoId;
        else ytConfirmedVideoId2Ref.current = videoId;
        sendYtCmd('seekTo', [0, true], channel);
      } else {
        sendYtCmd('loadVideoById', [videoId, 0], channel);
      }
      if (ytMvHandoffActiveRef.current) {
        sendYtCmd('mute', [], channel);
        sendYtCmd('setVolume', [0], channel);
      } else {
        if (volumeRef.current > 0) {
          sendYtCmd('unMute', [], channel);
        } else {
          sendYtCmd('mute', [], channel);
        }
        sendYtCmd('setVolume', [Math.max(0, Math.min(100, Math.round(volPct)))], channel);
      }
      sendYtCmd('playVideo', [], channel);
      sendYtCmd('setPlaybackRate', [playbackRateRef.current], channel);
    }

    [150, 450, 950, 1750].forEach((delay) => {
      const tid = setTimeout(() => {
        if (
          activeYtChannelRef.current !== channel ||
          currentTrackRef.current?.source !== 'youtube' ||
          !isPlayingRef.current ||
          (ytMusicFallbackActiveRef.current && !ytMvHandoffActiveRef.current)
        ) {
          return;
        }
        const target = channel === 1 ? ytIframe1Ref.current : ytIframe2Ref.current;
        if (target?.contentWindow) {
          target.contentWindow.postMessage(
            JSON.stringify({ event: 'listening', id: channel, channel: 'widget' }), '*'
          );
        }
        if (ytMvHandoffActiveRef.current) {
          sendYtCmd('mute', [], channel);
          sendYtCmd('setVolume', [0], channel);
        } else if (!crossfadeActiveRef.current) {
          const curVol = volumeRef.current;
          sendYtCmd(curVol === 0 ? 'mute' : 'unMute', [], channel);
          sendYtCmd('setVolume', [toPerceptualPlayerPercent(curVol)], channel);
        }
        if (!ytHasStartedPlayingRef.current) {
          if (delay === 1750 && useSeekToZero) {
            sendYtCmd('loadVideoById', [videoId, 0], channel);
          }
          sendYtCmd('playVideo', [], channel);
        }
        sendYtCmd('setPlaybackRate', [playbackRateRef.current], channel);
      }, delay);
      ytLoadTimersRef.current.push(tid);
    });
  };

  const handleYtIframeLoad = (channel: 1 | 2) => {
    try {
      const targetIframe = channel === 1 ? ytIframe1Ref.current : ytIframe2Ref.current;
      targetIframe?.contentWindow?.postMessage(
        JSON.stringify({ event: 'listening', id: channel, channel: 'widget' }), '*'
      );
      if (channel === 1) ytIframeReady1Ref.current = true;
      else ytIframeReady2Ref.current = true;
      if (ytCaptionsEnabledRef.current) {
        window.setTimeout(() => {
          if (ytCaptionsEnabledRef.current) applyYtCaptions(true, channel);
        }, 500);
      }

      const desiredVid = channel === 1 ? latestYtVideoId1Ref.current : latestYtVideoId2Ref.current;
      const mountedSrcVid = channel === 1 ? ytIframeSrc1Ref.current : ytIframeSrc2Ref.current;
      if (
        !desiredVid ||
        currentTrackRef.current?.source !== 'youtube' ||
        (ytMusicFallbackActiveRef.current && !ytMvHandoffActiveRef.current) ||
        (!crossfadeActiveRef.current && activeYtChannelRef.current !== channel) ||
        !isPlayingRef.current ||
        userInitiatedPauseRef.current
      ) {
        sendYtCmd('pauseVideo', [], channel);
        sendYtCmd('stopVideo', [], channel);
        return;
      }
      if (desiredVid !== mountedSrcVid) {
        sendYtCmd('loadVideoById', [desiredVid, 0], channel);
      }
      if (isPlayingRef.current) {
        sendYtCmd('playVideo', [], channel);
      }
      sendYtCmd('setPlaybackRate', [playbackRateRef.current], channel);
      sendYtCmd('setPlaybackQuality', [ytQualityRef.current], channel);
      if (ytMvHandoffActiveRef.current) {
        sendYtCmd('mute', [], channel);
        sendYtCmd('setVolume', [0], channel);
      } else {
        if (volumeRef.current > 0) {
          sendYtCmd('unMute', [], channel);
        } else {
          sendYtCmd('mute', [], channel);
        }
        if (crossfadeActiveRef.current && activeYtChannelRef.current === channel) {
          sendYtCmd('setVolume', [0], channel);
        } else {
          const curVol = volumeRef.current;
          sendYtCmd('setVolume', [toPerceptualPlayerPercent(curVol)], channel);
        }
      }
    } catch {}
  };

  const handleToggleBackgroundPlay = () => {
    setIsBackgroundPlayEnabled(prev => {
      const next = !prev;
      isBackgroundPlayEnabledRef.current = next;
      try {
        localStorage.setItem('spytify_bg_play_enabled', String(next));
      } catch {}
      if (!next) {
        bgKeepAliveAudioRef.current?.pause();
        showNotification(language === 'vi' ? '🔕 Đã tắt chế độ phát nhạc nền khi tắt màn hình' : '🔕 Background playback disabled');
      } else {
        if (isPlayingRef.current) {
          bgKeepAliveAudioRef.current?.play().catch(() => {});
        }
        showNotification(language === 'vi' ? '🎧 Đã bật chế độ phát nhạc nền khi khóa màn hình' : '🎧 Background playback enabled');
      }
      return next;
    });
  };

  // ─── MOBILE/WEB BACKGROUND PLAY KEEP-ALIVE & SCREEN-LOCK RECOVERY ─────────
  useEffect(() => {
    const keepAlive = new Audio();
    keepAlive.src = createSilentKeepAliveWavUri();
    keepAlive.loop = true;
    keepAlive.volume = 0.01;
    (keepAlive as any).playsInline = true;
    keepAlive.preload = 'auto';
    bgKeepAliveAudioRef.current = keepAlive;

    const handleVisibilityState = () => {
      if (document.hidden) {
        if (userInitiatedPauseRef.current || !isPlayingRef.current) return;
        lastHiddenAtRef.current = Date.now();
        bgKeepAliveAudioRef.current?.play().catch(() => {});

        // On mobile web/iOS, YouTube iframes are killed by WebKit when screen locks.
        // Hand over to direct HTML5 audio stream ONLY on mobile web hosts so Desktop never plays dual audio!
        const isMobileWebHost =
          typeof window !== 'undefined' &&
          Boolean((window as any).__TAURI_WEB_SHIM__) &&
          /iPhone|iPad|iPod|Android/i.test(navigator.userAgent);
        const track = currentTrackRef.current;
        if (isMobileWebHost && track?.source === 'youtube' && !ytMusicFallbackActiveRef.current && onlineAudioRef.current) {
          const rawVid = extractCleanYtId(track.path_or_url || track.id);
          if (rawVid) {
            const sessionAtHidden = playSessionIdRef.current;
            const targetAudio = onlineAudioRef.current;
            const streamProxy = `/api/yt-stream?proxy=1&videoId=${encodeURIComponent(rawVid)}`;
            const cur = currentTimeRef.current || 0;
            targetAudio.src = streamProxy;
            targetAudio.currentTime = cur;
            targetAudio.volume = toPerceptualVolume(volumeRef.current);
            (targetAudio as any).playsInline = true;
            targetAudio.setAttribute('playsinline', 'true');
            applyPlaybackRateToAudio(targetAudio);
            targetAudio.play().then(() => {
              if (
                playSessionIdRef.current !== sessionAtHidden ||
                !document.hidden ||
                !isPlayingRef.current ||
                userInitiatedPauseRef.current
              ) {
                clearAudioElement(targetAudio);
                return;
              }
              ytMusicFallbackActiveRef.current = true;
              unmountAllYtIframes();
            }).catch(() => {});
          }
        } else if (onlineAudioRef.current && !onlineAudioRef.current.paused) {
          onlineAudioRef.current.play().catch(() => {});
        }
      } else {
        const cur = currentTrackRef.current;
        const trackUsesHtmlAudio = Boolean(
          cur &&
            (cur.source === 'local' ||
              cur.source === 'audius' ||
              (cur.source === 'youtube' && ytMusicFallbackActiveRef.current))
        );
        if (
          trackUsesHtmlAudio &&
          onlineAudioRef.current &&
          onlineAudioRef.current.src &&
          !onlineAudioRef.current.src.startsWith('data:audio/wav')
        ) {
          if (!onlineAudioRef.current.paused) {
            commitDisplayTime(onlineAudioRef.current.currentTime, true);
            currentTimeRef.current = onlineAudioRef.current.currentTime;
            setIsPlaying(true);
            isPlayingRef.current = true;
          } else if (isPlayingRef.current && !userInitiatedPauseRef.current) {
            onlineAudioRef.current.play().catch(() => {});
          }
        } else {
          if (onlineAudio1Ref.current && !onlineAudio1Ref.current.paused) {
            onlineAudio1Ref.current.pause();
          }
          if (onlineAudio2Ref.current && !onlineAudio2Ref.current.paused) {
            onlineAudio2Ref.current.pause();
          }
          if (cur?.source === 'youtube' && isPlayingRef.current && !userInitiatedPauseRef.current) {
            sendYtCmd('playVideo', [], activeYtChannelRef.current);
          }
        }
      }
    };

    document.addEventListener('visibilitychange', handleVisibilityState);
    window.addEventListener('pagehide', handleVisibilityState);

    return () => {
      document.removeEventListener('visibilitychange', handleVisibilityState);
      window.removeEventListener('pagehide', handleVisibilityState);
      keepAlive.pause();
      keepAlive.src = '';
      bgKeepAliveAudioRef.current = null;
    };
  }, []);

  useEffect(() => {
    const keepAlive = bgKeepAliveAudioRef.current;
    if (!keepAlive) return;
    if (isPlaying && isBackgroundPlayEnabled) {
      keepAlive.play().catch(() => {});
    } else {
      keepAlive.pause();
    }
  }, [isPlaying, isBackgroundPlayEnabled]);

  // ─── SCREEN WAKE LOCK (Giữ sáng màn hình để iPhone không ngắt iframe YouTube) ──
  const wakeLockRef = useRef<any>(null);

  const requestWakeLock = useCallback(async () => {
    if (typeof navigator !== 'undefined' && 'wakeLock' in navigator) {
      try {
        if (!wakeLockRef.current) {
          wakeLockRef.current = await (navigator as any).wakeLock.request('screen');
          wakeLockRef.current?.addEventListener('release', () => {
            wakeLockRef.current = null;
          });
        }
      } catch {
        wakeLockRef.current = null;
      }
    }
  }, []);

  const releaseWakeLock = useCallback(async () => {
    try {
      if (wakeLockRef.current) {
        await wakeLockRef.current.release();
        wakeLockRef.current = null;
      }
    } catch {}
  }, []);

  useEffect(() => {
    if (isPlaying && isBackgroundPlayEnabled) {
      requestWakeLock();
    } else {
      releaseWakeLock();
    }
  }, [isPlaying, isBackgroundPlayEnabled, requestWakeLock, releaseWakeLock]);

  useEffect(() => {
    const handleVis = () => {
      if (document.visibilityState === 'visible' && isPlayingRef.current && isBackgroundPlayEnabledRef.current) {
        requestWakeLock();
      }
    };
    document.addEventListener('visibilitychange', handleVis);
    return () => {
      document.removeEventListener('visibilitychange', handleVis);
      releaseWakeLock();
    };
  }, [requestWakeLock, releaseWakeLock]);

  const sendScCmd = (method: string, value?: unknown, channel?: 1 | 2) => {
    const ch = channel ?? activeScChannelRef.current;
    const target = ch === 1 ? scIframe1Ref.current : scIframe2Ref.current;
    if (target?.contentWindow) {
      target.contentWindow.postMessage(
        JSON.stringify({ method, value }), '*'
      );
    }
  };

  // Silent background YouTube embed playability probe + pre-resolution for uninterrupted crossfade
  const probeYoutubeEmbedPlayable = useCallback(async (
    videoId: string,
    options?: { ignoreHidden?: boolean }
  ): Promise<'playable' | 'blocked' | 'inconclusive'> => {
    const cleanVid = extractCleanYtId(videoId) || videoId.trim();
    if (!cleanVid) return 'blocked';
    if (verifiedYtPlayableIdsRef.current.has(cleanVid)) return 'playable';
    if (blockedYtVideoIdsRef.current.has(cleanVid)) return 'blocked';

    // Fast native Innertube WEB playability pre-check on Desktop (works minimized/background)
    let nativeEmbedOk: boolean | null = null;
    if (isTauriApp) {
      try {
        nativeEmbedOk = await invoke<boolean | null>('check_youtube_embeddable', { videoId: cleanVid });
        if (nativeEmbedOk === false) {
          blockedYtVideoIdsRef.current.add(cleanVid);
          return 'blocked';
        }
      } catch {}
    }

    const runProbe = () => new Promise<'playable' | 'blocked' | 'inconclusive'>((resolve) => {
      if (
        !options?.ignoreHidden &&
        (crossfadeActiveRef.current ||
          isTrayModeRef.current ||
          (typeof document !== 'undefined' && document.hidden))
      ) {
        resolve(nativeEmbedOk === true ? 'playable' : 'inconclusive');
        return;
      }

      let finished = false;
      let readySeen = false;
      let bufferingSeen = false;
      let timeoutId: ReturnType<typeof setTimeout> | null = null;

      const finish = (status: 'playable' | 'blocked' | 'inconclusive') => {
        if (finished) return;
        finished = true;
        if (timeoutId) clearTimeout(timeoutId);
        window.removeEventListener('message', onProbeMsg);
        try {
          const win = ytProbeIframeRef.current?.contentWindow;
          win?.postMessage(JSON.stringify({ event: 'command', func: 'stopVideo', args: [] }), '*');
        } catch {}
        setYtProbeVideoId(curr => (curr === cleanVid ? null : curr));
        resolve(status);
      };

      const onProbeMsg = (event: MessageEvent) => {
        const probeWin = ytProbeIframeRef.current?.contentWindow;
        if (!probeWin || event.source !== probeWin) return;
        try {
          const data = typeof event.data === 'string' ? JSON.parse(event.data) : event.data;
          if (!data) return;

          if (data.event === 'onReady') {
            readySeen = true;
            probeWin.postMessage(JSON.stringify({ event: 'command', func: 'mute', args: [] }), '*');
            probeWin.postMessage(JSON.stringify({ event: 'command', func: 'setVolume', args: [0] }), '*');
            probeWin.postMessage(JSON.stringify({ event: 'command', func: 'playVideo', args: [] }), '*');
          } else if (data.event === 'onError' || data.info?.errorCode) {
            finish('blocked');
          } else if (data.event === 'onStateChange') {
            if (data.info === 1) {
              finish('playable');
            } else if (data.info === 3) {
              bufferingSeen = true;
            } else if (data.info === 2) {
              finish('blocked');
            } else if (data.info === 5 || data.info === -1) {
              probeWin.postMessage(JSON.stringify({ event: 'command', func: 'mute', args: [] }), '*');
              probeWin.postMessage(JSON.stringify({ event: 'command', func: 'playVideo', args: [] }), '*');
            }
          } else if (data.event === 'infoDelivery' && data.info) {
            if (data.info.playerState === 1 || (typeof data.info.currentTime === 'number' && data.info.currentTime > 0)) {
              finish('playable');
            }
          }
        } catch {}
      };

      window.addEventListener('message', onProbeMsg);
      setYtProbeVideoId(cleanVid);

      timeoutId = setTimeout(() => {
        if (!options?.ignoreHidden && (crossfadeActiveRef.current || (typeof document !== 'undefined' && document.hidden))) {
          finish(nativeEmbedOk === true ? 'playable' : 'inconclusive');
        } else if (readySeen && !bufferingSeen) {
          finish('blocked');
        } else {
          finish('inconclusive');
        }
      }, 3200);
    });

    const chained = ytProbeQueueRef.current.then(runProbe, runProbe);
    ytProbeQueueRef.current = chained.catch(() => 'inconclusive');
    return chained;
  }, [isTauriApp]);

  const resolveAndCacheYtAudioStream = useCallback(async (
    rawVid: string,
    title: string,
    artist: string,
    timeoutMs: number = 3500
  ): Promise<{ streamUrl: string; proxyUrl?: string | null; directUrl?: string | null; durationSecs: number; resolvedVideoId?: string; cachedAt?: number } | null> => {
    if (!isTauriApp || !rawVid) return null;
    const now = Date.now();
    const cached = preloadedYtStreamsRef.current.get(rawVid);
    if (cached && (!cached.cachedAt || now - cached.cachedAt < 25 * 60_000)) {
      return cached;
    }

    let timeoutHandle: ReturnType<typeof setTimeout> | null = null;
    try {
      const invokePromise = invoke<{
        stream_url: string | null;
        proxy_url?: string | null;
        resolved_video_id: string;
        duration_secs: number;
      }>('resolve_youtube_music_stream', {
        videoId: rawVid,
        title,
        artist,
      });

      const res = await Promise.race([
        invokePromise,
        new Promise<null>((resolve) => {
          timeoutHandle = setTimeout(() => resolve(null), timeoutMs);
        }),
      ]);
      if (!res) return null;

      const streamUrl = res.proxy_url || res.stream_url;
      if (!streamUrl) return null;

      if (preloadedYtStreamsRef.current.size >= 20) {
        const oldestKey = preloadedYtStreamsRef.current.keys().next().value;
        if (oldestKey) preloadedYtStreamsRef.current.delete(oldestKey);
      }

      const entry = {
        streamUrl,
        proxyUrl: res.proxy_url,
        directUrl: res.stream_url,
        durationSecs: res.duration_secs || 0,
        resolvedVideoId: res.resolved_video_id,
        cachedAt: Date.now(),
      };
      preloadedYtStreamsRef.current.set(rawVid, entry);
      return entry;
    } catch {
      return null;
    } finally {
      if (timeoutHandle !== null) clearTimeout(timeoutHandle);
    }
  }, [isTauriApp]);

  // Proactively verify upcoming YouTube tracks (audio-only stream on desktop when MV is closed; iframe probe only when needed)
  const prevalidateTrackForSeamlessSwitch = useCallback(async (candidate: Track | null | undefined) => {
    if (!candidate || candidate.source !== 'youtube' || checkIsLiveTrack(candidate)) return;
    const rawVid = extractCleanYtId(candidate.path_or_url || candidate.id);
    if (!rawVid) return;

    const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    if (isTauriApp && !isWebShim && !showYoutubeVideoRef.current) {
      if (prevalidatingIdsRef.current.has(rawVid)) return;
      prevalidatingIdsRef.current.add(rawVid);
      try {
        await resolveAndCacheYtAudioStream(rawVid, candidate.title, candidate.artist, 6000);
      } finally {
        prevalidatingIdsRef.current.delete(rawVid);
      }
      return;
    }

    if (verifiedYtPlayableIdsRef.current.has(rawVid)) return;
    const existingAlt = blockedYtVideoIdsRef.current.has(rawVid)
      ? getCachedUnblockedVideoId(candidate.title, candidate.artist, rawVid, blockedYtVideoIdsRef.current)
      : null;
    if (
      blockedYtVideoIdsRef.current.has(rawVid) &&
      ((existingAlt && verifiedYtPlayableIdsRef.current.has(existingAlt)) || preloadedYtStreamsRef.current.has(rawVid))
    ) {
      return;
    }

    if (prevalidatingIdsRef.current.has(rawVid)) return;
    prevalidatingIdsRef.current.add(rawVid);

    try {
      const status = await probeYoutubeEmbedPlayable(rawVid);
      if (status === 'playable') {
        verifiedYtPlayableIdsRef.current.add(rawVid);
        return;
      }

      if (status === 'blocked') {
        blockedYtVideoIdsRef.current.add(rawVid);

        if (recommendModeRef.current === 'fresh' && !isScopedPlaylistContext(activeQueueContextRef.current)) {
          if (candidate.title) listenedHistoryTitlesRef.current.add(candidate.title.trim().toLowerCase());
          if (candidate.id) listenedHistoryTitlesRef.current.add(candidate.id.toLowerCase());
          listenedHistoryTitlesRef.current.add(rawVid.toLowerCase());

          if (preloadedNextTrackRef.current?.id === candidate.id) {
            const remaining = preloadedAlternativesRef.current.filter(alt => {
              if (alt.id === candidate.id) return false;
              const altVid = alt.source === 'youtube' ? extractCleanYtId(alt.path_or_url || alt.id) : null;
              return !altVid || !blockedYtVideoIdsRef.current.has(altVid);
            });
            const nextFresh = remaining[0] || null;
            preloadedNextTrackRef.current = nextFresh;
            setPreloadedNextTrack(nextFresh);
            preloadedAlternativesRef.current = remaining.slice(1);
            setPreloadedAlternatives(remaining.slice(1));
            if (remaining.length < 2 && currentTrackRef.current) {
              fetchUpcomingForTrack(currentTrackRef.current);
            }
          }
          return;
        }

        for (let attempt = 0; attempt < 3; attempt++) {
          const altVid = await resolveUnblockedAudioVideoId(
            candidate.title,
            candidate.artist,
            rawVid,
            undefined,
            blockedYtVideoIdsRef.current
          );
          if (!altVid || blockedYtVideoIdsRef.current.has(altVid)) break;

          const altStatus = await probeYoutubeEmbedPlayable(altVid);
          if (altStatus === 'playable') {
            verifiedYtPlayableIdsRef.current.add(altVid);
            setCachedUnblockedVideoId(candidate.title, candidate.artist, altVid);
            return;
          }
          if (altStatus === 'blocked') {
            blockedYtVideoIdsRef.current.add(altVid);
            evictUnblockedAudioCache(candidate.title, candidate.artist, altVid);
          } else {
            break;
          }
        }
      }

      if (isTauriApp && !preloadedYtStreamsRef.current.has(rawVid)) {
        await resolveAndCacheYtAudioStream(rawVid, candidate.title, candidate.artist, 6000);
      }
    } finally {
      prevalidatingIdsRef.current.delete(rawVid);
    }
  }, [isTauriApp, probeYoutubeEmbedPlayable, resolveAndCacheYtAudioStream]);
  prevalidateTrackForSeamlessSwitchRef.current = prevalidateTrackForSeamlessSwitch;

  useEffect(() => {
    if (isCrossfading && ytProbeVideoId) {
      setYtProbeVideoId(null);
    }
  }, [isCrossfading, ytProbeVideoId]);

  useEffect(() => {
    if (!isPlaying || isCrossfading || isTrayModeRef.current) return;
    const candidates: Track[] = [];
    const seen = new Set<string>();
    for (const t of [effectiveUpcomingTrack, upcomingTrack, preloadedNextTrack]) {
      if (t && t.source === 'youtube' && !seen.has(t.id)) {
        seen.add(t.id);
        candidates.push(t);
      }
    }
    if (candidates.length === 0) return;

    let cancelled = false;
    const timer = setTimeout(async () => {
      for (const cand of candidates) {
        if (cancelled || crossfadeActiveRef.current) break;
        await prevalidateTrackForSeamlessSwitch(cand);
      }
    }, 2200);

    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [effectiveUpcomingTrack?.id, upcomingTrack?.id, preloadedNextTrack?.id, currentTrack?.id, isPlaying, isCrossfading, prevalidateTrackForSeamlessSwitch]);

  // Auto-resolve blocked/unavailable YouTube videos via YouTube Music API (`WEB_REMIX` + `VISIONOS` direct audio stream)
  const fallbackToYoutubeMusicStream = async (track: Track): Promise<boolean> => {
    if (ytMusicFallbackTriedRef.current) return false;
    ytMusicFallbackTriedRef.current = true;

    const sessionAtStart = playSessionIdRef.current;
    const rawVid = originalYtVideoIdRef.current || extractCleanYtId(track.path_or_url || track.id);
    const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);

    try {
      const res = await invoke<{
        stream_url: string | null;
        proxy_url?: string | null;
        resolved_video_id: string;
        duration_secs: number;
      }>('resolve_youtube_music_stream', {
        videoId: rawVid,
        title: track.title,
        artist: track.artist,
      });

      // Ensure user hasn't switched to another track while resolving
      if (playSessionIdRef.current !== sessionAtStart || currentTrackRef.current?.id !== track.id) return true;

      const streamUrl = (isTauriApp && res.proxy_url) ? res.proxy_url : (res.stream_url || res.proxy_url);
      const duringCrossfade = crossfadeActiveRef.current;
      let targetAudio = onlineAudioRef.current;
      if (duringCrossfade) {
        const currentAudioEl = activeAudioChannelRef.current === 1 ? onlineAudio1Ref.current : onlineAudio2Ref.current;
        if (currentAudioEl && !currentAudioEl.paused && currentAudioEl.src) {
          const altCh: 1 | 2 = activeAudioChannelRef.current === 1 ? 2 : 1;
          activeAudioChannelRef.current = altCh;
          targetAudio = altCh === 1 ? onlineAudio1Ref.current : onlineAudio2Ref.current;
          onlineAudioRef.current = targetAudio;
        }
      }

      if (streamUrl && targetAudio) {
        if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
        clearYtLoadTimers();
        const activeCh = activeYtChannelRef.current;
        if (duringCrossfade) {
          sendYtCmd('pauseVideo', [], activeCh);
          sendYtCmd('stopVideo', [], activeCh);
          if (activeCh === 1) {
            latestYtVideoId1Ref.current = null;
            setYtVideoId1(null);
            ytIframeSrc1Ref.current = null;
            setYtIframeSrc1(null);
          } else {
            latestYtVideoId2Ref.current = null;
            setYtVideoId2(null);
            ytIframeSrc2Ref.current = null;
            setYtIframeSrc2(null);
          }
        } else {
          unmountAllYtIframes();
          const otherAudio = targetAudio === onlineAudio1Ref.current ? onlineAudio2Ref.current : onlineAudio1Ref.current;
          clearAudioElement(otherAudio);
        }
        setShowYoutubeVideo(false);

        if (
          res.resolved_video_id &&
          res.resolved_video_id !== rawVid &&
          !blockedYtVideoIdsRef.current.has(res.resolved_video_id)
        ) {
          resolvedAltYtVideoIdRef.current = res.resolved_video_id;
          setCachedUnblockedVideoId(track.title, track.artist, res.resolved_video_id);
        }

        if (rawVid) {
          preloadedYtStreamsRef.current.set(rawVid, {
            streamUrl,
            proxyUrl: res.proxy_url,
            durationSecs: res.duration_secs || 0,
            resolvedVideoId: res.resolved_video_id,
          });
        }

        ytMusicFallbackActiveRef.current = true;
        targetAudio.pause();
        if (isWebShim) {
          targetAudio.removeAttribute('crossorigin');
        } else {
          targetAudio.crossOrigin = 'anonymous';
        }
        (targetAudio as any).playsInline = true;
        targetAudio.setAttribute('playsinline', 'true');
        targetAudio.setAttribute('webkit-playsinline', 'true');
        targetAudio.src = streamUrl;
        targetAudio.volume = duringCrossfade ? 0 : toPerceptualVolume(volumeRef.current);
        attachAudioElementToEqualizer(targetAudio);
        applyPlaybackRateToAudio(targetAudio);

        if (res.duration_secs > 0) {
          durationRef.current = res.duration_secs;
          if (!isTrayModeRef.current) setDuration(res.duration_secs);
        }

        try {
          await targetAudio.play();
        } catch (playErr) {
          if (res.proxy_url && res.proxy_url !== streamUrl) {
            targetAudio.src = res.proxy_url;
            applyPlaybackRateToAudio(targetAudio);
            await targetAudio.play();
          } else {
            throw playErr;
          }
        }

        if (playSessionIdRef.current !== sessionAtStart || currentTrackRef.current?.id !== track.id) {
          clearAudioElement(targetAudio);
          return true;
        }

        ytHasStartedPlayingRef.current = true;
        isPlayingRef.current = true;
        setIsPlaying(true);
        playStartTimestampRef.current = Date.now();
        if (typeof navigator !== 'undefined' && 'mediaSession' in navigator) {
          navigator.mediaSession.playbackState = 'playing';
        }
        showNotification(`🎵 YouTube Music Hi-Fi: ${track.title}`);
        return true;
      }

      if (
        res.resolved_video_id &&
        res.resolved_video_id !== rawVid &&
        !blockedYtVideoIdsRef.current.has(res.resolved_video_id) &&
        !triedYtVideoIdsRef.current.has(res.resolved_video_id)
      ) {
        triedYtVideoIdsRef.current.add(res.resolved_video_id);
        resolvedAltYtVideoIdRef.current = res.resolved_video_id;
        setCachedUnblockedVideoId(track.title, track.artist, res.resolved_video_id);
        ytHasStartedPlayingRef.current = false;
        isPlayingRef.current = true;
        setIsPlaying(true);
        loadOrMountYtChannel(
          res.resolved_video_id,
          activeYtChannelRef.current,
          duringCrossfade ? 0 : toPerceptualPlayerPercent(volumeRef.current),
          true
        );
        return true;
      }
    } catch (err) {
      console.warn('[YouTube Music Fallback] Error resolving stream:', err);
    }
    return false;
  };

  // Auto-resolve blocked/unavailable YouTube tracks via direct YouTube Music stream first on Desktop,
  // or verified unblocked Topic/Lyric channels.
  const handleYouTubeBlockedOrStalled = async (erroredTrack: Track) => {
    if (currentTrackRef.current?.id !== erroredTrack.id || currentTrackRef.current?.source !== 'youtube') return;
    const sessionAtStart = playSessionIdRef.current;
    if (ytRecoveringSessionRef.current === sessionAtStart) return;
    ytRecoveringSessionRef.current = sessionAtStart;

    if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
    if (ytUnavailableRetryTimerRef.current) clearTimeout(ytUnavailableRetryTimerRef.current);

    const activeCh = activeYtChannelRef.current;
    const failedVid =
      (activeCh === 1 ? latestYtVideoId1Ref.current : latestYtVideoId2Ref.current) ||
      extractCleanYtId(erroredTrack.path_or_url || erroredTrack.id);

    // If repeating an already-verified playable track, remount cleanly instead of blacklisting or skipping
    if (repeatModeRef.current === 'one' && failedVid && verifiedYtPlayableIdsRef.current.has(failedVid)) {
      console.warn('[YouTube Player] Remounting verified Repeat-One video without blacklisting:', failedVid);
      ytRecoveringSessionRef.current = null;
      loadOrMountYtChannel(failedVid, activeCh, toPerceptualPlayerPercent(volumeRef.current), true, false);
      return;
    }

    if (failedVid) {
      blockedYtVideoIdsRef.current.add(failedVid);
      triedYtVideoIdsRef.current.add(failedVid);
    }

    console.warn('[YouTube Player] Video stalled or blocked:', erroredTrack.title, erroredTrack.artist, failedVid);

    if (recommendModeRef.current === 'fresh' && !isScopedPlaylistContext(activeQueueContextRef.current)) {
      if (erroredTrack.title) listenedHistoryTitlesRef.current.add(erroredTrack.title.trim().toLowerCase());
      if (erroredTrack.id) listenedHistoryTitlesRef.current.add(erroredTrack.id.toLowerCase());
      if (failedVid) listenedHistoryTitlesRef.current.add(failedVid.toLowerCase());

      showNotification(
        language === 'vi'
          ? `⏭ "${erroredTrack.title}" bị chặn — Smart DJ chuyển sang bài mới khác...`
          : `⏭ "${erroredTrack.title}" restricted — skipping to a new Smart DJ track...`
      );
      isSkippingRef.current = false;
      handleNextRef.current(false, false);
      return;
    }

    const tryFallbackYoutubeMusic = async (): Promise<boolean> => {
      try {
        const recovered = await fallbackToYoutubeMusicStream(erroredTrack);
        if (playSessionIdRef.current !== sessionAtStart) return true;
        if (recovered) {
          if (ytMusicFallbackActiveRef.current) {
            showNotification(
              language === 'vi'
                ? `🎧 Đã chuyển sang luồng âm thanh trực tiếp: ${erroredTrack.title}`
                : `🎧 Switched to direct audio stream`
            );
          }
          return true;
        }
      } catch (err) {
        console.warn('[YouTube Player] Fallback stream error:', err);
      }
      return false;
    };

    const tryUnblockedAlternateIframe = async (): Promise<boolean> => {
      let candidateVideos: Array<{ videoId: string; title: string; author?: string }> = [];
      if (lastSearchResultsRef.current.length > 0) {
        candidateVideos = lastSearchResultsRef.current
          .filter(r => r.source === 'youtube')
          .map(r => ({
            videoId: extractCleanYtId(r.url_or_id) || r.url_or_id,
            title: r.title,
            author: r.artist,
          }))
          .filter(
            i =>
              i.videoId &&
              i.videoId !== failedVid &&
              !blockedYtVideoIdsRef.current.has(i.videoId) &&
              !triedYtVideoIdsRef.current.has(i.videoId)
          );
      }

      try {
        const unblockedVid = await resolveUnblockedAudioVideoId(
          erroredTrack.title,
          erroredTrack.artist,
          failedVid || undefined,
          candidateVideos
        );

        if (playSessionIdRef.current !== sessionAtStart || currentTrackRef.current?.id !== erroredTrack.id) {
          return true;
        }

        if (
          unblockedVid &&
          unblockedVid !== failedVid &&
          !blockedYtVideoIdsRef.current.has(unblockedVid) &&
          !triedYtVideoIdsRef.current.has(unblockedVid)
        ) {
          console.log('[YouTube Player] Switched to unblocked video:', unblockedVid);
          triedYtVideoIdsRef.current.add(unblockedVid);
          resolvedAltYtVideoIdRef.current = unblockedVid;
          setCachedUnblockedVideoId(erroredTrack.title, erroredTrack.artist, unblockedVid);
          ytHasStartedPlayingRef.current = false;
          ytBufferingExtendedRef.current = false;
          isPlayingRef.current = true;
          setIsPlaying(true);
          playStartTimestampRef.current = Date.now();
          loadOrMountYtChannel(unblockedVid, activeYtChannelRef.current, crossfadeActiveRef.current ? 0 : toPerceptualPlayerPercent(volumeRef.current), true);
          if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
          ytUnavailableTimerRef.current = setTimeout(() => {
            if (
              playSessionIdRef.current === sessionAtStart &&
              !ytHasStartedPlayingRef.current &&
              currentTrackRef.current?.source === 'youtube' &&
              currentTrackRef.current?.id === erroredTrack.id &&
              !ytMusicFallbackActiveRef.current
            ) {
              handleYouTubeBlockedOrStalledRef.current(currentTrackRef.current);
            }
          }, 4500);
          showNotification(
            language === 'vi'
              ? `▶ Đã đổi sang nguồn phát không bị chặn: ${erroredTrack.title}`
              : `▶ Switched to unblocked audio stream`
          );
          return true;
        }
      } catch (err) {
        console.warn('[YouTube Player] Error resolving unblocked video:', err);
      }
      return false;
    };

    try {
      const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);

      // Nếu popup video YouTube đang mở, ưu tiên tìm video thay thế phát được để giữ popup hiển thị liên tục!
      if (showYoutubeVideoRef.current || !isTauriApp || isWebShim) {
        if (await tryUnblockedAlternateIframe()) return;
        if (await tryFallbackYoutubeMusic()) return;
      } else {
        // Trên Desktop Tauri (khi không mở video): ưu tiên phát luồng trực tiếp của CHÍNH bài gốc qua VISIONOS proxy trước
        if (await tryFallbackYoutubeMusic()) return;
        if (await tryUnblockedAlternateIframe()) return;
      }

      if (
        playSessionIdRef.current === sessionAtStart &&
        currentTrackRef.current?.id === erroredTrack.id &&
        !ytHasStartedPlayingRef.current &&
        !ytMusicFallbackActiveRef.current
      ) {
        showNotification(
          language === 'vi'
            ? '⚠️ Bài hát này bị chặn bản quyền. Tự động chuyển bài tiếp theo...'
            : '⚠️ Track is copyright restricted. Skipping to next...'
        );
        setTimeout(() => {
          if (playSessionIdRef.current === sessionAtStart && currentTrackRef.current?.id === erroredTrack.id) {
            handleNext();
          }
        }, 1000);
      }
    } finally {
      if (ytRecoveringSessionRef.current === sessionAtStart) {
        ytRecoveringSessionRef.current = null;
      }
    }
  };
  handleYouTubeBlockedOrStalledRef.current = handleYouTubeBlockedOrStalled;

  const handleToggleYoutubeVideo = async () => {
    const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    const toggleTrack = currentTrackRef.current;
    if (toggleTrack?.source === 'catalog' && toggleTrack.video_url) {
      setShowYoutubeVideo(prev => !prev);
      return;
    }
    if (showYoutubeVideoRef.current) {
      if (ytMvHandoffActiveRef.current) {
        clearYtMvHandoff();
        unmountAllYtIframes();
        return;
      }

      setShowYoutubeVideo(false);
      const track = currentTrackRef.current;
      if (
        isTauriApp &&
        !isWebShim &&
        track &&
        track.source === 'youtube' &&
        !ytMusicFallbackActiveRef.current &&
        !checkIsLiveTrack(track)
      ) {
        const sessionAtToggle = playSessionIdRef.current;
        const rawVid = originalYtVideoIdRef.current || extractCleanYtId(track.path_or_url || track.id);
        const curYtCh = activeYtChannelRef.current;
        if (rawVid && onlineAudio1Ref.current) {
          resolveAndCacheYtAudioStream(rawVid, track.title, track.artist, 3500).then(async (cached) => {
            if (
              !cached ||
              playSessionIdRef.current !== sessionAtToggle ||
              currentTrackRef.current?.id !== track.id ||
              showYoutubeVideoRef.current
            ) {
              return;
            }
            const audioEl = onlineAudio1Ref.current;
            if (!audioEl) return;

            const waitForMetadata = (el: HTMLAudioElement, timeoutMs = 2000) =>
              el.readyState >= 1
                ? Promise.resolve()
                : new Promise<void>((resolve) => {
                    let done = false;
                    const finish = () => {
                      if (done) return;
                      done = true;
                      el.removeEventListener('loadedmetadata', finish);
                      el.removeEventListener('canplay', finish);
                      resolve();
                    };
                    el.addEventListener('loadedmetadata', finish, { once: true });
                    el.addEventListener('canplay', finish, { once: true });
                    setTimeout(finish, timeoutMs);
                  });

            const playAudioSeamlessFromLiveClock = async (srcUrl: string) => {
              const targetVol = toPerceptualVolume(volumeRef.current);
              audioEl.pause();
              audioEl.crossOrigin = 'anonymous';
              (audioEl as any).playsInline = true;
              audioEl.setAttribute('playsinline', 'true');
              audioEl.setAttribute('webkit-playsinline', 'true');
              audioEl.volume = 0;
              audioEl.src = srcUrl;
              attachAudioElementToEqualizer(audioEl);
              applyPlaybackRateToAudio(audioEl);
              if (cached.durationSecs > 0) {
                durationRef.current = cached.durationSecs;
                if (!isTrayModeRef.current) setDuration(cached.durationSecs);
              }
              await waitForMetadata(audioEl, 2000);
              if (
                playSessionIdRef.current !== sessionAtToggle ||
                currentTrackRef.current?.id !== track.id ||
                showYoutubeVideoRef.current
              ) {
                clearAudioElement(audioEl);
                return false;
              }
              const liveSec = Math.max(0, currentTimeRef.current || 0);
              if (liveSec > 0.5) {
                try {
                  audioEl.currentTime = liveSec + 0.12;
                } catch {}
              }
              const wasPlayingNow = isPlayingRef.current;
              activeAudioChannelRef.current = 1;
              onlineAudioRef.current = audioEl;
              ytMusicFallbackActiveRef.current = true;
              ytMusicFallbackTriedRef.current = true;
              if (wasPlayingNow) {
                await audioEl.play();
              }
              const startYtPct = toPerceptualPlayerPercent(volumeRef.current);
              await new Promise<void>((resolve) => {
                let step = 0;
                const STEPS = 3;
                const rampTimer = setInterval(() => {
                  if (
                    playSessionIdRef.current !== sessionAtToggle ||
                    currentTrackRef.current?.id !== track.id ||
                    showYoutubeVideoRef.current
                  ) {
                    clearInterval(rampTimer);
                    resolve();
                    return;
                  }
                  step += 1;
                  const t = step / STEPS;
                  audioEl.volume = Math.min(1, Math.max(0, targetVol * t));
                  sendYtCmd('setVolume', [Math.max(0, Math.round(startYtPct * (1 - t)))], curYtCh);
                  if (step >= STEPS) {
                    clearInterval(rampTimer);
                    audioEl.volume = targetVol;
                    sendYtCmd('mute', [], curYtCh);
                    resolve();
                  }
                }, 40);
              });
              if (
                playSessionIdRef.current !== sessionAtToggle ||
                currentTrackRef.current?.id !== track.id ||
                showYoutubeVideoRef.current
              ) {
                clearAudioElement(audioEl);
                ytMusicFallbackActiveRef.current = false;
                return false;
              }
              unmountAllYtIframes();
              setTimeout(() => {
                invoke('trim_memory').catch(() => {});
              }, 500);
              return true;
            };

            try {
              await playAudioSeamlessFromLiveClock(cached.streamUrl);
            } catch {
              const altUrl =
                cached.directUrl && cached.directUrl !== cached.streamUrl
                  ? cached.directUrl
                  : cached.proxyUrl;
              if (altUrl && altUrl !== cached.streamUrl) {
                try {
                  if (await playAudioSeamlessFromLiveClock(altUrl)) return;
                } catch {}
              }
              clearAudioElement(audioEl);
              ytMusicFallbackActiveRef.current = false;
              ytMusicFallbackTriedRef.current = false;
            }
          }).catch(() => {});
        }
      }
      return;
    }

    const track = currentTrackRef.current;
    if (!track || track.source !== 'youtube') {
      setShowYoutubeVideo(true);
      return;
    }

    const curCh = activeYtChannelRef.current;
    const originalVid = extractCleanYtId(track.path_or_url || track.id);
    const mountedSrcVid = curCh === 1 ? ytIframeSrc1Ref.current : ytIframeSrc2Ref.current;
    const activeVid =
      (curCh === 1 ? latestYtVideoId1Ref.current : latestYtVideoId2Ref.current) || mountedSrcVid;

    // 1. Already playing a non-blocked video (original OR previously switched alternative)
    if (!ytMusicFallbackActiveRef.current && activeVid && !blockedYtVideoIdsRef.current.has(activeVid)) {
      setShowYoutubeVideo(true);
      if (!mountedSrcVid || mountedSrcVid !== activeVid) {
        loadOrMountYtChannel(activeVid, curCh, toPerceptualPlayerPercent(volumeRef.current));
      } else if (isPlayingRef.current) {
        sendYtCmd('playVideo', [], curCh);
      }
      return;
    }

    // 2a. Audio-Only mode with unblocked original video -> zero-gap handoff (keep audio playing while muted iframe buffers)
    const originalIsBlocked = Boolean(originalVid && blockedYtVideoIdsRef.current.has(originalVid));
    if (ytMusicFallbackActiveRef.current && !originalIsBlocked && originalVid) {
      const liveSec = Math.max(0, onlineAudioRef.current?.currentTime || currentTimeRef.current || 0);
      pendingYtSeekRef.current = liveSec > 1 ? Math.floor(liveSec) : null;
      const handoffId = ++ytMvHandoffSessionRef.current;
      ytMvHandoffActiveRef.current = true;
      setIsYtMvBuffering(true);
      ytBufferingExtendedRef.current = false;
      loadOrMountYtChannel(originalVid, curCh, 0, true, false);
      setShowYoutubeVideo(true);

      if (ytMvHandoffTimeoutRef.current) clearTimeout(ytMvHandoffTimeoutRef.current);
      const sessionAtMount = playSessionIdRef.current;
      ytMvHandoffTimeoutRef.current = setTimeout(() => {
        if (
          playSessionIdRef.current === sessionAtMount &&
          ytMvHandoffActiveRef.current &&
          ytMvHandoffSessionRef.current === handoffId
        ) {
          clearYtMvHandoff();
          unmountAllYtIframes();
        }
      }, 6000);
      return;
    }

    // 2b. Direct audio fallback active or original video blocked -> find & verify playable alternative video, keeping audio playing while searching
    if (ytMusicFallbackActiveRef.current || originalIsBlocked) {
      if (ytVideoToggleResolvingRef.current) return;

      const sessionAtToggle = playSessionIdRef.current;
      ytVideoToggleResolvingRef.current = true;
      let altVid: string | null = null;

      try {
        const preloadedAlt = originalVid ? preloadedYtStreamsRef.current.get(originalVid)?.resolvedVideoId : undefined;
        const quickCandidates = [
          resolvedAltYtVideoIdRef.current,
          preloadedAlt,
          getCachedUnblockedVideoId(track.title, track.artist, originalVid || undefined, blockedYtVideoIdsRef.current),
        ].filter(
          (v): v is string =>
            Boolean(v && v !== originalVid && !blockedYtVideoIdsRef.current.has(v))
        );

        for (const cand of quickCandidates) {
          const st = await probeYoutubeEmbedPlayable(cand, { ignoreHidden: true });
          if (playSessionIdRef.current !== sessionAtToggle || currentTrackRef.current?.id !== track.id) return;
          if (st === 'playable') {
            verifiedYtPlayableIdsRef.current.add(cand);
            altVid = cand;
            break;
          }
          if (st === 'blocked') {
            blockedYtVideoIdsRef.current.add(cand);
            evictUnblockedAudioCache(track.title, track.artist, cand);
          } else if (!altVid) {
            altVid = cand;
          }
        }

        if (!altVid) {
          showNotification(
            language === 'vi'
              ? '🔍 Đang tìm video thay thế có thể mở...'
              : '🔍 Finding playable alternative video...'
          );

          const candidateVideos = lastSearchResultsRef.current
            .filter(r => r.source === 'youtube')
            .map(r => ({
              videoId: extractCleanYtId(r.url_or_id) || r.url_or_id,
              title: r.title,
              author: r.artist,
            }))
            .filter(
              i =>
                i.videoId &&
                i.videoId !== originalVid &&
                !blockedYtVideoIdsRef.current.has(i.videoId)
            );

          for (let attempt = 0; attempt < 3; attempt++) {
            const cand = await resolveUnblockedAudioVideoId(
              track.title,
              track.artist,
              originalVid || undefined,
              attempt === 0 ? candidateVideos : undefined,
              blockedYtVideoIdsRef.current
            );
            if (playSessionIdRef.current !== sessionAtToggle || currentTrackRef.current?.id !== track.id) return;
            if (!cand || cand === originalVid || blockedYtVideoIdsRef.current.has(cand)) break;

            const st = await probeYoutubeEmbedPlayable(cand, { ignoreHidden: true });
            if (playSessionIdRef.current !== sessionAtToggle || currentTrackRef.current?.id !== track.id) return;
            if (st === 'playable') {
              verifiedYtPlayableIdsRef.current.add(cand);
              altVid = cand;
              break;
            }
            if (st === 'blocked') {
              blockedYtVideoIdsRef.current.add(cand);
              evictUnblockedAudioCache(track.title, track.artist, cand);
            } else {
              altVid = cand;
              break;
            }
          }
        }
      } catch (err) {
        console.warn('[YT Stream Toggle] Error resolving alternative video:', err);
        altVid = null;
      } finally {
        ytVideoToggleResolvingRef.current = false;
      }

      if (playSessionIdRef.current !== sessionAtToggle || currentTrackRef.current?.id !== track.id) {
        return;
      }

      if (altVid && !blockedYtVideoIdsRef.current.has(altVid)) {
        resolvedAltYtVideoIdRef.current = altVid;
        setCachedUnblockedVideoId(track.title, track.artist, altVid);

        const liveSec = Math.max(0, onlineAudioRef.current?.currentTime || currentTimeRef.current || 0);
        pendingYtSeekRef.current = liveSec > 1 ? Math.floor(liveSec) : null;

        if (ytMusicFallbackActiveRef.current) {
          const handoffId = ++ytMvHandoffSessionRef.current;
          ytMvHandoffActiveRef.current = true;
          setIsYtMvBuffering(true);
          ytBufferingExtendedRef.current = false;
          loadOrMountYtChannel(altVid, curCh, 0, true, false);
          setShowYoutubeVideo(true);

          if (ytMvHandoffTimeoutRef.current) clearTimeout(ytMvHandoffTimeoutRef.current);
          const sessionAtMount = playSessionIdRef.current;
          ytMvHandoffTimeoutRef.current = setTimeout(() => {
            if (
              playSessionIdRef.current === sessionAtMount &&
              ytMvHandoffActiveRef.current &&
              ytMvHandoffSessionRef.current === handoffId
            ) {
              clearYtMvHandoff();
              unmountAllYtIframes();
            }
          }, 6000);
          return;
        }

        ytMusicFallbackTriedRef.current = false;
        ytHasStartedPlayingRef.current = false;
        ytBufferingExtendedRef.current = false;
        isPlayingRef.current = true;
        setIsPlaying(true);
        playStartTimestampRef.current = Date.now();
        loadOrMountYtChannel(altVid, curCh, toPerceptualPlayerPercent(volumeRef.current), true);
        setShowYoutubeVideo(true);

        if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
        const sessionAtMount = playSessionIdRef.current;
        ytUnavailableTimerRef.current = setTimeout(() => {
          if (
            playSessionIdRef.current === sessionAtMount &&
            !ytHasStartedPlayingRef.current &&
            currentTrackRef.current?.source === 'youtube' &&
            currentTrackRef.current?.id === track.id &&
            !ytMusicFallbackActiveRef.current
          ) {
            handleYouTubeBlockedOrStalledRef.current(currentTrackRef.current);
          }
        }, 4500);
        return;
      }

      if (ytMusicFallbackActiveRef.current) {
        showNotification(
          language === 'vi'
            ? '⚠️ Video gốc bị chặn nhúng và không tìm thấy video thay thế khả dụng — đang giữ nguyên âm thanh.'
            : '⚠️ Original video is embed-blocked and no playable alternative video was found — keeping audio playing.'
        );
      }
      return;
    }

    // 3. Normal unblocked original video not yet mounted
    if (originalVid) {
      setShowYoutubeVideo(true);
      loadOrMountYtChannel(originalVid, curCh, toPerceptualPlayerPercent(volumeRef.current));
    }
  };
  handleToggleYoutubeVideoRef.current = handleToggleYoutubeVideo;

  // ─── Core play function ──────────────────────────────────────────────────
  const playTrackInternal = async (rawTrack: Track, isBackOrForward = false, isCrossfade = false) => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      setCurrentTrack(rawTrack);
      currentTrackRef.current = rawTrack;
      setIsPlaying(true);
      isPlayingRef.current = true;
      commitDisplayTime(0, true);
      currentTimeRef.current = 0;
      spytifyConnect.sendCommand({ type: 'PLAY_TRACK', track: rawTrack });
      return;
    }
    const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    const myPlaySession = ++playSessionIdRef.current;
    clearYtMvHandoff();
    userInitiatedPauseRef.current = false;
    resolvedAltYtVideoIdRef.current = null;
    pendingYtSeekRef.current = null;
    ytVideoToggleResolvingRef.current = false;
    currentTimeRef.current = 0;
    commitDisplayTime(0, true);
    accumulatedTimeRef.current = 0;
    playStartTimestampRef.current = null;
    ytHasStartedPlayingRef.current = false;
    scHasStartedPlayingRef.current = false;
    ytExpectStartNearZeroRef.current = true;
    desktopSeekCooldownRef.current = { targetTime: 0, expiresAt: Date.now() + 2800 };

    // Unlock WebAudio synchronously inside user gesture on both Desktop and Web before any async await
    ensureAudioContextRunning();

    // Mobile / iOS WebKit: Prime audio elements synchronously during user gesture BEFORE any await
    if (isWebShim) {
      try {
        if (onlineAudio1Ref.current) {
          (onlineAudio1Ref.current as any).playsInline = true;
          if (!onlineAudio1Ref.current.src || onlineAudio1Ref.current.src.startsWith('data:audio/wav')) {
            if (!onlineAudio1Ref.current.src) {
              onlineAudio1Ref.current.src = createSilentKeepAliveWavUri();
            }
            onlineAudio1Ref.current.play().catch(() => {});
          }
        }
        if (onlineAudio2Ref.current) {
          (onlineAudio2Ref.current as any).playsInline = true;
          if (!onlineAudio2Ref.current.src) {
            onlineAudio2Ref.current.src = createSilentKeepAliveWavUri();
          }
        }
        if (bgKeepAliveAudioRef.current) {
          (bgKeepAliveAudioRef.current as any).playsInline = true;
          bgKeepAliveAudioRef.current.play().catch(() => {});
        }
      } catch {}
    } else if (isBackgroundPlayEnabledRef.current) {
      bgKeepAliveAudioRef.current?.play().catch(() => {});
    }

    // Desktop only: if this track was downloaded to local disk, switch to offline local track for instant Hi-Fi playback!
    let track = rawTrack;
    let resolvedOfflineBlobUrl: string | null = null;

    if (isWebShim) {
      const candidateIds: string[] = [];
      const addCandidate = (id?: string | null) => {
        if (id && !candidateIds.includes(id)) candidateIds.push(id);
      };
      if (rawTrack.path_or_url?.startsWith('indexeddb://')) {
        addCandidate(rawTrack.path_or_url.slice('indexeddb://'.length));
      }
      addCandidate(rawTrack.id);
      if (rawTrack.id && !rawTrack.id.startsWith('local_')) {
        addCandidate(`local_${rawTrack.id}`);
      } else if (rawTrack.id?.startsWith('local_')) {
        addCandidate(rawTrack.id.slice('local_'.length));
      }
      const normT = (rawTrack.title || '').trim().toLowerCase();
      const normA = (rawTrack.artist || '').trim().toLowerCase();
      const matchedLocalTrack = tracksRef.current.find(
        t =>
          t.source === 'local' &&
          (t.id === rawTrack.id ||
            t.id === `local_${rawTrack.id}` ||
            (normT &&
              t.title.trim().toLowerCase() === normT &&
              (!normA || t.artist.trim().toLowerCase() === normA)))
      );
      if (matchedLocalTrack) {
        if (matchedLocalTrack.path_or_url?.startsWith('indexeddb://')) {
          addCandidate(matchedLocalTrack.path_or_url.slice('indexeddb://'.length));
        }
        addCandidate(matchedLocalTrack.id);
      }

      for (const cid of candidateIds) {
        const blobUrl = await getOfflineAudioBlobUrl(cid);
        if (playSessionIdRef.current !== myPlaySession) return;
        if (blobUrl) {
          resolvedOfflineBlobUrl = blobUrl;
          break;
        }
      }

      if (resolvedOfflineBlobUrl) {
        track = {
          ...rawTrack,
          source: 'local',
          path_or_url: resolvedOfflineBlobUrl,
          cover_art: rawTrack.cover_art || matchedLocalTrack?.cover_art || null,
          is_downloaded: true,
        };
      }
    }

    if (!isWebShim && track.source !== 'local') {
      const localMatch = tracks.find(t => 
        t.source === 'local' && t.path_or_url && (
          t.id === rawTrack.id ||
          t.id === `local_${rawTrack.id}` ||
          (t.title && t.title.trim().toLowerCase() === rawTrack.title?.trim().toLowerCase() &&
           t.artist && t.artist.trim().toLowerCase() === rawTrack.artist?.trim().toLowerCase())
        )
      );
      if (localMatch) {
        track = {
          ...localMatch,
          cover_art: rawTrack.cover_art || localMatch.cover_art,
        };
      }
    }

    // Web PWA: không đọc được file ổ cứng local trong Album đồng bộ -> tự động chuyển sang phát trực tuyến online
    if (isWebShim && !resolvedOfflineBlobUrl) {
      const rawPath = (track.path_or_url || '').trim();
      const isValidDirectLocalStream =
        track.source === 'local' &&
        (rawPath.startsWith('blob:') ||
          (rawPath.startsWith('https://') && !rawPath.includes('googlevideo.com')));
      const isIndexedDbMissing = rawPath.startsWith('indexeddb://');
      const isMachineFilePath =
        !rawPath ||
        isIndexedDbMissing ||
        (!rawPath.startsWith('http://') &&
          !rawPath.startsWith('https://') &&
          !rawPath.startsWith('blob:') &&
          (/[a-zA-Z]:[\\/]/.test(rawPath) ||
            rawPath.startsWith('/') ||
            /\.(mp3|flac|wav|m4a|ogg|aac|opus|wma)$/i.test(rawPath)));

      if (lanStreamBaseUrlRef.current && isMachineFilePath && rawPath && !isIndexedDbMissing) {
        const lanStreamUrl = `${lanStreamBaseUrlRef.current}/local?path=${encodeURIComponent(rawPath)}`;
        track = {
          ...track,
          path_or_url: lanStreamUrl,
          source: 'local',
        };
      } else if (!isValidDirectLocalStream && (track.source === 'local' || isMachineFilePath)) {
        const idYtMatch = `${track.id} ${rawPath}`.match(/(?:youtube_|yt_)([A-Za-z0-9_-]{11})(?:$|[^A-Za-z0-9_-])/);
        const directYtId = /^[A-Za-z0-9_-]{11}$/.test(rawPath) ? rawPath : null;
        const extractedVid = idYtMatch?.[1] || directYtId;

        if (extractedVid) {
          track = {
            ...track,
            source: 'youtube',
            path_or_url: extractedVid,
            is_downloaded: false,
          };
        } else {
          const normTitle = (track.title || '').trim().toLowerCase();
          const normArtist = (track.artist || '').trim().toLowerCase();
          const cachedOnline = tracksRef.current.find(
            t =>
              t.source !== 'local' &&
              t.path_or_url &&
              (
                t.id === track.id.replace(/^local_/, '') ||
                (normTitle &&
                  t.title.trim().toLowerCase() === normTitle &&
                  (!normArtist || t.artist.trim().toLowerCase() === normArtist))
              )
          );

          if (cachedOnline) {
            track = {
              ...track,
              source: cachedOnline.source,
              path_or_url: cachedOnline.path_or_url,
              cover_art: track.cover_art || cachedOnline.cover_art,
              duration_secs: track.duration_secs || cachedOnline.duration_secs,
              is_downloaded: false,
            };
          } else {
            currentTrackRef.current = track;
            setCurrentTrack(track);
            showNotification(
              `☁️ ${language === 'vi' ? 'Đang phát trực tuyến:' : 'Streaming online:'} ${track.title}...`
            );
            try {
              const query = `${track.title || ''} ${track.artist || ''}`.trim();
              let results = await invoke<SearchResult[]>('search_online', { query, source: 'youtube' });
              if (!results || results.length === 0) {
                results = await invoke<SearchResult[]>('search_online', { query, source: 'all' });
              }
              if (playSessionIdRef.current !== myPlaySession || currentTrackRef.current?.id !== track.id) return;
              if (results && results.length > 0 && results[0].url_or_id) {
                const hit = results[0];
                track = {
                  ...track,
                  source: hit.source,
                  path_or_url: hit.url_or_id,
                  cover_art: track.cover_art || hit.thumbnail,
                  duration_secs: track.duration_secs || hit.duration_secs || 200,
                  is_downloaded: false,
                };
              } else {
                showNotification(
                  language === 'vi'
                    ? '⚠️ Bản Web chưa tìm thấy nguồn trực tuyến cho bài nhạc máy này.'
                    : '⚠️ Could not find an online stream for this local file on Web.'
                );
                return;
              }
            } catch {
              showNotification(
                language === 'vi'
                  ? '⚠️ Không thể phát trực tuyến bài hát này trên bản Web.'
                  : '⚠️ Unable to stream this track on Web.'
              );
              return;
            }
          }
        }
      }
    }

    // Record true previously playing track into playback history stack before switching
    if (!isBackOrForward && currentTrackRef.current && currentTrackRef.current.id !== track.id) {
      playbackHistoryStackRef.current.push(currentTrackRef.current);
      if (playbackHistoryStackRef.current.length > 50) {
        playbackHistoryStackRef.current.shift();
      }
      playbackForwardStackRef.current = [];
    }

    // Track position in active playlist and alternate 'mix' mode (Old Playlist Track <-> New Discovery Track)
    const activeQ = getEffectiveQueue();
    const qIdx = activeQ.findIndex(t => t.id === track.id);
    if (qIdx !== -1) {
      lastPlaylistIndexRef.current = qIdx;
      mixNextIsNewRef.current = true;
    } else {
      mixNextIsNewRef.current = false;
    }

    const previousTrack = currentTrackRef.current;
    const previousYtWasFallbackAudio = ytMusicFallbackActiveRef.current;
    const prevYtHadStarted = ytHasStartedPlayingRef.current;
    const prevActiveYtChannel = activeYtChannelRef.current;
    currentTrackRef.current = track;
    setCurrentTrack(track);
    currentTimeRef.current = 0;
    commitDisplayTime(0, true);
    ytMusicFallbackActiveRef.current = false;
    ytMusicFallbackTriedRef.current = false;
    ytRecoveringSessionRef.current = null;
    ytBufferingExtendedRef.current = false;
    triedYtVideoIdsRef.current = new Set();
    originalYtVideoIdRef.current = track.source === 'youtube' ? extractCleanYtId(track.path_or_url || track.id) : null;

    // Immediately broadcast track start and updated queue to remote clients
    if (isConnectHostActiveRef.current || spytifyConnect.getIsHostRunning()) {
      spytifyConnect.broadcastPlaybackState({
        currentTrack: track,
        isPlaying: true,
        currentTime: 0,
        duration: track.duration_secs || 0,
        volume: volumeRef.current,
        queue: getEffectiveQueue().slice(0, 50),
        lanStreamBaseUrl: lanStreamBaseUrlRef.current,
        activeDeviceId: 'desktop',
        activeDeviceName: 'Spytify Desktop',
        timestamp: Date.now(),
      }, true);
    }

    // Record into in-memory listened set immediately so candidate promotion never picks the currently playing track
    if (track.title) listenedHistoryTitlesRef.current.add(track.title.trim().toLowerCase());
    if (track.id) listenedHistoryTitlesRef.current.add(track.id.toLowerCase());
    if (track.path_or_url) listenedHistoryTitlesRef.current.add(track.path_or_url.toLowerCase());

    // Record online stream tracks strictly when playback starts so YouTube/SoundCloud/Audius tabs only show actually played songs
    if (isOnlineStreamSource(track.source)) {
      setPlayedOnlineTracks(prev => {
        const next = recordPlayedOnlineTrack(prev, track);
        playedOnlineTracksRef.current = next;
        savePlayedOnlineTracks(next);
        return next;
      });
    }

    // Record into persistent history for intelligent search suggestions
    try {
      const raw = localStorage.getItem('spytify_played_history');
      const hist: Array<{ title: string; artist: string }> = raw ? JSON.parse(raw) : [];
      const cleanTitle = (track.title || '').trim();
      const cleanArtist = (track.artist || '').trim();
      if (cleanTitle) {
        const filtered = hist.filter(h => h.title.toLowerCase() !== cleanTitle.toLowerCase());
        const updated = [{ title: cleanTitle, artist: cleanArtist }, ...filtered].slice(0, 30);
        localStorage.setItem('spytify_played_history', JSON.stringify(updated));
      }
    } catch {}

    // Check whether user is advancing to the preloaded song or picked a new song
    const trackTitleNorm = track.title.trim().toLowerCase();
    const isAdvancingToPreloaded = Boolean(
      preloadedNextTrackRef.current &&
      (preloadedNextTrackRef.current.id === track.id ||
       (track.path_or_url && preloadedNextTrackRef.current.path_or_url === track.path_or_url) ||
       preloadedNextTrackRef.current.title.trim().toLowerCase() === trackTitleNorm)
    );

    const isSameTrackRepeat = Boolean(previousTrack && previousTrack.id === track.id);
    let nextPreloaded: Track | null = null;
    if (isAdvancingToPreloaded && preloadedAlternativesRef.current.length > 0) {
      // Natural progression: promote next alternative to preloaded
      nextPreloaded = preloadedAlternativesRef.current[0];
      const remaining = preloadedAlternativesRef.current.slice(1);
      preloadedAlternativesRef.current = remaining;
      setPreloadedAlternatives(remaining);
    } else if (isSameTrackRepeat && preloadedNextTrackRef.current) {
      nextPreloaded = preloadedNextTrackRef.current;
    } else {
      // User clicked a new track / artist: wipe stale recommendations completely
      nextPreloaded = null;
      preloadedAlternativesRef.current = [];
      setPreloadedAlternatives([]);
    }
    preloadedNextTrackRef.current = nextPreloaded;
    setPreloadedNextTrack(nextPreloaded);

    const isLiveTrack = checkIsLiveTrack(track);
    const initialDur = isLiveTrack ? 0 : (track.duration_secs || 0);
    durationRef.current = initialDur;
    setDuration(initialDur);

    // Smart DJ always fetches high-relevance upcoming tracks for the current song
    if ((nextPreloaded && preloadedAlternativesRef.current.length >= 4) || (isSameTrackRepeat && nextPreloaded)) {
      setIsAiLoadingNext(false);
      if (isNextTrackPopupEnabledRef.current && !isTrayModeRef.current && !isSameTrackRepeat) {
        const immediateData = buildImmediatePopupData();
        if (immediateData) {
          setNextTrackPopup(immediateData);
        }
      }
    } else {
      setIsAiLoadingNext(true);
      if (isNextTrackPopupEnabledRef.current && !isTrayModeRef.current) {
        const immediateData = buildImmediatePopupData();
        if (immediateData) {
          setNextTrackPopup(immediateData);
        }
      }
      fetchUpcomingForTrack(track);
    }

    // Reset Wall-clock timer (starts once playback actually begins)
    accumulatedTimeRef.current = 0;
    playStartTimestampRef.current = null;

    // Record history to SQLite if logged in
    if (currentUserRef.current) {
      invoke('db_add_history', { userId: currentUserRef.current.id, track }).catch(console.error);
    }

    // Spotify-style crossfade support across all platforms
    const effectiveIsCrossfade = isCrossfade;

    // ──────────────────────────────────────────────────────────────────────────
    // CASE A: NORMAL PLAYBACK (No Crossfade — Direct Switch)
    // ──────────────────────────────────────────────────────────────────────────
    if (!effectiveIsCrossfade) {
      if (crossfadeTimerRef.current) {
        clearInterval(crossfadeTimerRef.current);
        crossfadeTimerRef.current = null;
      }
      crossfadeActiveRef.current = false;
      setIsCrossfading(false);
      isPlayingRef.current = true;
      setIsPlaying(true);
      // Immediately halt and zero HTML5 audio elements before any async teardown/resolve
      try {
        onlineAudio1Ref.current?.pause();
        if (onlineAudio1Ref.current) onlineAudio1Ref.current.currentTime = 0;
      } catch {}
      try {
        onlineAudio2Ref.current?.pause();
        if (onlineAudio2Ref.current) onlineAudio2Ref.current.currentTime = 0;
      } catch {}

      if (track.source === 'local') {
        if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
        clearYtLoadTimers();
        unmountAllYtIframes();
        sendScCmd('pause', undefined, 1);
        sendScCmd('pause', undefined, 2);
        setScTrackUrl1(null);
        setScTrackUrl2(null);

        activeAudioChannelRef.current = 1;
        onlineAudioRef.current = onlineAudio1Ref.current;
        onlineAudio2Ref.current?.pause();
        if (onlineAudio2Ref.current) onlineAudio2Ref.current.src = '';

        let playedViaBrowser = false;
        const localPathTrimmed = (track.path_or_url || '').trim();
        if (localPathTrimmed && onlineAudio1Ref.current) {
          try {
            try { await invoke('stop_track'); } catch {}
            ensureAudioContextRunning();
            const fileUrl = convertFileSrc(localPathTrimmed);
            if (isWebShim) {
              onlineAudio1Ref.current.removeAttribute('crossorigin');
            } else {
              onlineAudio1Ref.current.crossOrigin = 'anonymous';
            }
            onlineAudio1Ref.current.src = fileUrl;
            onlineAudio1Ref.current.volume = toPerceptualVolume(volumeRef.current);
            attachAudioElementToEqualizer(onlineAudio1Ref.current);
            applyPlaybackRateToAudio(onlineAudio1Ref.current);
            await onlineAudio1Ref.current.play();
            if (playSessionIdRef.current !== myPlaySession) {
              clearAudioElement(onlineAudio1Ref.current);
              return;
            }
            isPlayingRef.current = true;
            setIsPlaying(true);
            playedViaBrowser = true;
            showNotification(`▶ ${track.title} - ${track.artist}`);
          } catch (e) {
            try {
              onlineAudio1Ref.current.removeAttribute('crossorigin');
              const fileUrl = convertFileSrc(localPathTrimmed);
              onlineAudio1Ref.current.src = fileUrl;
              onlineAudio1Ref.current.volume = toPerceptualVolume(volumeRef.current);
              applyPlaybackRateToAudio(onlineAudio1Ref.current);
              await onlineAudio1Ref.current.play();
              if (playSessionIdRef.current !== myPlaySession) {
                clearAudioElement(onlineAudio1Ref.current);
                return;
              }
              isPlayingRef.current = true;
              setIsPlaying(true);
              playedViaBrowser = true;
              showNotification(`▶ ${track.title} - ${track.artist}`);
            } catch (e2) {
              console.warn('Browser convertFileSrc play failed, fallback to Rodio:', e2);
            }
          }
        }

        if (!playedViaBrowser) {
          let nativePlayed = false;
          if (localPathTrimmed) {
            try {
              clearAudioElement(onlineAudio1Ref.current);
              await invoke('play_track', { track });
              if (playSessionIdRef.current !== myPlaySession) {
                try { invoke('stop_track').catch(() => {}); } catch {}
                return;
              }
              try { await invoke('set_volume', { volume: toPerceptualVolume(volumeRef.current) }); } catch {}
              isPlayingRef.current = true;
              setIsPlaying(true);
              nativePlayed = true;
              showNotification(`▶ ${track.title} - ${track.artist}`);
            } catch (err) {
              console.error('Rodio play_track error:', err);
            }
          }
          if (!nativePlayed && playSessionIdRef.current === myPlaySession) {
            const switched = await fallbackMissingLocalTrackToOnline(track, myPlaySession);
            if (!switched && playSessionIdRef.current === myPlaySession) {
              isPlayingRef.current = false;
              setIsPlaying(false);
              showNotification(`${getTranslation(language, 'toast.playbackError')}: ${track.title}`);
            }
          }
        }

      } else if (track.source === 'youtube') {
        try { invoke('stop_track').catch(() => {}); } catch {}
        sendScCmd('pause', undefined, 1);
        sendScCmd('pause', undefined, 2);
        setScTrackUrl1(null);
        setScTrackUrl2(null);
        clearAudioElement(onlineAudio1Ref.current);
        clearAudioElement(onlineAudio2Ref.current);

        const rawVid = extractCleanYtId(track.path_or_url || track.id);
        const preferDirectYtAudio = isTauriApp && !isWebShim && !showYoutubeVideoRef.current && !isLiveTrack;
        const cachedUnblocked =
          rawVid && blockedYtVideoIdsRef.current.has(rawVid)
            ? getCachedUnblockedVideoId(track.title, track.artist, rawVid, blockedYtVideoIdsRef.current)
            : null;
        const cachedAudioEntry = rawVid ? preloadedYtStreamsRef.current.get(rawVid) : undefined;
        const isCachedAudioFresh = Boolean(
          cachedAudioEntry && (!cachedAudioEntry.cachedAt || Date.now() - cachedAudioEntry.cachedAt < 25 * 60_000)
        );
        let preloadedStream =
          preferDirectYtAudio && isCachedAudioFresh
            ? cachedAudioEntry
            : rawVid && blockedYtVideoIdsRef.current.has(rawVid) && !cachedUnblocked && isCachedAudioFresh
              ? cachedAudioEntry
              : undefined;

        if (!preloadedStream && preferDirectYtAudio && rawVid && onlineAudio1Ref.current) {
          const resolvedDirect = await resolveAndCacheYtAudioStream(rawVid, track.title, track.artist, 3500);
          if (playSessionIdRef.current !== myPlaySession) return;
          if (resolvedDirect) {
            preloadedStream = resolvedDirect;
          }
        }

        if (preloadedStream && onlineAudio1Ref.current) {
          activeAudioChannelRef.current = 1;
          onlineAudioRef.current = onlineAudio1Ref.current;
          unmountAllYtIframes();
          ytMusicFallbackActiveRef.current = true;
          ytMusicFallbackTriedRef.current = true;
          if (isWebShim) {
            onlineAudio1Ref.current.removeAttribute('crossorigin');
          } else {
            onlineAudio1Ref.current.crossOrigin = 'anonymous';
          }
          (onlineAudio1Ref.current as any).playsInline = true;
          onlineAudio1Ref.current.setAttribute('playsinline', 'true');
          onlineAudio1Ref.current.setAttribute('webkit-playsinline', 'true');
          onlineAudio1Ref.current.src = preloadedStream.streamUrl;
          onlineAudio1Ref.current.volume = toPerceptualVolume(volumeRef.current);
          attachAudioElementToEqualizer(onlineAudio1Ref.current);
          applyPlaybackRateToAudio(onlineAudio1Ref.current);
          if (preloadedStream.durationSecs > 0) {
            durationRef.current = preloadedStream.durationSecs;
            if (!isTrayModeRef.current) setDuration(preloadedStream.durationSecs);
          }
          try {
            await onlineAudio1Ref.current.play();
            if (playSessionIdRef.current !== myPlaySession) {
              clearAudioElement(onlineAudio1Ref.current);
              return;
            }
            ytHasStartedPlayingRef.current = true;
            isPlayingRef.current = true;
            setIsPlaying(true);
            playStartTimestampRef.current = Date.now();
            showNotification(`🎵 YouTube Music Hi-Fi: ${track.title}`);
            return;
          } catch {
            const altUrl =
              preloadedStream.directUrl && preloadedStream.directUrl !== preloadedStream.streamUrl
                ? preloadedStream.directUrl
                : preloadedStream.proxyUrl;
            if (altUrl && altUrl !== preloadedStream.streamUrl) {
              try {
                onlineAudio1Ref.current.src = altUrl;
                applyPlaybackRateToAudio(onlineAudio1Ref.current);
                await onlineAudio1Ref.current.play();
                if (playSessionIdRef.current !== myPlaySession) {
                  clearAudioElement(onlineAudio1Ref.current);
                  return;
                }
                ytHasStartedPlayingRef.current = true;
                isPlayingRef.current = true;
                setIsPlaying(true);
                playStartTimestampRef.current = Date.now();
                showNotification(`🎵 YouTube Music Hi-Fi: ${track.title}`);
                return;
              } catch {}
            }
            if (rawVid) preloadedYtStreamsRef.current.delete(rawVid);
            clearAudioElement(onlineAudio1Ref.current);
            ytMusicFallbackActiveRef.current = false;
            ytMusicFallbackTriedRef.current = false;
          }
        }

        const videoId = cachedUnblocked || rawVid;
        if (cachedUnblocked && cachedUnblocked !== rawVid) {
          resolvedAltYtVideoIdRef.current = cachedUnblocked;
        }
        if (videoId) triedYtVideoIdsRef.current.add(videoId);

        activeYtChannelRef.current = 1;
        setActiveYtChannel(1);
        sendYtCmd('pauseVideo', [], 2);
        sendYtCmd('stopVideo', [], 2);
        latestYtVideoId2Ref.current = null;
        setYtVideoId2(null);
        ytIframeSrc2Ref.current = null;
        setYtIframeSrc2(null);

        const curVol = volumeRef.current;
        ytHasStartedPlayingRef.current = false;
        isPlayingRef.current = true;
        setIsPlaying(true);
        const reusePrevStarted =
          previousTrack?.source === 'youtube' &&
          !previousYtWasFallbackAudio &&
          prevActiveYtChannel === 1 &&
          prevYtHadStarted;
        loadOrMountYtChannel(videoId, 1, toPerceptualPlayerPercent(curVol), false, reusePrevStarted);
        showNotification(`▶ YouTube Hi-Fi: ${track.title}`);

        if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
        ytUnavailableRetryTimerRef.current = setTimeout(() => {
          if (
            !ytHasStartedPlayingRef.current &&
            currentTrackRef.current?.source === 'youtube' &&
            currentTrackRef.current?.id === track.id &&
            isPlayingRef.current &&
            !ytMusicFallbackActiveRef.current
          ) {
            const target = ytIframe1Ref.current;
            if (target?.contentWindow) {
              target.contentWindow.postMessage(
                JSON.stringify({ event: 'listening', id: 1, channel: 'widget' }), '*'
              );
            }
            const vol = volumeRef.current;
            sendYtCmd(vol === 0 ? 'mute' : 'unMute', [], 1);
            sendYtCmd('setVolume', [toPerceptualPlayerPercent(vol)], 1);
            sendYtCmd('playVideo', [], 1);
          }
        }, 1000);

        const fallbackDelayMs = isWebShim ? 3800 : 3200;
        ytUnavailableTimerRef.current = setTimeout(() => {
          if (
            playSessionIdRef.current === myPlaySession &&
            !ytHasStartedPlayingRef.current &&
            currentTrackRef.current?.source === 'youtube' &&
            currentTrackRef.current?.id === track.id &&
            !ytMusicFallbackActiveRef.current
          ) {
            console.warn(`[YouTube Watchdog] Video has not started playing after ${fallbackDelayMs}ms. Triggering recovery...`);
            handleYouTubeBlockedOrStalled(currentTrackRef.current);
          }
        }, fallbackDelayMs);

      } else if (track.source === 'soundcloud') {
        if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
        clearYtLoadTimers();
        try { invoke('stop_track').catch(() => {}); } catch {}
        unmountAllYtIframes();
        clearAudioElement(onlineAudio1Ref.current);
        clearAudioElement(onlineAudio2Ref.current);

        let scUrl = track.path_or_url;
        if (!scUrl || !scUrl.startsWith('http')) {
          showNotification(`${getTranslation(language, 'toast.findingSource')} SoundCloud: ${track.title}...`);
          try {
            const res = await invoke<SearchResult[]>('search_online', { query: `${track.title} ${track.artist}`, source: 'soundcloud' });
            if (res && res.length > 0) {
              scUrl = res[0].url_or_id;
            }
          } catch {}
        }
        if (playSessionIdRef.current !== myPlaySession) return;
        if (scUrl) {
          scHasStartedPlayingRef.current = false;
          scLastSwitchAtRef.current = Date.now();
          activeScChannelRef.current = 1;
          sendScCmd('pause', undefined, 2);
          setScTrackUrl2(null);
          setScTrackUrl1(scUrl);
          sendScCmd('setVolume', toPerceptualPlayerPercent(volumeRef.current), 1);
          playStartTimestampRef.current = null;
          isPlayingRef.current = true;
          setIsPlaying(true);
          showNotification(`▶ SoundCloud: ${track.title}`);
        } else {
          isPlayingRef.current = false;
          setIsPlaying(false);
          showNotification(getTranslation(language, 'toast.sourceNotFound'));
        }

      } else if (track.source === 'audius' || track.source === 'catalog') {
        if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
        clearYtLoadTimers();
        try { invoke('stop_track').catch(() => {}); } catch {}
        unmountAllYtIframes();
        sendScCmd('pause', undefined, 1);
        sendScCmd('pause', undefined, 2);
        setScTrackUrl1(null);
        setScTrackUrl2(null);

        activeAudioChannelRef.current = 1;
        onlineAudioRef.current = onlineAudio1Ref.current;
        clearAudioElement(onlineAudio2Ref.current);

        audiusResolvingSessionRef.current = myPlaySession;
        try {
          let streamUrl = track.path_or_url;
          try {
            if (track.source === 'audius' && (!streamUrl.includes('/tracks/cidstream/') || streamUrl.includes('audius.co'))) {
              const resolved = await invoke<string>('resolve_audius_stream', { urlOrId: streamUrl });
              if (resolved) streamUrl = resolved;
            }
          } catch (e) {
            console.warn('Audius stream resolve error:', e);
          }

          if (playSessionIdRef.current !== myPlaySession) return;

          let playedViaBrowser = false;
          const targetVol = toPerceptualVolume(volumeRef.current);
          if (onlineAudio1Ref.current) {
            playedViaBrowser = await playAudiusInAudioElement(onlineAudio1Ref.current, streamUrl, targetVol);
            if (!playedViaBrowser && playSessionIdRef.current === myPlaySession) {
              try {
                const fallback = track.source === 'catalog'
                ? null
                : await invoke<string>('resolve_audius_stream', { urlOrId: track.path_or_url });
                if (fallback) {
                  streamUrl = fallback;
                  playedViaBrowser = await playAudiusInAudioElement(onlineAudio1Ref.current, fallback, targetVol);
                }
              } catch {}
            }
            if (playedViaBrowser && playSessionIdRef.current === myPlaySession) {
              playStartTimestampRef.current = Date.now();
              isPlayingRef.current = true;
              setIsPlaying(true);
              showNotification(
                track.source === 'catalog'
                  ? `▶ Spytify Catalog (R2): ${track.title}`
                  : `▶ Audius Hi-Fi 320K: ${track.title}`
              );
            }
          }

          if (playSessionIdRef.current !== myPlaySession) return;

          if (!playedViaBrowser && !isWebShim) {
            try {
              clearAudioElement(onlineAudio1Ref.current);
              await invoke('play_track_verified', { track: { ...track, path_or_url: streamUrl } });
              if (playSessionIdRef.current !== myPlaySession) {
                try { invoke('stop_track').catch(() => {}); } catch {}
                return;
              }
              try { await invoke('set_volume', { volume: toPerceptualVolume(volumeRef.current) }); } catch {}
              playStartTimestampRef.current = Date.now();
              isPlayingRef.current = true;
              setIsPlaying(true);
              playedViaBrowser = true;
              showNotification(`▶ Audius Native 320K: ${track.title}`);
            } catch (rustErr) {
              console.error('Rust native Audius play error:', rustErr);
            }
          }

          if (playSessionIdRef.current !== myPlaySession) return;

          if (!playedViaBrowser) {
            const switched = track.source === 'catalog' ? false : await fallbackAudiusToYoutube(track, myPlaySession);
            if (!switched && playSessionIdRef.current === myPlaySession) {
              isPlayingRef.current = false;
              setIsPlaying(false);
              showNotification(getTranslation(language, 'toast.audiusError'));
            }
          }
        } finally {
          if (audiusResolvingSessionRef.current === myPlaySession) {
            audiusResolvingSessionRef.current = null;
          }
        }
      }
      return;
    }

    // ──────────────────────────────────────────────────────────────────────────
    // CASE B: SPOTIFY-STYLE EQUAL-POWER CROSSFADE OVERLAP
    // ──────────────────────────────────────────────────────────────────────────
    const outSource = previousTrack?.source || 'local';
    const outAudioChannel = activeAudioChannelRef.current;
    const outAudio = outAudioChannel === 1 ? onlineAudio1Ref.current : onlineAudio2Ref.current;
    const outYtChannel = activeYtChannelRef.current;
    const outScChannel = activeScChannelRef.current;
    const outSc = outSource === 'soundcloud';

    const isMobileWeb = typeof window !== 'undefined' && (
      Boolean((window as any).__TAURI_WEB_SHIM__) ||
      window.innerWidth < 768 ||
      /iPhone|iPad|iPod|Android/i.test(navigator.userAgent)
    );

    // Pick alternate incoming channels
    const inAudioChannel: 1 | 2 = outAudioChannel === 1 ? 2 : 1;
    const inAudio = inAudioChannel === 1 ? onlineAudio1Ref.current : onlineAudio2Ref.current;
    // On mobile web, browsers (WebKit / Chrome Mobile) enforce a single-audio-element gesture policy.
    // Switching to an unactivated secondary iframe causes Safari to mute it. Keep the same channel on mobile web.
    const inYtChannel: 1 | 2 = (isMobileWeb && outSource === 'youtube') ? outYtChannel : (outYtChannel === 1 ? 2 : 1);
    const inScChannel: 1 | 2 = outScChannel === 1 ? 2 : 1;

    // Toast notification for Spotify Crossfade
    showNotification(`${getTranslation(language, 'settings.crossfadingToast', { seconds: crossfadeDurationRef.current })}: ${track.title} - ${track.artist}`);

    let inYtUsesDirectStream = false;

    // Start incoming track with volume = 0
    if (track.source === 'local') {
      activeAudioChannelRef.current = inAudioChannel;
      onlineAudioRef.current = inAudio;
      let cfLocalStarted = false;
      const cfLocalPath = (track.path_or_url || '').trim();
      if (cfLocalPath && inAudio) {
        try {
          const fileUrl = convertFileSrc(cfLocalPath);
          if (isWebShim) inAudio.removeAttribute('crossorigin');
          else inAudio.crossOrigin = 'anonymous';
          inAudio.src = fileUrl;
          inAudio.currentTime = 0;
          inAudio.volume = 0;
          attachAudioElementToEqualizer(inAudio);
          applyPlaybackRateToAudio(inAudio);
          await inAudio.play();
          if (playSessionIdRef.current !== myPlaySession) {
            clearAudioElement(inAudio);
            return;
          }
          isPlayingRef.current = true;
          setIsPlaying(true);
          cfLocalStarted = true;
        } catch (e) {
          console.warn('Crossfade local play error:', e);
        }
      }
      if (!cfLocalStarted && playSessionIdRef.current === myPlaySession) {
        const switched = await fallbackMissingLocalTrackToOnline(track, myPlaySession);
        if (switched) return;
      }

    } else if (track.source === 'youtube') {
      const rawVid = extractCleanYtId(track.path_or_url || track.id);
      const preferDirectYtAudio = isTauriApp && !isWebShim && !showYoutubeVideoRef.current && !isLiveTrack;
      const cachedUnblocked =
        rawVid && blockedYtVideoIdsRef.current.has(rawVid)
          ? getCachedUnblockedVideoId(track.title, track.artist, rawVid, blockedYtVideoIdsRef.current)
          : null;
      const sameTrackFallbackStream =
        previousTrack?.id === track.id &&
        previousYtWasFallbackAudio &&
        outAudio?.src &&
        !outAudio.src.startsWith('data:') &&
        inAudio
          ? {
              streamUrl: outAudio.src,
              proxyUrl: outAudio.src,
              directUrl: outAudio.src,
              durationSecs: durationRef.current || track.duration_secs || 0,
            }
          : undefined;
      const cachedAudioEntry = rawVid ? preloadedYtStreamsRef.current.get(rawVid) : undefined;
      const isCachedAudioFresh = Boolean(
        cachedAudioEntry && (!cachedAudioEntry.cachedAt || Date.now() - cachedAudioEntry.cachedAt < 25 * 60_000)
      );
      let preloadedStream =
        preferDirectYtAudio
          ? ((isCachedAudioFresh ? cachedAudioEntry : undefined) || sameTrackFallbackStream)
          : rawVid && blockedYtVideoIdsRef.current.has(rawVid) && !cachedUnblocked && isCachedAudioFresh
            ? (cachedAudioEntry || sameTrackFallbackStream)
            : sameTrackFallbackStream;

      if (!preloadedStream && preferDirectYtAudio && rawVid && inAudio) {
        const resolvedDirect = await resolveAndCacheYtAudioStream(rawVid, track.title, track.artist, 2500);
        if (playSessionIdRef.current !== myPlaySession) return;
        if (resolvedDirect) {
          preloadedStream = resolvedDirect;
        }
      }

      if (preloadedStream && inAudio) {
        inYtUsesDirectStream = true;
        ytMusicFallbackActiveRef.current = true;
        ytMusicFallbackTriedRef.current = true;
        activeAudioChannelRef.current = inAudioChannel;
        onlineAudioRef.current = inAudio;
        setShowYoutubeVideo(false);
        if (isWebShim) {
          inAudio.removeAttribute('crossorigin');
        } else {
          inAudio.crossOrigin = 'anonymous';
        }
        (inAudio as any).playsInline = true;
        inAudio.setAttribute('playsinline', 'true');
        inAudio.setAttribute('webkit-playsinline', 'true');
        inAudio.src = preloadedStream.streamUrl;
        inAudio.volume = 0;
        attachAudioElementToEqualizer(inAudio);
        applyPlaybackRateToAudio(inAudio);
        if (preloadedStream.durationSecs > 0) {
          durationRef.current = preloadedStream.durationSecs;
          if (!isTrayModeRef.current) setDuration(preloadedStream.durationSecs);
        }
        try {
          await inAudio.play();
          if (playSessionIdRef.current !== myPlaySession) {
            clearAudioElement(inAudio);
            return;
          }
          ytHasStartedPlayingRef.current = true;
          isPlayingRef.current = true;
          setIsPlaying(true);
          playStartTimestampRef.current = Date.now();
        } catch {
          const altUrl =
            preloadedStream.directUrl && preloadedStream.directUrl !== preloadedStream.streamUrl
              ? preloadedStream.directUrl
              : preloadedStream.proxyUrl;
          if (altUrl && altUrl !== preloadedStream.streamUrl) {
            try {
              inAudio.src = altUrl;
              applyPlaybackRateToAudio(inAudio);
              await inAudio.play();
              if (playSessionIdRef.current !== myPlaySession) {
                clearAudioElement(inAudio);
                return;
              }
              ytHasStartedPlayingRef.current = true;
              isPlayingRef.current = true;
              setIsPlaying(true);
              playStartTimestampRef.current = Date.now();
            } catch {
              if (rawVid) preloadedYtStreamsRef.current.delete(rawVid);
              clearAudioElement(inAudio);
              inYtUsesDirectStream = false;
              ytMusicFallbackActiveRef.current = false;
              ytMusicFallbackTriedRef.current = false;
            }
          } else {
            if (rawVid) preloadedYtStreamsRef.current.delete(rawVid);
            clearAudioElement(inAudio);
            inYtUsesDirectStream = false;
            ytMusicFallbackActiveRef.current = false;
            ytMusicFallbackTriedRef.current = false;
          }
        }
      }

      if (!inYtUsesDirectStream) {
        activeYtChannelRef.current = inYtChannel;
        setActiveYtChannel(inYtChannel);
        const videoId = cachedUnblocked || rawVid;
        if (cachedUnblocked && cachedUnblocked !== rawVid) {
          resolvedAltYtVideoIdRef.current = cachedUnblocked;
        }
        if (videoId) triedYtVideoIdsRef.current.add(videoId);
        ytHasStartedPlayingRef.current = false;
        isPlayingRef.current = true;
        setIsPlaying(true);
        const initialVolPct = (isMobileWeb && outYtChannel === inYtChannel) ? toPerceptualPlayerPercent(volumeRef.current) : 0;
        const reusePrevStarted =
          inYtChannel === outYtChannel &&
          !previousYtWasFallbackAudio &&
          prevYtHadStarted;
        loadOrMountYtChannel(videoId, inYtChannel, initialVolPct, false, reusePrevStarted);

        if (ytUnavailableTimerRef.current) clearTimeout(ytUnavailableTimerRef.current);
        ytUnavailableTimerRef.current = setTimeout(() => {
          if (
            playSessionIdRef.current === myPlaySession &&
            !ytHasStartedPlayingRef.current &&
            currentTrackRef.current?.source === 'youtube' &&
            currentTrackRef.current?.id === track.id &&
            !ytMusicFallbackActiveRef.current
          ) {
            console.warn('[YouTube Crossfade Watchdog] Video has not started playing after 3.8s. Triggering recovery...');
            handleYouTubeBlockedOrStalled(currentTrackRef.current);
          }
        }, 3800);
      }

    } else if (track.source === 'audius' || track.source === 'catalog') {
      activeAudioChannelRef.current = inAudioChannel;
      onlineAudioRef.current = inAudio;
      audiusResolvingSessionRef.current = myPlaySession;
      let started = false;
      try {
        let streamUrl = track.path_or_url;
        try {
          if (track.source === 'audius' && (!streamUrl.includes('/tracks/cidstream/') || streamUrl.includes('audius.co'))) {
            const resolved = await invoke<string>('resolve_audius_stream', { urlOrId: streamUrl });
            if (resolved) streamUrl = resolved;
          }
        } catch (e) {
          console.warn('Audius stream resolve error:', e);
        }
        if (playSessionIdRef.current !== myPlaySession) return;
        if (inAudio) {
          started = await playAudiusInAudioElement(inAudio, streamUrl, 0);
          if (!started && playSessionIdRef.current === myPlaySession) {
            try {
              const fallback = track.source === 'catalog'
                ? null
                : await invoke<string>('resolve_audius_stream', { urlOrId: track.path_or_url });
              if (fallback) {
                streamUrl = fallback;
                started = await playAudiusInAudioElement(inAudio, fallback, 0);
              }
            } catch {}
          }
        }
        if (playSessionIdRef.current !== myPlaySession) return;
        if (!started && !isWebShim) {
          try {
            clearAudioElement(inAudio ?? null);
            await invoke('play_track_verified', { track: { ...track, path_or_url: streamUrl } });
            if (playSessionIdRef.current !== myPlaySession) {
              try { invoke('stop_track').catch(() => {}); } catch {}
              return;
            }
            try { await invoke('set_volume', { volume: toPerceptualVolume(volumeRef.current) }); } catch {}
            started = true;
          } catch (rustErr) {
            console.error('Rust native Audius crossfade error:', rustErr);
          }
        }
        if (playSessionIdRef.current !== myPlaySession) return;
        if (started) {
          playStartTimestampRef.current = Date.now();
          isPlayingRef.current = true;
          setIsPlaying(true);
        } else {
          const switched = track.source === 'catalog' ? false : await fallbackAudiusToYoutube(track, myPlaySession);
          if (switched) return;
          if (playSessionIdRef.current === myPlaySession) {
            showNotification(getTranslation(language, 'toast.audiusError'));
          }
        }
      } finally {
        if (audiusResolvingSessionRef.current === myPlaySession) {
          audiusResolvingSessionRef.current = null;
        }
      }

    } else if (track.source === 'soundcloud') {
      activeScChannelRef.current = inScChannel;
      scLastSwitchAtRef.current = Date.now();
      scHasStartedPlayingRef.current = false;
      let scUrl = track.path_or_url;
      if (scUrl) {
        if (inScChannel === 1) {
          setScTrackUrl1(scUrl);
        } else {
          setScTrackUrl2(scUrl);
        }
        sendScCmd('setVolume', 0, inScChannel);
        playStartTimestampRef.current = Date.now();
        isPlayingRef.current = true;
        setIsPlaying(true);
      }
    }

    // Launch Equal-Power Crossfade Fader Loop (50ms interval)
    if (playSessionIdRef.current !== myPlaySession) return;
    const remainingHint = crossfadeRemainingSecsRef.current;
    crossfadeRemainingSecsRef.current = null;
    const clampedCfSecs = remainingHint !== null
      ? Math.min(crossfadeDurationRef.current, Math.max(1.5, remainingHint))
      : crossfadeDurationRef.current;
    const durationMs = (isMobileWeb && outYtChannel === inYtChannel && !inYtUsesDirectStream && !previousYtWasFallbackAudio)
      ? 1200
      : Math.max(1000, clampedCfSecs * 1000);
    const startTime = Date.now();
    setIsCrossfading(true);
    crossfadeActiveRef.current = true;

    const outUsesAudio = outSource === 'local' || outSource === 'audius' || outSource === 'catalog' || (outSource === 'youtube' && previousYtWasFallbackAudio);

    if (crossfadeTimerRef.current) clearInterval(crossfadeTimerRef.current);
    crossfadeTimerRef.current = setInterval(() => {
      if (playSessionIdRef.current !== myPlaySession) {
        if (crossfadeTimerRef.current) {
          clearInterval(crossfadeTimerRef.current);
          crossfadeTimerRef.current = null;
        }
        crossfadeActiveRef.current = false;
        setIsCrossfading(false);
        return;
      }
      const elapsed = Date.now() - startTime;
      const progress = Math.min(1, elapsed / durationMs);
      const baseUiVol = volumeRef.current;
      const baseGain = toPerceptualVolume(baseUiVol);
      const basePct = toPerceptualPlayerPercent(baseUiVol);

      // Equal-power crossfade curve scaled by perceptual user volume
      const cosFactor = Math.cos(progress * 0.5 * Math.PI);
      const sinFactor = Math.sin(progress * 0.5 * Math.PI);
      const outGain = Math.max(0, Math.min(1, cosFactor * baseGain));
      const inGain = Math.max(0, Math.min(1, sinFactor * baseGain));
      const outPct = Math.max(0, Math.min(100, Math.round(cosFactor * basePct)));
      const inPct = Math.max(0, Math.min(100, Math.round(sinFactor * basePct)));

      const inUsesAudio =
        track.source === 'local' ||
        track.source === 'audius' ||
        track.source === 'catalog' ||
        (track.source === 'youtube' && (inYtUsesDirectStream || ytMusicFallbackActiveRef.current));
      const activeInAudio = track.source === 'youtube' ? (onlineAudioRef.current || inAudio) : inAudio;

      // Fade out outgoing channel
      if (outUsesAudio) {
        if (outAudio && !(inUsesAudio && outAudio === activeInAudio)) {
          outAudio.volume = outGain;
        }
      } else if (outSource === 'youtube') {
        if (inUsesAudio || track.source !== 'youtube' || outYtChannel !== inYtChannel) {
          sendYtCmd('setVolume', [outPct], outYtChannel);
        }
      } else if (outSc) {
        if (track.source !== 'soundcloud' || outScChannel !== inScChannel) {
          sendScCmd('setVolume', outPct, outScChannel);
        }
      }

      // Fade in incoming channel
      if (inUsesAudio) {
        if (activeInAudio) activeInAudio.volume = inGain;
      } else if (track.source === 'youtube') {
        if (baseUiVol > 0) {
          sendYtCmd('unMute', [], inYtChannel);
        }
        sendYtCmd('setVolume', [inPct], inYtChannel);
      } else if (track.source === 'soundcloud') {
        sendScCmd('setVolume', inPct, inScChannel);
      }

      if (progress >= 1) {
        if (crossfadeTimerRef.current) {
          clearInterval(crossfadeTimerRef.current);
          crossfadeTimerRef.current = null;
        }
        crossfadeActiveRef.current = false;
        setIsCrossfading(false);

        // Stop and clean up outgoing channel completely (only if distinct from incoming)
        if (outUsesAudio) {
          if (outAudio && !(inUsesAudio && outAudio === activeInAudio)) {
            clearAudioElement(outAudio);
          }
          if (outSource === 'local' && (!outAudio || !outAudio.src)) {
            try { invoke('stop_track').catch(() => {}); } catch {}
          }
        } else if (outSource === 'youtube') {
          if (inUsesAudio) {
            unmountAllYtIframes();
          } else if (track.source !== 'youtube' || outYtChannel !== inYtChannel) {
            sendYtCmd('pauseVideo', [], outYtChannel);
            sendYtCmd('stopVideo', [], outYtChannel);
            if (outYtChannel === 1) {
              latestYtVideoId1Ref.current = null;
              setYtVideoId1(null);
              ytIframeSrc1Ref.current = null;
              setYtIframeSrc1(null);
            } else {
              latestYtVideoId2Ref.current = null;
              setYtVideoId2(null);
              ytIframeSrc2Ref.current = null;
              setYtIframeSrc2(null);
            }
          }
        } else if (outSc) {
          if (track.source !== 'soundcloud' || outScChannel !== inScChannel) {
            sendScCmd('pause', undefined, outScChannel);
            if (outScChannel === 1) setScTrackUrl1(null);
            else setScTrackUrl2(null);
          }
        }

        // Finalize incoming volume to set volume (use current volumeRef in case user moved slider during crossfade)
        const finalUiVol = volumeRef.current;
        const finalGain = toPerceptualVolume(finalUiVol);
        const finalPct = toPerceptualPlayerPercent(finalUiVol);
        if (inUsesAudio) {
          if (activeInAudio) activeInAudio.volume = finalGain;
        } else if (track.source === 'youtube') {
          if (finalUiVol > 0) {
            sendYtCmd('unMute', [], inYtChannel);
          }
          sendYtCmd('setVolume', [finalPct], inYtChannel);
        } else if (track.source === 'soundcloud') {
          sendScCmd('setVolume', finalPct, inScChannel);
        }
      }
    }, 50);
  };

  const playTrackInternalRef = useRef(playTrackInternal);
  playTrackInternalRef.current = playTrackInternal;

  const handlePlayTrack = (track: Track, customQueue?: Track[], customContextLabel?: string) => {
    // Nếu bài hát này đang phát, giữ phát liên tục (không reload giật lag hay bắt đầu lại từ 0:00)
    if (currentTrackRef.current?.id === track.id && isPlayingRef.current) {
      if (customQueue && customQueue.length > 0) {
        activeQueueRef.current = customQueue;
        setActiveQueue(customQueue);
        activeQueueContextRef.current = 'albums';
        setActiveQueueContext('albums');
        setCustomQueueTitle(customContextLabel || null);
        lockedPlaylistNextRef.current = { forTrackId: null, isShuffle: false, ctx: '', track: null };
      }
      return;
    }
    // Nếu là bài hiện tại nhưng đang tạm dừng, tiếp tục phát tức thì
    if (currentTrackRef.current?.id === track.id && !isPlayingRef.current) {
      handleTogglePlay();
      return;
    }

    if (customQueue && customQueue.length > 0) {
      activeQueueRef.current = customQueue;
      setActiveQueue(customQueue);
      activeQueueContextRef.current = 'albums';
      setActiveQueueContext('albums');
      setCustomQueueTitle(customContextLabel || null);
      lockedPlaylistNextRef.current = { forTrackId: null, isShuffle: false, ctx: '', track: null };
    } else {
      setCustomQueueTitle(null);
      activeQueueContextRef.current = currentView;
      setActiveQueueContext(currentView);
      activeQueueRef.current = displayedTracksRef.current;
      setActiveQueue(displayedTracksRef.current);
    }
    playTrackInternal(track);
  };

  const handleTogglePlay = async () => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      const nextPlay = !isPlayingRef.current;
      setIsPlaying(nextPlay);
      isPlayingRef.current = nextPlay;
      spytifyConnect.sendCommand({ type: nextPlay ? 'PLAY' : 'PAUSE' });
      return;
    }
    const track = currentTrackRef.current;
    if (!track) return;

    if (isPlayingRef.current) {
      // Transitioning to PAUSE
      userInitiatedPauseRef.current = true;
      bgKeepAliveAudioRef.current?.pause();
      if (crossfadeTimerRef.current) {
        clearInterval(crossfadeTimerRef.current);
        crossfadeTimerRef.current = null;
      }
      crossfadeActiveRef.current = false;
      setIsCrossfading(false);
      if (playStartTimestampRef.current) {
        accumulatedTimeRef.current += (Date.now() - playStartTimestampRef.current) / 1000;
        playStartTimestampRef.current = null;
      }
      isPlayingRef.current = false;
      setIsPlaying(false);

      onlineAudio1Ref.current?.pause();
      onlineAudio2Ref.current?.pause();
      sendYtCmd('pauseVideo', [], 1);
      sendYtCmd('pauseVideo', [], 2);
      sendScCmd('pause', undefined, 1);
      sendScCmd('pause', undefined, 2);
      try { await invoke('pause_track'); } catch {}

    } else {
      // Transitioning to PLAY
      userInitiatedPauseRef.current = false;
      ensureAudioContextRunning();
      if (isBackgroundPlayEnabledRef.current) {
        bgKeepAliveAudioRef.current?.play().catch(() => {});
      }
      playStartTimestampRef.current = Date.now();
      isPlayingRef.current = true;
      setIsPlaying(true);

      const inactiveAudio = activeAudioChannelRef.current === 1 ? onlineAudio2Ref.current : onlineAudio1Ref.current;
      const inactiveYtCh: 1 | 2 = activeYtChannelRef.current === 1 ? 2 : 1;
      const inactiveScCh: 1 | 2 = activeScChannelRef.current === 1 ? 2 : 1;

      if (track.source === 'local') {
        sendYtCmd('pauseVideo', [], 1);
        sendYtCmd('pauseVideo', [], 2);
        sendScCmd('pause', undefined, 1);
        sendScCmd('pause', undefined, 2);
        inactiveAudio?.pause();
        if (onlineAudioRef.current && onlineAudioRef.current.src && onlineAudioRef.current.src.length > 0 && !onlineAudioRef.current.src.startsWith('data:audio/wav')) {
          try { await invoke('pause_track'); } catch {}
          onlineAudioRef.current.play().catch(console.error);
        } else {
          onlineAudioRef.current?.pause();
          try { await invoke('resume_track'); } catch {}
        }
      } else if (track.source === 'youtube') {
        sendScCmd('pause', undefined, 1);
        sendScCmd('pause', undefined, 2);
        try { await invoke('pause_track'); } catch {}
        if (ytMusicFallbackActiveRef.current && onlineAudioRef.current?.src && !onlineAudioRef.current.src.startsWith('data:audio/wav')) {
          inactiveAudio?.pause();
          sendYtCmd('pauseVideo', [], 1);
          sendYtCmd('pauseVideo', [], 2);
          onlineAudioRef.current.play().catch(console.error);
        } else {
          onlineAudio1Ref.current?.pause();
          onlineAudio2Ref.current?.pause();
          sendYtCmd('pauseVideo', [], inactiveYtCh);
          sendYtCmd('playVideo');
        }
      } else if (track.source === 'soundcloud') {
        sendYtCmd('pauseVideo', [], 1);
        sendYtCmd('pauseVideo', [], 2);
        onlineAudio1Ref.current?.pause();
        onlineAudio2Ref.current?.pause();
        try { await invoke('pause_track'); } catch {}
        sendScCmd('pause', undefined, inactiveScCh);
        sendScCmd('play');
      } else {
        sendYtCmd('pauseVideo', [], 1);
        sendYtCmd('pauseVideo', [], 2);
        sendScCmd('pause', undefined, 1);
        sendScCmd('pause', undefined, 2);
        try { await invoke('pause_track'); } catch {}
        inactiveAudio?.pause();
        onlineAudioRef.current?.play().catch(console.error);
      }
    }

    // Immediately force broadcast play/pause state change to mobile
    if (isConnectHostActiveRef.current || spytifyConnect.getIsHostRunning()) {
      spytifyConnect.broadcastPlaybackState({
        currentTrack: currentTrackRef.current,
        isPlaying: isPlayingRef.current,
        currentTime: currentTimeRef.current || 0,
        duration: durationRef.current || (currentTrackRef.current?.duration_secs || 0),
        volume: volumeRef.current,
        lanStreamBaseUrl: lanStreamBaseUrlRef.current,
        activeDeviceId: 'desktop',
        activeDeviceName: 'Spytify Desktop',
        timestamp: Date.now(),
      }, true);
    }
  };

  const handlePauseTrack = () => {
    if (isPlayingRef.current) {
      handleTogglePlay();
    }
  };

  const handleTogglePlayRef = useRef(handleTogglePlay);
  handleTogglePlayRef.current = handleTogglePlay;
  const handleUserPrevRef = useRef<() => void>(() => {});

  // ─── SYSTEM TRAY & RAM OPTIMIZER (MỤC 3: GIẢI PHÓNG BỘ NHỚ KHI ẨN / THU NHỎ <= 150MB) ───
  useEffect(() => {
    let unlistenPlay: (() => void) | undefined;
    let unlistenPrev: (() => void) | undefined;
    let unlistenNext: (() => void) | undefined;
    let unlistenState: (() => void) | undefined;

    const enterTrayLowMemoryMode = () => {
      isTrayModeRef.current = true;
      setIsTrayMode(true);
      livekitSetRemoteVideoReceivingEnabled(false);
      document.documentElement.classList.add('app-minimized');
      invoke('trim_memory').catch(() => {});
    };

    const exitTrayLowMemoryMode = () => {
      isTrayModeRef.current = false;
      setIsTrayMode(false);
      livekitSetRemoteVideoReceivingEnabled(true);
      document.documentElement.classList.remove('app-minimized');
      syncPlaybackStateNow();
    };

    // Lắng nghe sự kiện từ menu System Tray
    listen('tray-toggle-play', () => {
      handleTogglePlayRef.current();
    }).then(fn => { unlistenPlay = fn; });

    listen('tray-prev-track', () => {
      handleUserPrevRef.current();
    }).then(fn => { unlistenPrev = fn; });

    listen('tray-next-track', () => {
      handleNextRef.current(true);
    }).then(fn => { unlistenNext = fn; });

    // Đồng bộ chế độ hiệu năng 3 mức (high / medium / low) ngay khi khởi động
    setPerformanceMode(getPerformanceMode());

    // Lắng nghe trạng thái cửa sổ từ Tauri backend (minimized / hidden / normal)
    listen<string>('app-window-state', (event) => {
      if (event.payload === 'hidden' || event.payload === 'minimized') {
        enterTrayLowMemoryMode();
      } else {
        exitTrayLowMemoryMode();
      }
    }).then(fn => { unlistenState = fn; });

    return () => {
      if (unlistenPlay) unlistenPlay();
      if (unlistenPrev) unlistenPrev();
      if (unlistenNext) unlistenNext();
      if (unlistenState) unlistenState();
      document.documentElement.classList.remove('app-minimized');
    };
  }, [syncPlaybackStateNow]);

  // ─── DYNAMIC SYSTEM TRAY TOOLTIP & DISCORD RICH PRESENCE ───
  useEffect(() => {
    if (!isTauriApp) return;
    const tooltip = currentTrack
      ? `${isPlaying ? '▶' : '⏸'} ${currentTrack.title} — ${currentTrack.artist} | Spytify`
      : 'Spytify - Spy Music';
    invoke('set_tray_tooltip', { tooltip }).catch(() => {});
  }, [isTauriApp, currentTrack?.id, currentTrack?.title, currentTrack?.artist, isPlaying]);

  useEffect(() => {
    if (!isTauriApp) return;
    const rpcOptions = {
      roomId: listenRoomIdRef.current,
      hostName: currentUser?.display_name || currentUser?.username || 'Spytify',
    };
    syncDiscordRpcPresence(currentTrack, isPlaying, currentTimeRef.current, rpcOptions).catch(() => {});
    const onRpcSettingChanged = () => {
      syncDiscordRpcPresence(currentTrackRef.current, isPlayingRef.current, currentTimeRef.current, {
        roomId: listenRoomIdRef.current,
        hostName: currentUser?.display_name || currentUser?.username || 'Spytify',
      }).catch(() => {});
    };
    window.addEventListener('spytify:discord-rpc-changed', onRpcSettingChanged);
    return () => {
      window.removeEventListener('spytify:discord-rpc-changed', onRpcSettingChanged);
    };
  }, [isTauriApp, currentTrack?.id, currentTrack?.title, currentTrack?.artist, isPlaying, currentUser?.display_name, currentUser?.username]);

  useEffect(() => {
    if (!isTauriApp) return;
    return () => {
      clearDiscordRpcPresence().catch(() => {});
    };
  }, [isTauriApp]);

  const handleSeek = async (secs: number) => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      const now = Date.now();
      mobileSeekTargetRef.current = secs;
      remoteSeekTimestampRef.current = now;
      remoteSeekCooldownRef.current = now + 2000;
      commitDisplayTime(secs, true);
      currentTimeRef.current = secs;
      spytifyConnect.sendCommand({ type: 'SEEK', time: secs });
      return;
    }
    if (!currentTrack) return;
    // Don't seek on live streams without duration to avoid crashes
    const effDur = duration > 0 ? duration : (currentTrack.duration_secs || 0);
    if (effDur <= 0 && currentTrack.source !== 'local') return;

    ytExpectStartNearZeroRef.current = false;
    desktopSeekCooldownRef.current = {
      targetTime: secs,
      expiresAt: Date.now() + 2000,
    };
    commitDisplayTime(secs, true);
    currentTimeRef.current = secs;
    accumulatedTimeRef.current = secs;
    if (isPlayingRef.current) {
      playStartTimestampRef.current = Date.now();
    } else {
      playStartTimestampRef.current = null;
    }

    if (currentTrack?.source === 'local') {
      if (onlineAudioRef.current && onlineAudioRef.current.src) {
        onlineAudioRef.current.currentTime = secs;
      }
      try { await invoke('seek_track', { positionSecs: Math.floor(secs) }); } catch {}
    } else if (currentTrack?.source === 'youtube') {
      if (ytMusicFallbackActiveRef.current && onlineAudioRef.current?.src) {
        onlineAudioRef.current.currentTime = secs;
      } else {
        sendYtCmd('seekTo', [secs, true]);
      }
    } else if (currentTrack?.source === 'soundcloud') {
      sendScCmd('seekTo', secs * 1000);
    } else if (onlineAudioRef.current) {
      onlineAudioRef.current.currentTime = secs;
    }

    // Immediately broadcast updated seek position to all remote devices
    if (isConnectHostActive) {
      spytifyConnect.broadcastPlaybackState({
        currentTrack: currentTrackRef.current,
        isPlaying: isPlayingRef.current,
        currentTime: secs,
        duration: durationRef.current || (currentTrackRef.current?.duration_secs || 0),
        volume: volumeRef.current,
        queue: getEffectiveQueue().slice(0, 50),
        lanStreamBaseUrl: lanStreamBaseUrlRef.current,
        activeDeviceId: 'desktop',
        activeDeviceName: 'Spytify Desktop',
        timestamp: Date.now(),
      }, true);
    }

    if (isTauriApp && currentTrackRef.current) {
      syncDiscordRpcPresence(currentTrackRef.current, isPlayingRef.current, secs, {
        roomId: listenRoomIdRef.current,
        hostName: currentUser?.display_name || currentUser?.username || 'Spytify',
      }).catch(() => {});
    }
    if (isTauriApp && isDiscordRpcEnabled() && currentTrackRef.current && !listenTogetherGuest) {
      broadcastHostListenState({
        roomId: listenRoomIdRef.current,
        hostName: currentUser?.display_name || currentUser?.username || 'Spytify',
        track: serializeListenTrack(currentTrackRef.current),
        isPlaying: isPlayingRef.current,
        currentTime: secs,
        updatedAt: Date.now(),
      });
    }
  };

  // ─── Discord Listen Together Host & Deep Link Sync ───────────────────────
  const buildCurrentListenSnapshot = useCallback((): ListenTogetherSnapshot | null => {
    const t = currentTrackRef.current;
    if (!t) return null;
    return {
      roomId: listenRoomIdRef.current,
      hostName: currentUser?.display_name || currentUser?.username || 'Spytify',
      track: serializeListenTrack(t),
      isPlaying: isPlayingRef.current,
      currentTime: currentTimeRef.current || 0,
      updatedAt: Date.now(),
    };
  }, [currentUser?.display_name, currentUser?.username]);

  const applyListenTrackAndTime = async (
    info: {
      source: 'youtube' | 'soundcloud' | 'audius' | 'local';
      id?: string | null;
      path_or_url?: string | null;
      title: string;
      artist: string;
      album?: string;
      duration_secs?: number;
      cover_art?: string | null;
    },
    targetTimeSecs: number,
    shouldPlay: boolean
  ) => {
    const safeTime = Math.max(0, Number(targetTimeSecs) || 0);
    const cur = currentTrackRef.current;
    const rawCandidateId = String(info.path_or_url || info.id || '').trim();
    const desiredPathOrId = sanitizeListenTrackId(info.source, rawCandidateId) || '';
    const safeCoverArt = sanitizeHttpsImageUrl(info.cover_art);
    const isSameTrack = Boolean(
      cur &&
        ((info.source !== 'local' &&
          desiredPathOrId &&
          (cur.id === desiredPathOrId ||
            cur.path_or_url === desiredPathOrId ||
            cur.id === `youtube_${desiredPathOrId}` ||
            extractCleanYtId(cur.path_or_url || cur.id) === extractCleanYtId(desiredPathOrId))) ||
          (cur.title?.trim().toLowerCase() === info.title.trim().toLowerCase() &&
            (!info.artist || cur.artist?.trim().toLowerCase() === info.artist.trim().toLowerCase())))
    );

    if (isSameTrack) {
      if (Math.abs((currentTimeRef.current || 0) - safeTime) > 3.5) {
        await handleSeek(safeTime);
      }
      if (shouldPlay && !isPlayingRef.current) {
        await handleTogglePlay();
      } else if (!shouldPlay && isPlayingRef.current) {
        await handleTogglePlay();
      }
      return;
    }

    let resolvedTrack: Track | null = null;
    if (info.source !== 'local' && desiredPathOrId) {
      const cleanYt = info.source === 'youtube' ? extractCleanYtId(desiredPathOrId) : desiredPathOrId;
      resolvedTrack = {
        id:
          info.source === 'youtube'
            ? `youtube_${cleanYt}`
            : `${info.source}_${cleanYt}`,
        title: info.title || 'Spytify Track',
        artist: info.artist || 'Spytify',
        album: info.album || '',
        duration_secs: Number(info.duration_secs) || 0,
        path_or_url: info.source === 'youtube' ? cleanYt : desiredPathOrId,
        cover_art:
          safeCoverArt ||
          (info.source === 'youtube' ? `https://i.ytimg.com/vi/${cleanYt}/hqdefault.jpg` : null),
        source: info.source,
        is_downloaded: false,
      };
    } else if (info.title) {
      try {
        const query = `${info.title} ${info.artist || ''}`.trim();
        const results = await invoke<SearchResult[]>('search_online', { query, source: 'youtube' });
        const hit = results?.[0];
        if (hit && hit.url_or_id) {
          resolvedTrack = {
            id: `${hit.source}_${hit.url_or_id}`,
            title: hit.title || info.title,
            artist: hit.artist || info.artist || 'Spytify',
            album: info.album || '',
            duration_secs: Number(hit.duration_secs || info.duration_secs) || 0,
            path_or_url: hit.url_or_id,
            cover_art: sanitizeHttpsImageUrl(hit.thumbnail) || safeCoverArt || null,
            source: (hit.source as any) || 'youtube',
            is_downloaded: false,
          };
        }
      } catch {}
    }

    if (!resolvedTrack) {
      showNotification(
        language === 'vi'
          ? '⚠️ Không tìm thấy bài hát tương ứng để cùng nghe.'
          : '⚠️ Could not resolve track for Listen Together.'
      );
      return;
    }

    if (listenSeekTimerRef.current) {
      clearTimeout(listenSeekTimerRef.current);
      listenSeekTimerRef.current = null;
    }

    await playTrackInternal(resolvedTrack);
    if (safeTime > 3) {
      listenSeekTimerRef.current = setTimeout(() => {
        listenSeekTimerRef.current = null;
        handleSeek(safeTime).catch(() => {});
      }, 850);
    }
    if (!shouldPlay && isPlayingRef.current) {
      setTimeout(() => {
        if (isPlayingRef.current) handleTogglePlay().catch(() => {});
      }, 950);
    }
  };

  const handleListenTogetherDeepLink = async (rawUrl: string) => {
    const parsed: ListenTogetherPayload | null = parseListenTogetherDeepLink(rawUrl);
    if (!parsed) return;

    await applyListenTrackAndTime(
      {
        source: parsed.source,
        id: parsed.trackId,
        path_or_url: parsed.trackId,
        title: parsed.title,
        artist: parsed.artist,
      },
      parsed.effectiveTimeSecs,
      parsed.isPlaying
    );

    if (parsed.roomId && parsed.roomId !== listenRoomIdRef.current) {
      const guestId = currentUser?.id || `guest_${listenRoomIdRef.current}`;
      const hostLabel = parsed.hostName || 'Spytify';
      setListenTogetherGuest({ roomId: parsed.roomId, hostName: hostLabel });
      joinListenRoom(parsed.roomId, guestId, (snapshot) => {
        if (!snapshot?.track) return;
        const drift =
          snapshot.isPlaying && snapshot.updatedAt
            ? Math.max(0, Math.min(30, (Date.now() - snapshot.updatedAt) / 1000))
            : 0;
        applyListenTrackAndTime(
          {
            source: snapshot.track.source,
            id: snapshot.track.id,
            path_or_url: snapshot.track.path_or_url,
            title: snapshot.track.title,
            artist: snapshot.track.artist,
            album: snapshot.track.album,
            duration_secs: snapshot.track.duration_secs,
            cover_art: snapshot.track.cover_art,
          },
          (snapshot.currentTime || 0) + drift,
          Boolean(snapshot.isPlaying)
        ).catch(() => {});
      });
      showNotification(
        language === 'vi'
          ? `🎧 Đang cùng nghe với ${hostLabel}`
          : `🎧 Listening along with ${hostLabel}`
      );
    }
  };

  handleListenTogetherDeepLinkRef.current = (rawUrl: string) => {
    handleListenTogetherDeepLink(rawUrl).catch(() => {});
  };

  useEffect(() => {
    const rpcActive = isTauriApp && isDiscordRpcEnabled() && Boolean(currentTrack) && !listenTogetherGuest;
    if (!rpcActive) {
      stopHostingListenRoom();
      setListenTogetherHostGuestCount(0);
      return;
    }
    const hostLabel = currentUser?.display_name || currentUser?.username || 'Spytify';
    startHostingListenRoom(
      listenRoomIdRef.current,
      hostLabel,
      buildCurrentListenSnapshot,
      setListenTogetherHostGuestCount
    );
    const snapshot = buildCurrentListenSnapshot();
    if (snapshot) {
      broadcastHostListenState(snapshot);
    }
  }, [
    isTauriApp,
    currentTrack?.id,
    isPlaying,
    listenTogetherGuest,
    currentUser?.display_name,
    currentUser?.username,
    buildCurrentListenSnapshot,
  ]);

  useEffect(() => {
    if (isTauriApp) {
      let unlistenDeepLink: (() => void) | undefined;
      listen<string>('spytify-deep-link', (event) => {
        if (event.payload) {
          handleListenTogetherDeepLinkRef.current(event.payload);
        }
      }).then((fn) => {
        unlistenDeepLink = fn;
      });
      invoke<string | null>('consume_pending_deep_link')
        .then((pendingUrl) => {
          if (pendingUrl) {
            handleListenTogetherDeepLinkRef.current(pendingUrl);
          }
        })
        .catch(() => {});
      return () => {
        if (unlistenDeepLink) unlistenDeepLink();
        stopHostingListenRoom();
        leaveListenRoom();
        if (listenSeekTimerRef.current) clearTimeout(listenSeekTimerRef.current);
      };
    } else if (typeof window !== 'undefined' && window.location.search) {
      const qs = new URLSearchParams(window.location.search);
      if (qs.get('s') || qs.get('r')) {
        handleListenTogetherDeepLinkRef.current(window.location.href);
      }
      return () => {
        leaveListenRoom();
        if (listenSeekTimerRef.current) clearTimeout(listenSeekTimerRef.current);
      };
    }
  }, [isTauriApp]);

  const handleVolumeChange = async (v: number) => {
    const clamped = Math.max(0, Math.min(1, isNaN(v) ? 0.8 : v));
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      mobileVolumeCooldownRef.current = Date.now() + 1500;
      spytifyConnect.sendCommand({ type: 'SET_VOLUME', volume: clamped });
    }
    setVolume(clamped);
    volumeRef.current = clamped;
    const perceptualGain = toPerceptualVolume(clamped);
    const perceptualPct = toPerceptualPlayerPercent(clamped);

    try { localStorage.setItem('spytify_volume', String(clamped)); } catch {}
    try { await invoke('set_volume', { volume: perceptualGain }); } catch {}

    const muteCmd = clamped === 0 ? 'mute' : 'unMute';
    sendYtCmd(muteCmd, [], 1);
    sendYtCmd(muteCmd, [], 2);
    sendYtCmd('setVolume', [perceptualPct], 1);
    sendYtCmd('setVolume', [perceptualPct], 2);

    sendScCmd('setVolume', perceptualPct);

    if (onlineAudio1Ref.current) onlineAudio1Ref.current.volume = perceptualGain;
    if (onlineAudio2Ref.current) onlineAudio2Ref.current.volume = perceptualGain;
    if (onlineAudioRef.current) onlineAudioRef.current.volume = perceptualGain;

    window.dispatchEvent(new CustomEvent('spytify-volume-change', { detail: clamped }));

    // On Desktop Host: force broadcast new volume state immediately to mobile
    if (isConnectHostActive) {
      spytifyConnect.broadcastPlaybackState({
        currentTrack: currentTrackRef.current,
        isPlaying: isPlayingRef.current,
        currentTime: currentTimeRef.current,
        duration: durationRef.current || (currentTrackRef.current?.duration_secs || 0),
        volume: clamped,
        queue: getEffectiveQueue().slice(0, 50),
        lanStreamBaseUrl: lanStreamBaseUrlRef.current,
        activeDeviceId: 'desktop',
        activeDeviceName: 'Spytify Desktop',
        timestamp: Date.now(),
      }, true);
    }
  };

  
  const handleUserNext = () => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      spytifyConnect.sendCommand({ type: 'NEXT' });
      return;
    }
    // If the user previously navigated backwards, forward through history first
    if (playbackForwardStackRef.current.length > 0) {
      const cur = currentTrackRef.current;
      if (cur) {
        playbackHistoryStackRef.current.push(cur);
      }
      const nextTrack = playbackForwardStackRef.current.pop()!;
      playTrackInternal(nextTrack, true);
      showNotification(`⏭ ${nextTrack.title} - ${nextTrack.artist}`);
      return;
    }

    // Khi đang trong Album / Playlist cụ thể (Album nghệ sĩ, Album người dùng, Yêu thích, Local):
    // Luôn ưu tiên chuyển bài tiếp theo tuần tự trong chính Album / Playlist đó!
    const isDedicatedPlaylist = isScopedPlaylistContext(activeQueueContextRef.current);
    const curId = currentTrackRef.current?.id;
    const effectiveQueueLen = getEffectiveQueue().length;
    if (isDedicatedPlaylist) {
      const nextTrack = getNextPlaylistTrack(currentTrackRef.current);
      if (nextTrack && (!curId || nextTrack.id !== curId || effectiveQueueLen > 1)) {
        playTrackInternal(nextTrack);
        return;
      }
    }

    // When recommendation mode is active ('fresh' = 100% outside playlist, 'mix' = alternating old & new), follow handleNext
    if (recommendModeRef.current !== 'off') {
      handleNext(true);
      return;
    }

    const nextTrack = getNextPlaylistTrack(currentTrackRef.current);
    if (nextTrack && (!curId || nextTrack.id !== curId || effectiveQueueLen > 1)) {
      playTrackInternal(nextTrack);
    } else {
      handleNext(true);
    }
  };

  const handleUserPrev = () => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      spytifyConnect.sendCommand({ type: 'PREV' });
      return;
    }
    const isDedicatedPlaylist = isScopedPlaylistContext(activeQueueContextRef.current);

    if (!isDedicatedPlaylist && playbackHistoryStackRef.current.length > 0) {
      const cur = currentTrackRef.current;
      if (cur) {
        playbackForwardStackRef.current.push(cur);
      }
      const prevTrack = playbackHistoryStackRef.current.pop()!;
      playTrackInternal(prevTrack, true);
      showNotification(`⏮ ${prevTrack.title} - ${prevTrack.artist}`);
      return;
    }

    // Move to previous track in active playlist
    const list = getEffectiveQueue();
    if (!list.length || !currentTrackRef.current) return;
    const curId = currentTrackRef.current.id;
    const idx = list.findIndex(t => t.id === curId);
    const prevIdx = idx > 0 ? idx - 1 : (idx === 0 ? list.length - 1 : 0);
    const prevTrack = list[prevIdx];
    if (prevTrack) {
      playTrackInternal(prevTrack, true);
      showNotification(`⏮ ${prevTrack.title} - ${prevTrack.artist}`);
    }
  };

  const handlePrev = handleUserPrev;
  handleUserPrevRef.current = handleUserPrev;
  const handleUserNextRef = useRef(handleUserNext);
  handleUserNextRef.current = handleUserNext;
  const handleSeekRef = useRef(handleSeek);
  handleSeekRef.current = handleSeek;
  const handleVolumeChangeRef = useRef(handleVolumeChange);
  handleVolumeChangeRef.current = handleVolumeChange;
  miniActionHandlersRef.current = {
    togglePlay: handleTogglePlay,
    next: handleUserNext,
    prev: handleUserPrev,
    seek: handleSeek,
  };

  // ─── SPYTIFY CONNECT (Host Broadcaster & Mobile Listener) ──────────────
  // Query LAN stream info on Tauri Desktop for local audio proxy
  useEffect(() => {
    if (!isTauriApp) return;
    invoke('get_lan_stream_info')
      .then((url: any) => {
        if (typeof url === 'string') {
          setLanStreamBaseUrl(url);
          lanStreamBaseUrlRef.current = url;
          console.log('[LAN Stream] Local server base URL:', url);
        }
      })
      .catch((err) => {
        console.warn('[LAN Stream] Failed to get LAN stream info:', err);
      });
  }, [isTauriApp]);

  // Helper to isolate Spytify Connect Remote channels strictly by User Account
  const getEffectiveRemoteUserId = useCallback(() => {
    if (currentUser?.id) return currentUser.id;
    let saved = localStorage.getItem('spytify_active_user_id') || localStorage.getItem('spytify_guest_remote_id');
    if (!saved || saved === 'guest_user') {
      saved = 'guest_' + Math.random().toString(36).substring(2, 10);
      try { localStorage.setItem('spytify_guest_remote_id', saved); } catch {}
    }
    return saved;
  }, [currentUser?.id]);

  // Monitor Host presence for the current user/account (Only for mobile/web listeners, Desktop is the Host)
  useEffect(() => {
    if (isTauriApp) {
      setIsHostOnline(true);
      return;
    }
    const effectiveUserId = getEffectiveRemoteUserId();
    const unsub = spytifyConnect.monitorHostOnline(effectiveUserId, (online) => {
      setIsHostOnline(online);
      if (online) {
        setConnectHostName(spytifyConnect.getHostName());
      }
    });
    return unsub;
  }, [currentUser?.id, isTauriApp, getEffectiveRemoteUserId]);

  // Broadcast state to Supabase Realtime subscribers whenever host playback changes
  useEffect(() => {
    if (!isConnectHostActive) return;
    spytifyConnect.broadcastPlaybackState({
      currentTrack,
      isPlaying,
      currentTime: currentTimeRef.current,
      duration: durationRef.current || (currentTrack?.duration_secs || 0),
      volume: volumeRef.current,
      queue: getEffectiveQueue().slice(0, 50),
      lanStreamBaseUrl: lanStreamBaseUrlRef.current,
      activeDeviceId: 'desktop',
      activeDeviceName: 'Spytify Desktop',
      timestamp: Date.now(),
    });
  }, [isConnectHostActive, currentTrack, isPlaying, duration, volume, activeQueue]);

  const isSameTrackForQueue = (a: Track, b: Track): boolean => {
    if (a.id && b.id && a.id === b.id) return true;
    if (a.path_or_url && b.path_or_url && a.path_or_url === b.path_or_url) return true;
    const at = (a.title || '').trim().toLowerCase();
    const bt = (b.title || '').trim().toLowerCase();
    const aa = (a.artist || '').trim().toLowerCase();
    const ba = (b.artist || '').trim().toLowerCase();
    return Boolean(at && bt && at === bt && aa === ba);
  };

  const normalizeQueueAroundCurrent = (baseQueue: Track[], cur: Track | null): Track[] => {
    const clean = deduplicateTracks(baseQueue);
    if (!cur || clean.length === 0) return clean;
    const curIdx = clean.findIndex(t => isSameTrackForQueue(t, cur));
    if (curIdx <= 0) return clean;
    return [clean[curIdx], ...clean.slice(curIdx + 1), ...clean.slice(0, curIdx)];
  };

  const broadcastDesktopQueue = (nextQueue: Track[]) => {
    if (!isConnectHostActiveRef.current) return;
    spytifyConnect.broadcastPlaybackState({
      currentTrack: currentTrackRef.current,
      isPlaying: isPlayingRef.current,
      currentTime: currentTimeRef.current,
      duration: durationRef.current,
      volume: volumeRef.current,
      queue: nextQueue.slice(0, 50),
      lanStreamBaseUrl: lanStreamBaseUrlRef.current,
      activeDeviceId: 'desktop',
      activeDeviceName: 'Spytify Desktop',
      timestamp: Date.now(),
    }, true);
  };

  const handleSetQueueOrder = useCallback((nextQueue: Track[]) => {
    const clean = deduplicateTracks(nextQueue);
    activeQueueRef.current = clean;
    setActiveQueue(clean);
    lockedPlaylistNextRef.current = { forTrackId: null, isShuffle: false, ctx: '', track: null };
    broadcastDesktopQueue(clean);
  }, []);

  const handlePlayNextInQueue = useCallback((track: Track) => {
    const base = activeQueueRef.current.length > 0 ? activeQueueRef.current : getEffectiveQueue();
    const cur = currentTrackRef.current;
    const normalized = normalizeQueueAroundCurrent(base, cur);
    const hasCurAtHead = Boolean(cur && normalized[0] && isSameTrackForQueue(normalized[0], cur));

    let nextList: Track[];
    if (hasCurAtHead) {
      const head = normalized[0];
      if (isSameTrackForQueue(head, track)) {
        showNotification(language === 'vi' ? `Đang phát "${track.title}" rồi` : `"${track.title}" is already playing`);
        return;
      }
      const rest = normalized.slice(1).filter(t => !isSameTrackForQueue(t, track));
      nextList = [head, track, ...rest];
    } else {
      const rest = normalized.filter(t => !isSameTrackForQueue(t, track));
      nextList = [track, ...rest];
    }

    activeQueueRef.current = nextList;
    setActiveQueue(nextList);
    lockedPlaylistNextRef.current = { forTrackId: null, isShuffle: false, ctx: '', track: null };
    broadcastDesktopQueue(nextList);
    showNotification(
      language === 'vi'
        ? `⏭ Đã thêm "${track.title}" vào đầu hàng chờ`
        : `⏭ Playing next: "${track.title}"`
    );
  }, [language]);

  const handleAddTrackToQueue = useCallback((track: Track) => {
    const base = activeQueueRef.current.length > 0 ? activeQueueRef.current : getEffectiveQueue();
    const cur = currentTrackRef.current;
    const normalized = normalizeQueueAroundCurrent(base, cur);
    const hasCurAtHead = Boolean(cur && normalized[0] && isSameTrackForQueue(normalized[0], cur));

    let nextList: Track[];
    if (hasCurAtHead) {
      const head = normalized[0];
      if (isSameTrackForQueue(head, track)) {
        nextList = normalized;
      } else {
        const rest = normalized.slice(1).filter(t => !isSameTrackForQueue(t, track));
        nextList = [head, ...rest, track];
      }
    } else {
      const rest = normalized.filter(t => !isSameTrackForQueue(t, track));
      nextList = [...rest, track];
    }

    activeQueueRef.current = nextList;
    setActiveQueue(nextList);
    lockedPlaylistNextRef.current = { forTrackId: null, isShuffle: false, ctx: '', track: null };
    broadcastDesktopQueue(nextList);
    showNotification(
      language === 'vi'
        ? `➕ Đã thêm "${track.title}" vào hàng chờ`
        : `➕ Added "${track.title}" to queue`
    );
  }, [language]);

  const handleReorderQueue = useCallback((fromIndex: number, toIndex: number) => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      setRemoteQueue(prev => {
        const copy = [...prev];
        if (fromIndex < 0 || fromIndex >= copy.length || toIndex < 0 || toIndex >= copy.length) return prev;
        const [moved] = copy.splice(fromIndex, 1);
        if (moved) copy.splice(toIndex, 0, moved);
        return copy;
      });
      spytifyConnect.sendCommand({ type: 'REORDER_QUEUE', fromIndex, toIndex });
      return;
    }

    setActiveQueue(prev => {
      const base = prev.length > 0 ? prev : getEffectiveQueue();
      const currentList = [...base];
      if (fromIndex < 0 || fromIndex >= currentList.length || toIndex < 0 || toIndex >= currentList.length) return prev;
      const [moved] = currentList.splice(fromIndex, 1);
      if (moved) currentList.splice(toIndex, 0, moved);
      activeQueueRef.current = [...currentList];
      if (isConnectHostActiveRef.current) {
        spytifyConnect.broadcastPlaybackState({
          currentTrack: currentTrackRef.current,
          isPlaying: isPlayingRef.current,
          currentTime: currentTimeRef.current,
          duration: durationRef.current,
          volume: volumeRef.current,
          queue: currentList.slice(0, 50),
          lanStreamBaseUrl: lanStreamBaseUrlRef.current,
          activeDeviceId: 'desktop',
          activeDeviceName: 'Spytify Desktop',
          timestamp: Date.now(),
        }, true);
      }
      return [...currentList];
    });
  }, [isTauriApp]);

  const handleRemoveFromQueue = useCallback((trackId: string) => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      setRemoteQueue(prev => prev.filter(t => t.id !== trackId));
      spytifyConnect.sendCommand({ type: 'REMOVE_FROM_QUEUE', trackId });
      return;
    }

    setActiveQueue(prev => {
      const currentList = (prev.length > 0 ? prev : getEffectiveQueue()).filter(t => t.id !== trackId);
      activeQueueRef.current = currentList;
      if (isConnectHostActiveRef.current) {
        spytifyConnect.broadcastPlaybackState({
          currentTrack: currentTrackRef.current,
          isPlaying: isPlayingRef.current,
          currentTime: currentTimeRef.current,
          duration: durationRef.current,
          volume: volumeRef.current,
          queue: currentList.slice(0, 50),
          lanStreamBaseUrl: lanStreamBaseUrlRef.current,
          activeDeviceId: 'desktop',
          activeDeviceName: 'Spytify Desktop',
          timestamp: Date.now(),
        }, true);
      }
      return currentList;
    });
  }, [isTauriApp]);

  const handleReorderQueueRef = useRef(handleReorderQueue);
  handleReorderQueueRef.current = handleReorderQueue;
  const handleRemoveFromQueueRef = useRef(handleRemoveFromQueue);
  handleRemoveFromQueueRef.current = handleRemoveFromQueue;

  const handlePlayQueueTrack = useCallback((track: Track) => {
    if (!isTauriApp && connectPlaybackTargetRef.current === 'desktop') {
      spytifyConnect.sendCommand({ type: 'PLAY_TRACK', track });
      return;
    }
    playTrackInternal(track);
  }, [isTauriApp]);

  const startConnectHost = useCallback(async () => {
    if (!isTauriApp) return;
    const effectiveUserId = getEffectiveRemoteUserId();
    const ok = await spytifyConnect.startHost(
      effectiveUserId,
      (cmd: ConnectCommand) => {
        console.log('[Spytify Connect] Host received remote command:', cmd);
        switch (cmd.type) {
          case 'PLAY':
            if (!isPlayingRef.current) handleTogglePlayRef.current();
            break;
          case 'PAUSE':
            if (isPlayingRef.current) handleTogglePlayRef.current();
            break;
          case 'TOGGLE_PLAY':
            handleTogglePlayRef.current();
            break;
          case 'NEXT':
            handleUserNextRef.current();
            break;
          case 'PREV':
            handleUserPrevRef.current();
            break;
          case 'SEEK':
            handleSeekRef.current(cmd.time);
            break;
          case 'SET_VOLUME':
            handleVolumeChangeRef.current(cmd.volume);
            break;
          case 'PLAY_TRACK':
            if (currentTrackRef.current && cmd.track && currentTrackRef.current.id !== cmd.track.id) {
              playbackHistoryStackRef.current.push(currentTrackRef.current);
              if (playbackHistoryStackRef.current.length > 50) {
                playbackHistoryStackRef.current.shift();
              }
              playbackForwardStackRef.current = [];
            }
            if (cmd.queue && Array.isArray(cmd.queue) && cmd.queue.length > 0) {
              activeQueueRef.current = cmd.queue;
              setActiveQueue(cmd.queue);
              activeQueueContextRef.current = 'albums';
              setActiveQueueContext('albums');
              setCustomQueueTitle(cmd.contextTitle || null);
              lockedPlaylistNextRef.current = { forTrackId: null, isShuffle: false, ctx: '', track: null };
            } else if (cmd.track && !activeQueueRef.current.some(t => t.id === cmd.track.id)) {
              const nextQ = deduplicateTracks([...activeQueueRef.current, cmd.track]);
              activeQueueRef.current = nextQ;
              setActiveQueue(nextQ);
            }
            if (cmd.track) playTrackInternalRef.current(cmd.track);
            break;
          case 'ADD_TO_QUEUE':
            if (cmd.track) {
              setActiveQueue(prev => {
                const base = prev.length > 0 ? prev : getEffectiveQueueRef.current();
                const next = deduplicateTracks([...base, cmd.track]);
                activeQueueRef.current = next;
                spytifyConnect.broadcastPlaybackState({
                  currentTrack: currentTrackRef.current,
                  isPlaying: isPlayingRef.current,
                  currentTime: currentTimeRef.current || 0,
                  duration: durationRef.current || (currentTrackRef.current?.duration_secs || 0),
                  volume: volumeRef.current,
                  queue: next.slice(0, 50),
                  lanStreamBaseUrl: lanStreamBaseUrlRef.current,
                  activeDeviceId: 'desktop',
                  activeDeviceName: 'Spytify Desktop',
                  timestamp: Date.now(),
                }, true);
                return next;
              });
            }
            break;
          case 'REORDER_QUEUE':
            handleReorderQueueRef.current(cmd.fromIndex, cmd.toIndex);
            break;
          case 'REMOVE_FROM_QUEUE':
            handleRemoveFromQueueRef.current(cmd.trackId);
            break;
          case 'PLAY_QUEUE_INDEX': {
            const q = getEffectiveQueueRef.current();
            if (q[cmd.index]) playTrackInternalRef.current(q[cmd.index]);
            break;
          }
          case 'SYNC_ALBUMS':
            if (Array.isArray(cmd.albums)) {
              const uid = currentUserRef.current?.id;
              if (cmd.deletedAlbumId) {
                recordDeletedAlbumId(uid, cmd.deletedAlbumId);
              }
              const deletedIds = getDeletedAlbumIds(uid);
              const filteredAlbums = cmd.albums.filter(alb => alb && !deletedIds.has(alb.id));
              setAlbums(filteredAlbums);
              albumsRef.current = filteredAlbums;
              persistAlbumsForUser(uid, filteredAlbums);
            }
            break;
          case 'REQUEST_STATE':
            spytifyConnect.broadcastPlaybackState({
              currentTrack: currentTrackRef.current,
              isPlaying: isPlayingRef.current,
              currentTime: currentTimeRef.current || 0,
              duration: durationRef.current || (currentTrackRef.current?.duration_secs || 0),
              volume: volumeRef.current,
              queue: getEffectiveQueueRef.current().slice(0, 50),
              lanStreamBaseUrl: lanStreamBaseUrlRef.current,
              activeDeviceId: 'desktop',
              activeDeviceName: 'Spytify Desktop',
              timestamp: Date.now(),
            }, true);
            break;
          case 'TRANSFER_PLAYBACK':
            if (cmd.target === 'desktop') {
              if (!isPlayingRef.current) handleTogglePlayRef.current();
              if (typeof cmd.currentTime === 'number') {
                handleSeekRef.current(cmd.currentTime);
              }
            } else if (cmd.target === 'mobile') {
              if (isPlayingRef.current) handleTogglePlayRef.current();
            }
            break;
        }
      },
      'Spytify Desktop'
    );

    if (ok) {
      setIsConnectHostActive(true);
      isConnectHostActiveRef.current = true;
      try { localStorage.setItem('spytify_connect_host_enabled', 'true'); } catch {}
      spytifyConnect.broadcastPlaybackState({
        currentTrack: currentTrackRef.current,
        isPlaying: isPlayingRef.current,
        currentTime: currentTimeRef.current,
        duration: durationRef.current,
        volume: volumeRef.current,
        queue: getEffectiveQueueRef.current().slice(0, 50),
        lanStreamBaseUrl: lanStreamBaseUrlRef.current,
        activeDeviceId: 'desktop',
        activeDeviceName: 'Spytify Desktop',
        timestamp: Date.now(),
      }, true);
    }
  }, [isTauriApp, getEffectiveRemoteUserId]);

  // Always keep Remote Mode OFF on Desktop app launch until user explicitly turns it on
  useEffect(() => {
    try {
      localStorage.setItem('spytify_connect_host_enabled', 'false');
    } catch {}
  }, []);

  const handleToggleConnectHost = useCallback(async () => {
    if (!isTauriApp) {
      showNotification(language === 'vi' ? 'Trạm phát Host chỉ khả dụng trên Spytify Desktop App (Tauri Rust)' : 'Host Broadcaster is only available on Desktop Tauri App');
      return;
    }
    if (isConnectHostActiveRef.current) {
      try { localStorage.setItem('spytify_connect_host_enabled', 'false'); } catch {}
      setIsConnectHostActive(false);
      isConnectHostActiveRef.current = false;
      await spytifyConnect.stopHost();
      showNotification(language === 'vi' ? 'Đã tắt trạm phát Spytify Connect' : 'Spytify Connect Broadcaster Stopped');
      return;
    }
    try { localStorage.setItem('spytify_connect_host_enabled', 'true'); } catch {}
    setIsConnectHostActive(true);
    isConnectHostActiveRef.current = true;
    await startConnectHost();
    const accountInfo = currentUser ? ` (${currentUser.username || currentUser.email})` : '';
    showNotification(language === 'vi' ? `Trạm phát Spytify Connect đã bật theo tài khoản${accountInfo}! Sẵn sàng kết nối với iPhone` : `Spytify Connect is live for your account${accountInfo}! Ready for iPhone remote control`);
  }, [currentUser, language, isTauriApp, startConnectHost]);

  const remoteStateHandlerRef = useRef<(remoteState: ConnectPlaybackState) => void>(() => {});
  remoteStateHandlerRef.current = (remoteState: ConnectPlaybackState) => {
    if (remoteState.lanStreamBaseUrl) {
      lanStreamBaseUrlRef.current = remoteState.lanStreamBaseUrl;
      setLanStreamBaseUrl(remoteState.lanStreamBaseUrl);
    }
    if (remoteState.activeDeviceName) {
      setConnectHostName(remoteState.activeDeviceName);
    }

    if (connectPlaybackTargetRef.current === 'desktop') {
      if (remoteState.currentTrack) {
        const isNewTrack = !currentTrackRef.current || currentTrackRef.current.id !== remoteState.currentTrack.id;
        if (isNewTrack) {
          setCurrentTrack(remoteState.currentTrack);
          currentTrackRef.current = remoteState.currentTrack;
          const initTime = typeof remoteState.currentTime === 'number' ? remoteState.currentTime : 0;
          commitDisplayTime(initTime, true);
          currentTimeRef.current = initTime;
        }
      }
      if (typeof remoteState.isPlaying === 'boolean') {
        if (isPlayingRef.current !== remoteState.isPlaying) {
          setIsPlaying(remoteState.isPlaying);
          isPlayingRef.current = remoteState.isPlaying;
        }
      }
      if (typeof remoteState.currentTime === 'number') {
        if (mobileSeekTargetRef.current !== null && Date.now() < remoteSeekCooldownRef.current) {
          if (Math.abs(remoteState.currentTime - mobileSeekTargetRef.current) <= 3.0) {
            mobileSeekTargetRef.current = null;
            commitDisplayTime(remoteState.currentTime, true);
            currentTimeRef.current = remoteState.currentTime;
          }
        } else {
          mobileSeekTargetRef.current = null;
          commitDisplayTime(remoteState.currentTime, true);
          currentTimeRef.current = remoteState.currentTime;
        }
      }
      if (typeof remoteState.duration === 'number' && remoteState.duration > 0) {
        if (durationRef.current !== remoteState.duration) {
          setDuration(remoteState.duration);
          durationRef.current = remoteState.duration;
        }
      }
      if (typeof remoteState.volume === 'number') {
        if (Date.now() >= mobileVolumeCooldownRef.current) {
          if (Math.abs((volumeRef.current || 0) - remoteState.volume) > 0.004) {
            setVolume(remoteState.volume);
            volumeRef.current = remoteState.volume;
          }
        }
      }
      if (remoteState.queue && Array.isArray(remoteState.queue)) {
        setRemoteQueue(remoteState.queue);
      }
    }
  };

  const stableRemoteStateCallback = useCallback((remoteState: ConnectPlaybackState) => {
    remoteStateHandlerRef.current(remoteState);
  }, []);

  const handleConnectAsClient = useCallback(async (forceReconnect = false) => {
    const effectiveUserId = getEffectiveRemoteUserId();
    const ok = await spytifyConnect.connectAsClient(
      effectiveUserId,
      stableRemoteStateCallback,
      forceReconnect
    );

    if (ok) {
      setIsConnectClientActive(true);
    }
    return ok;
  }, [getEffectiveRemoteUserId, stableRemoteStateCallback]);

  // Auto-connect mobile client, and re-connect when account logs in
  useEffect(() => {
    if (!isTauriApp) {
      handleConnectAsClient();
    }
  }, [isTauriApp, currentUser?.id, handleConnectAsClient]);

  const handleToggleConnectClient = useCallback(async () => {
    if (isConnectClientActive) {
      await spytifyConnect.disconnectClient();
      setIsConnectClientActive(false);
      showNotification(language === 'vi' ? 'Đã ngắt kết nối với Desktop' : 'Disconnected from Desktop');
      return;
    }
    const ok = await handleConnectAsClient();
    if (ok) {
      showNotification(language === 'vi' ? 'Đã kết nối! Đang điều khiển Spytify Desktop từ xa' : 'Connected! Controlling Spytify Desktop remotely');
    } else {
      showNotification(language === 'vi' ? 'Không thể kết nối tới Desktop. Hãy chắc chắn Desktop đã mở Spytify!' : 'Failed to connect. Ensure Spytify Desktop is open!');
    }
  }, [isConnectClientActive, language, handleConnectAsClient]);

  const handleSelectConnectTarget = useCallback((_target?: 'desktop') => {
    setConnectPlaybackTarget('desktop');
    connectPlaybackTargetRef.current = 'desktop';
    onlineAudioRef.current?.pause();
    sendYtCmd('pauseVideo');
    const trackToPlay = currentTrackRef.current;
    if (trackToPlay) {
      spytifyConnect.sendCommand({ type: 'PLAY_TRACK', track: trackToPlay });
      if (currentTimeRef.current > 0) {
        spytifyConnect.sendCommand({ type: 'SEEK', time: currentTimeRef.current });
      }
    }
    spytifyConnect.sendCommand({ type: 'PLAY' });
    showNotification(language === 'vi' ? 'Đã kết nối điều khiển từ xa tới Spytify Desktop' : 'Synced remote playback with Spytify Desktop');
  }, [language]);

  const handleDisconnectConnectClient = useCallback(async () => {
    await spytifyConnect.disconnectClient();
    setIsConnectClientActive(false);
    showNotification(language === 'vi' ? 'Đã ngắt kết nối Spytify Connect' : 'Disconnected from Spytify Connect');
  }, [language]);

  useEffect(() => {
    if (typeof navigator === 'undefined' || !('mediaSession' in navigator) || !currentTrack) return;
    try {
      const artworkUrl = currentTrack.cover_art
        ? optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)
        : spytifyLogo;
      navigator.mediaSession.metadata = new MediaMetadata({
        title: sanitizeTrackTitle(currentTrack.title),
        artist: currentTrack.artist || 'Spytify',
        album: currentTrack.album || 'Spytify Hi-Fi',
        artwork: artworkUrl ? [{ src: artworkUrl, sizes: '512x512', type: 'image/png' }] : [],
      });
      navigator.mediaSession.playbackState = isPlaying ? 'playing' : 'paused';
      navigator.mediaSession.setActionHandler('play', async () => {
        userInitiatedPauseRef.current = false;
        isPlayingRef.current = true;
        setIsPlaying(true);
        if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing';

        const track = currentTrackRef.current;
        if (!track) return;

        // 1. If HTML5 audio stream is loaded, resume it directly (iOS WebKit allows this in MediaSession callback!)
        if (onlineAudioRef.current && onlineAudioRef.current.src && onlineAudioRef.current.src !== '') {
          try {
            await onlineAudioRef.current.play();
            return;
          } catch {}
        }

        // 2. On iPhone/mobile web if playing YouTube, hand over to direct audio proxy so sound plays through lock screen
        if (track.source === 'youtube') {
          const vid = extractCleanYtId(track.path_or_url || track.id);
          if (vid && onlineAudioRef.current) {
            try {
              const streamProxy = `/api/yt-stream?proxy=1&videoId=${encodeURIComponent(vid)}`;
              onlineAudioRef.current.src = streamProxy;
              onlineAudioRef.current.currentTime = currentTimeRef.current || 0;
              onlineAudioRef.current.volume = toPerceptualVolume(volumeRef.current);
              applyPlaybackRateToAudio(onlineAudioRef.current);
              await onlineAudioRef.current.play();
              ytMusicFallbackActiveRef.current = true;
              return;
            } catch (e) {
              console.warn('[LockScreen] HTML5 audio handover error:', e);
            }
          }
        }

        handleTogglePlayRef.current();
      });
      navigator.mediaSession.setActionHandler('pause', () => {
        userInitiatedPauseRef.current = true;
        isPlayingRef.current = false;
        setIsPlaying(false);
        if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'paused';
        if (onlineAudioRef.current) {
          onlineAudioRef.current.pause();
        }
        sendYtCmd('pauseVideo');
        sendScCmd('pause');
      });
      navigator.mediaSession.setActionHandler('previoustrack', () => handleUserPrevRef.current());
      navigator.mediaSession.setActionHandler('nexttrack', () => handleUserNextRef.current());
    } catch {}

    try {
      navigator.mediaSession.setActionHandler('seekto', (details) => {
        if (typeof details.seekTime === 'number') {
          handleSeekRef.current(details.seekTime);
        }
      });
      navigator.mediaSession.setActionHandler('seekbackward', (details) => {
        const offset = details.seekOffset || 10;
        handleSeekRef.current(Math.max(0, (currentTimeRef.current || 0) - offset));
      });
      navigator.mediaSession.setActionHandler('seekforward', (details) => {
        const offset = details.seekOffset || 10;
        const maxDur = durationRef.current || currentTrack.duration_secs || 9999;
        handleSeekRef.current(Math.min(maxDur, (currentTimeRef.current || 0) + offset));
      });
    } catch {}

    try {
      if ('setPositionState' in navigator.mediaSession) {
        const effDur = duration > 0 && isFinite(duration) ? duration : (currentTrack.duration_secs || 0);
        if (effDur > 0 && isFinite(effDur)) {
          navigator.mediaSession.setPositionState({
            duration: effDur,
            playbackRate: isPlaying ? 1 : 0,
            position: Math.max(0, Math.min(effDur, currentTimeRef.current || 0)),
          });
        }
      }
    } catch {}
  }, [currentTrack, isPlaying, duration]);

  const handleToggleFavorite = async (trackToFav?: Track) => {
    const target = trackToFav || currentTrack;
    if (!target) return;

    if (currentUser) {
      try {
        const isFav = await invoke<boolean>('db_toggle_favorite', {
          userId: currentUser.id,
          track: target,
        });
        setFavorites(prev => {
          const next = new Set(prev);
          isFav ? next.add(target.id) : next.delete(target.id);
          return next;
        });
        if (isFav) {
          setTracks(prev => deduplicateTracks([target, ...prev]));
        }
        showNotification(isFav ? getTranslation(language, 'toast.favoriteAdded') : getTranslation(language, 'toast.favoriteRemoved'));
      } catch (err) {
        console.error(err);
      }
    } else {
      const willAddFav = !favoritesRef.current.has(target.id);
      setFavorites(prev => {
        const next = new Set(prev);
        next.has(target.id) ? next.delete(target.id) : next.add(target.id);
        try { localStorage.setItem('soundify_favorites', JSON.stringify([...next])); } catch {}
        return next;
      });
      if (willAddFav) {
        setTracks(prev => deduplicateTracks([target, ...prev]));
      }
      showNotification(getTranslation(language, 'toast.favoriteAdded'));
    }
  };

  const handleSelectFolder = async () => {
    try {
      const primarySaved = loadSavedLocalFolders()[0] || downloadFolder || undefined;
      const selected = await open({
        directory: true,
        multiple: false,
        defaultPath: primarySaved,
        title: getTranslation(language, 'header.selectFolder'),
      });
      if (selected && typeof selected === 'string') {
        const t0 = performance.now();
        const updatedFolders = addSavedLocalFolder(selected);
        setLocalFolder(updatedFolders.join(' • '));
        const scanned = await invoke<Track[]>('scan_music_folder', { folderPath: selected });
        const elapsed = ((performance.now() - t0) / 1000).toFixed(2);
        setTracks(prev => deduplicateTracks([...scanned, ...prev]));
        setCurrentView('local');
        const scrollPane = document.querySelector('main .overflow-y-auto');
        if (scrollPane) {
          scrollPane.scrollTop = 0;
        }
        showNotification(getTranslation(language, 'toast.folderScanned', { count: scanned.length, time: elapsed }));
        void scanSavedLocalFolders();
      }
    } catch (err) { showNotification(`Lỗi: ${err}`); }
  };

  const handleSelectAudioFiles = async () => {
    try {
      const primarySaved = loadSavedLocalFolders()[0] || downloadFolder || undefined;
      const selected = await open({
        directory: false,
        multiple: true,
        defaultPath: primarySaved,
        filters: [
          {
            name: 'Media Files (MP4, M4A, MP3, FLAC, WAV...)',
            extensions: LOCAL_AUDIO_EXTENSIONS,
          },
        ],
        title: pickLang(language, {
          vi: 'Chọn file nhạc / video (.m4a, .mp4, .mp3, .flac...)',
          en: 'Select Media Files (.m4a, .mp4, .mp3, .flac...)',
          ja: '音楽・動画ファイルを選択 (.m4a, .mp4, .mp3, .flac...)',
          zh: '选择音视频文件 (.m4a, .mp4, .mp3, .flac...)',
          ko: '오디오/비디오 파일 선택 (.m4a, .mp4, .mp3, .flac...)',
        }),
      });
      const fileList = Array.isArray(selected)
        ? selected.filter((p): p is string => typeof p === 'string' && p.trim().length > 0)
        : [];
      if (fileList.length === 0) return;

      const t0 = performance.now();
      addSavedLocalFiles(fileList);
      const scanned = await invoke<Track[]>('scan_music_files', { filePaths: fileList });
      const elapsed = ((performance.now() - t0) / 1000).toFixed(2);
      setTracks(prev => deduplicateTracks([...scanned, ...prev]));
      setCurrentView('local');
      const scrollPane = document.querySelector('main .overflow-y-auto');
      if (scrollPane) {
        scrollPane.scrollTop = 0;
      }
      showNotification(getTranslation(language, 'toast.folderScanned', { count: scanned.length, time: elapsed }));
    } catch (err) {
      showNotification(`Lỗi: ${err}`);
    }
  };

  const executeDownloadTrack = async (
    track: Track,
    mode: DownloadFormatMode = 'audio',
    quality: DownloadVideoQuality = 'auto'
  ): Promise<'downloaded' | 'skipped' | 'failed'> => {
    const isWeb = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    const effectiveMode: DownloadFormatMode = canTrackDownloadVideo(track) ? mode : 'audio';
    const localState = getTrackLocalDownloadState(track, tracksRef.current);

    if (!isWeb && track.source === 'local') {
      showNotification(getTranslation(language, 'download.alreadyLocal'));
      return 'skipped';
    }

    if (effectiveMode !== 'video') {
      const alreadyInWebOffline =
        isWeb &&
        tracksRef.current.some(
          lt =>
            lt.source === 'local' &&
            (lt.path_or_url?.startsWith('indexeddb://') || lt.path_or_url?.startsWith('blob:')) &&
            (lt.id === track.id ||
              lt.id === `local_${track.id}` ||
              (lt.title.trim().toLowerCase() === track.title.trim().toLowerCase() &&
                lt.artist.trim().toLowerCase() === track.artist.trim().toLowerCase()))
        );
      if (alreadyInWebOffline || (!isWeb && localState.hasLocalAudio)) {
        showNotification(getTranslation(language, 'download.alreadyLocal'));
        return 'skipped';
      }
    }

    if (downloadingTrackIdsRef.current.has(track.id)) return 'skipped';
    downloadingTrackIdsRef.current.add(track.id);
    setDownloadingTrackIds(prev => new Set(prev).add(track.id));
    showNotification(
      effectiveMode === 'video'
        ? `⏳ ${pickLang(language, {
            vi: `Đang tải Video MP4${quality === 'auto' ? '' : ` ${quality}p`}: ${track.title}`,
            en: `Downloading MP4 Video${quality === 'auto' ? '' : ` ${quality}p`}: ${track.title}`,
            ja: `MP4動画をダウンロード中${quality === 'auto' ? '' : `（${quality}p）`}: ${track.title}`,
            zh: `正在下载 MP4 视频${quality === 'auto' ? '' : ` ${quality}p`}: ${track.title}`,
            ko: `MP4 비디오 다운로드 중${quality === 'auto' ? '' : ` ${quality}p`}: ${track.title}`,
          })}`
        : `⏳ ${getTranslation(language, 'download.downloading')}: ${track.title}`
    );

    let outcome: 'downloaded' | 'failed' = 'downloaded';
    try {
      const normTitle = track.title.trim().toLowerCase();
      const normArtist = track.artist.trim().toLowerCase();
      const inheritedCover =
        track.cover_art ||
        tracksRef.current.find(
          t =>
            Boolean(t.cover_art) &&
            t.title.trim().toLowerCase() === normTitle &&
            t.artist.trim().toLowerCase() === normArtist
        )?.cover_art;
      const trackToDownload = inheritedCover && !track.cover_art
        ? { ...track, cover_art: inheritedCover }
        : track;

      const rawSavedTrack = await invoke<Track>('download_track', {
        track: trackToDownload,
        targetDir: downloadFolder || null,
        mode: effectiveMode,
        maxHeight: effectiveMode === 'video' ? getDownloadVideoMaxHeight(quality) : null,
      });
      const savedTrack = {
        ...rawSavedTrack,
        ...(!rawSavedTrack.cover_art && trackToDownload.cover_art
          ? { cover_art: trackToDownload.cover_art }
          : {}),
        source_url:
          track.source !== 'local' ? track.path_or_url : track.source_url || null,
      };

      // Crucial fix: Mark the online track as downloaded in-place so its row in the current table remains intact,
      // and prepend savedTrack so it's instantly visible under "Nhạc trên máy" without breaking track tables!
      setTracks(prev => {
        const updated = prev.map(t => {
          if (
            t.id === track.id ||
            (t.path_or_url && t.path_or_url === track.path_or_url) ||
            (t.title.trim().toLowerCase() === track.title.trim().toLowerCase() &&
             t.artist.trim().toLowerCase() === track.artist.trim().toLowerCase())
          ) {
            return { ...t, is_downloaded: true };
          }
          return t;
        });

        const remaining = updated.filter(
          t => t.id !== savedTrack.id && (!savedTrack.path_or_url || t.path_or_url !== savedTrack.path_or_url)
        );
        const nextTracks = [savedTrack, ...remaining];
        tracksRef.current = nextTracks;
        return nextTracks;
      });

      setPlayedOnlineTracks(prev => {
        const next = markPlayedOnlineTrackDownloaded(prev, track);
        if (next !== prev) {
          playedOnlineTracksRef.current = next;
          savePlayedOnlineTracks(next);
        }
        return next;
      });

      // Also mark the track as downloaded inside any user albums containing it
      setAlbums(prev => {
        let changed = false;
        const normTitle = track.title.trim().toLowerCase();
        const normArtist = track.artist.trim().toLowerCase();
        const updated = prev.map(album => {
          let albumChanged = false;
          const nextTracks = (album.tracks || []).map(t => {
            if (
              t.id === track.id ||
              t.id === savedTrack.id ||
              (t.path_or_url && (t.path_or_url === track.path_or_url || t.path_or_url === savedTrack.path_or_url)) ||
              (t.title.trim().toLowerCase() === normTitle && t.artist.trim().toLowerCase() === normArtist)
            ) {
              if (!t.is_downloaded) {
                albumChanged = true;
                changed = true;
                return { ...t, is_downloaded: true };
              }
            }
            return t;
          });
          return albumChanged ? { ...album, tracks: nextTracks } : album;
        });
        if (changed) {
          persistAlbumsForUser(currentUserRef.current?.id, updated);
        }
        return changed ? updated : prev;
      });

      // If the online track was in favorites, also add the savedTrack ID to favorites
      if (favorites.has(track.id)) {
        setFavorites(prev => new Set(prev).add(savedTrack.id));
        invoke('db_add_favorite', { trackId: savedTrack.id }).catch(() => {});
      }

      // If this was the playing track, mark it as downloaded without mutating active player stream
      if (
        currentTrackRef.current?.id === track.id ||
        (currentTrackRef.current?.path_or_url && currentTrackRef.current.path_or_url === track.path_or_url) ||
        (currentTrackRef.current?.title.trim().toLowerCase() === track.title.trim().toLowerCase() &&
         currentTrackRef.current?.artist.trim().toLowerCase() === track.artist.trim().toLowerCase())
      ) {
        const updatedCurrent: Track = {
          ...currentTrackRef.current,
          is_downloaded: true,
        };
        currentTrackRef.current = updatedCurrent;
        setCurrentTrack(updatedCurrent);
      }

      showNotification(`✅ ${getTranslation(language, 'download.downloadSuccess', { title: savedTrack.title })}`);
    } catch (err) {
      outcome = 'failed';
      showNotification(`❌ ${getTranslation(language, 'download.downloadError', { error: String(err) })}`);
    } finally {
      downloadingTrackIdsRef.current.delete(track.id);
      setDownloadingTrackIds(prev => {
        const next = new Set(prev);
        next.delete(track.id);
        return next;
      });
    }
    return outcome;
  };

  const handleDownloadTrack = async (track: Track) => {
    const isWeb = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    if (downloadingTrackIdsRef.current.has(track.id)) return;
    if (!isWeb && track.source === 'local') {
      // Local tracks can always be re-downloaded as an MP4 from their matching
      // YouTube source (e.g. to pick another resolution) when one is found.
      const normTitle = (track.title || '').trim().toLowerCase();
      const normArtist = (track.artist || '').trim().toLowerCase();
      let ytMatch: Track | null = null;
      for (const alb of albums) {
        const hit = (alb.tracks || []).find(
          t =>
            t.source === 'youtube' &&
            (t.title || '').trim().toLowerCase() === normTitle &&
            (!normArtist || (t.artist || '').trim().toLowerCase() === normArtist)
        );
        if (hit) {
          ytMatch = hit;
          break;
        }
      }
      if (!ytMatch) {
        const query = [track.title, track.artist].filter(Boolean).join(' ').trim();
        const found = query
          ? await invoke<SearchResult[]>('search_online', { query, source: 'youtube' }).catch(() => [] as SearchResult[])
          : [];
        const first = Array.isArray(found) ? found[0] : null;
        if (first?.url_or_id) {
          ytMatch = {
            id: first.url_or_id,
            title: track.title,
            artist: track.artist || first.artist,
            album: track.album || first.album || 'YouTube',
            duration_secs: track.duration_secs || first.duration_secs || 0,
            path_or_url: first.url_or_id,
            cover_art: track.cover_art || first.thumbnail || null,
            source: 'youtube',
          };
        }
      }
      if (!ytMatch) {
        showNotification(
          pickLang(language, {
            vi: 'Không tìm thấy video YouTube tương ứng để tải file MP4.',
            en: 'No matching YouTube video was found to download an MP4 file.',
            ja: 'MP4をダウンロードできる対応YouTube動画が見つかりませんでした。',
            zh: '未找到可下载 MP4 的对应 YouTube 视频。',
            ko: 'MP4를 다운로드할 수 있는 해당 YouTube 동영상을 찾지 못했습니다.',
          })
        );
        return;
      }
      setPendingDownloadTarget({ kind: 'track', track: ytMatch, defaultMode: 'video' });
      return;
    }
    const reDownloadVideo =
      canTrackDownloadVideo(track) &&
      getTrackLocalDownloadState(track, tracksRef.current).hasLocalVideo;
    setPendingDownloadTarget({
      kind: 'track',
      track,
      ...(reDownloadVideo ? { defaultMode: 'video' as const } : {}),
    });
  };

  const handleRenameLocalTrack = (track: Track) => {
    if (track.source !== 'local') return;
    setRenameTrackTarget(track);
    setRenameTrackTitle(track.title);
    setRenameTrackArtist(track.artist || '');
  };

  const handleSubmitRenameLocalTrack = async (e: React.FormEvent) => {
    e.preventDefault();
    const track = renameTrackTarget;
    const newTitle = renameTrackTitle.trim();
    const newArtist = renameTrackArtist.trim();
    if (!track || !newTitle || renameTrackSaving) return;
    const unchanged = newTitle === track.title && newArtist === (track.artist || '').trim();
    setRenameTrackTarget(null);
    setRenameTrackTitle('');
    setRenameTrackArtist('');
    if (unchanged) return;
    setRenameTrackSaving(true);
    try {
      const saved = await invoke<{ title: string; artist: string }>('rename_local_track', {
        path: track.path_or_url,
        newTitle,
        newArtist: newArtist || null,
      });
      setTracks(prev =>
        prev.map(item =>
          item.id === track.id ? { ...item, title: saved.title, artist: saved.artist } : item
        )
      );
      setCurrentTrack(prev =>
        prev && prev.id === track.id
          ? { ...prev, title: saved.title, artist: saved.artist }
          : prev
      );
      setAlbums(prev => {
        const updated = prev.map(album => ({
          ...album,
          tracks: (album.tracks || []).map(item =>
            item.id === track.id
              ? { ...item, title: saved.title, artist: saved.artist }
              : item
          ),
        }));
        persistAlbumsForUser(currentUserRef.current?.id, updated);
        return updated;
      });
      showNotification(language === 'vi' ? 'Đã cập nhật thông tin bài hát.' : 'Track updated.');
    } catch (err: any) {
      showNotification(
        `${language === 'vi' ? 'Cập nhật thất bại: ' : 'Update failed: '}${String(err)}`
      );
    } finally {
      setRenameTrackSaving(false);
    }
  };

  const executeDownloadAlbum = async (
    album: UserAlbum,
    selectedTracks: Track[],
    mode: DownloadFormatMode = 'audio',
    quality: DownloadVideoQuality = 'auto'
  ) => {
    const cleanSelected = deduplicateTracks(selectedTracks || []);
    const isWeb = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    const tracksToDownload = cleanSelected.filter((t) => {
      if (!isWeb && t.source === 'local') return false;
      const trackMode = canTrackDownloadVideo(t) ? mode : 'audio';
      // Video mode re-downloads selected MP4s so the user can switch resolution.
      if (trackMode === 'video') return true;
      const state = getTrackLocalDownloadState(t, tracksRef.current);
      return !state.hasLocalAudio;
    });

    if (tracksToDownload.length === 0) {
      showNotification(
        mode === 'video'
          ? pickLang(language, {
              vi: 'Các bài hát đã chọn đều đã có sẵn trên máy!',
              en: 'All selected tracks are already saved on your device!',
              ja: '選択した曲はすべて保存済みです！',
              zh: '所选曲目已全部保存在设备中！',
              ko: '선택한 트랙이 모두 기기에 저장되어 있습니다!',
            })
          : language === 'vi'
          ? 'Toàn bộ bài hát đã chọn đều đã được tải về máy!'
          : 'All selected songs are already downloaded!'
      );
      return;
    }

    cancelledAlbumIdsRef.current.delete(album.id);
    setDownloadingAlbumId(album.id);

    showNotification(`⏳ ${language === 'vi' ? `Bắt đầu tải ${tracksToDownload.length} bài hát trong album "${album.title}"...` : `Starting download of ${tracksToDownload.length} tracks in album "${album.title}"...`}`);

    let downloadedCount = 0;
    let skippedCount = 0;
    const failedTitles: string[] = [];
    let wasCancelled = false;

    try {
      for (const track of tracksToDownload) {
        if (cancelledAlbumIdsRef.current.has(album.id)) {
          wasCancelled = true;
          break;
        }
        const trackMode = canTrackDownloadVideo(track) ? mode : 'audio';
        const outcome = await executeDownloadTrack(track, trackMode, quality);
        if (outcome === 'downloaded') {
          downloadedCount++;
        } else if (outcome === 'skipped') {
          skippedCount++;
        } else {
          failedTitles.push(track.title);
        }
        if (cancelledAlbumIdsRef.current.has(album.id)) {
          wasCancelled = true;
          break;
        }
      }
    } finally {
      cancelledAlbumIdsRef.current.delete(album.id);
      setDownloadingAlbumId(prev => (prev === album.id ? null : prev));
    }

    if (wasCancelled) {
      showNotification(`🛑 ${language === 'vi' ? `Đã dừng tải album "${album.title}" (${downloadedCount}/${tracksToDownload.length} bài).` : `Stopped downloading album "${album.title}" (${downloadedCount}/${tracksToDownload.length} tracks).`}`);
    } else if (failedTitles.length > 0) {
      const failedPreview = failedTitles.slice(0, 3).join(', ');
      const moreCount = failedTitles.length - Math.min(3, failedTitles.length);
      showNotification(
        `⚠️ ${language === 'vi'
          ? `Đã tải ${downloadedCount}/${tracksToDownload.length} ${mode === 'video' ? 'video MP4' : 'bài'} trong album "${album.title}". ${failedTitles.length} bài lỗi: ${failedPreview}${moreCount > 0 ? ` (+${moreCount})` : ''}`
          : `Downloaded ${downloadedCount}/${tracksToDownload.length} ${mode === 'video' ? 'MP4 videos' : 'tracks'} in album "${album.title}". ${failedTitles.length} failed: ${failedPreview}${moreCount > 0 ? ` (+${moreCount})` : ''}`}`
      );
    } else {
      showNotification(`✅ ${language === 'vi' ? `Hoàn tất tải xuống ${downloadedCount} ${mode === 'video' ? 'video MP4' : 'bài'}${skippedCount > 0 ? ` (bỏ qua ${skippedCount} bài đã có sẵn)` : ''} trong album "${album.title}"!` : `Successfully downloaded ${downloadedCount} ${mode === 'video' ? 'MP4 videos' : 'tracks'}${skippedCount > 0 ? ` (${skippedCount} already saved were skipped)` : ''} in album "${album.title}"!`}`);
    }
  };

  const handleDownloadAlbum = (album: UserAlbum) => {
    const cleanTracks = deduplicateTracks(album.tracks || []);
    if (cleanTracks.length === 0) {
      showNotification(
        pickLang(language, {
          vi: 'Album này chưa có bài hát nào để tải xuống.',
          en: 'This album has no tracks to download.',
          ja: 'このアルバムにはダウンロードする曲がありません。',
          zh: '该专辑暂无可下载的歌曲。',
          ko: '이 앨범에는 다운로드할 곡이 없습니다.',
        })
      );
      return;
    }
    setPendingDownloadTarget({ kind: 'album', album, tracks: cleanTracks });
  };

  const handleCancelDownloadAlbum = (albumId: string) => {
    cancelledAlbumIdsRef.current.add(albumId);
    setDownloadingAlbumId(prev => (prev === albumId ? null : prev));
    showNotification(language === 'vi' ? '🛑 Đang hủy hàng đợi tải album...' : '🛑 Stopping album download queue...');
  };

  const handleChangeDownloadFolder = async () => {
    try {
      const selected = await open({
        directory: true,
        multiple: false,
        title: getTranslation(language, 'download.folderSetting'),
      });
      if (selected && typeof selected === 'string') {
        setDownloadFolder(selected);
        localStorage.setItem('spytify_download_folder', selected);
        showNotification(`📁 Đã đổi thư mục lưu nhạc: ${selected}`);
        try {
          const scanned = await invoke<Track[]>('scan_music_folder', { folderPath: selected });
          if (scanned && scanned.length > 0) {
            setTracks(prev => deduplicateTracks([...scanned, ...prev]));
          }
        } catch {}
      }
    } catch (e) {
      console.error(e);
    }
  };

  const handleOpenDownloadFolder = async () => {
    try {
      const target = downloadFolder || (await invoke<string>('get_default_download_directory'));
      await invoke('open_allowed_directory', { path: target });
    } catch (e) {
      showNotification(`Không mở được thư mục: ${e}`);
    }
  };

  const handleSearchOnline = async (query: string, source: string): Promise<SearchResult[]> => {
    try { return await invoke<SearchResult[]>('search_online', { query, source }); }
    catch { return []; }
  };

  const convertSearchResultToTrack = (result: SearchResult): Track => {
    const cleaned = result.source === 'youtube'
      ? cleanTrackMetadata(result.title, result.artist)
      : { title: result.title, artist: result.artist };
    const safeUrl = result.url_or_id.replace(/[^a-zA-Z0-9_-]/g, '_');
    const deterministicId = `${result.source}_${safeUrl}`;

    const existing = tracks.find(
      t =>
        t.id === deterministicId ||
        (Boolean(result.url_or_id) && t.path_or_url === result.url_or_id)
    );

    return existing || {
      id: deterministicId,
      title: cleaned.title,
      artist: cleaned.artist,
      album: result.album,
      duration_secs: result.duration_secs,
      path_or_url: result.url_or_id,
      cover_art: result.thumbnail,
      source: result.source,
      is_live: result.is_live ?? null,
    };
  };

  const handlePlaySearchResult = (result: SearchResult, allResults?: SearchResult[]) => {
    if (allResults && allResults.length > 0) {
      lastSearchResultsRef.current = allResults;
    }
    const track = convertSearchResultToTrack(result);

    activeQueueContextRef.current = currentView;
    setActiveQueueContext(currentView);
    setCustomQueueTitle(null);

    // When picking a track from Search, never dump unrelated keyword videos into activeQueue;
    // keep same-artist music hits (if any) and clear preloaded alternatives so Smart DJ fetches
    // genuine same-artist & same-genre songs.
    let queueFromResults: Track[] = [track];
    const allowLong = isLongFormMusicTrack(track) || (track.duration_secs || 0) > 600;
    if (currentView === 'search') {
      if (allResults && allResults.length > 1) {
        const sameArtistHits = allResults
          .filter(r =>
            r.url_or_id !== track.path_or_url &&
            isLikelyMusicTrack(r, { allowLongDuration: allowLong }) &&
            isSameArtistName(track.artist, r.artist)
          )
          .slice(0, 5)
          .map(convertSearchResultToTrack);
        queueFromResults = deduplicateTracks([track, ...sameArtistHits]);
      }
      preloadedNextTrackRef.current = null;
      setPreloadedNextTrack(null);
      preloadedAlternativesRef.current = [];
      setPreloadedAlternatives([]);
    } else if (allResults && allResults.length > 1) {
      const allConverted: Track[] = allResults
        .map(r => {
          const safeUrl = r.url_or_id.replace(/[^a-zA-Z0-9_-]/g, '_');
          const deterministicId = `${r.source}_${safeUrl}`;
          const existing = tracks.find(
            t =>
              t.id === deterministicId ||
              (Boolean(r.url_or_id) && t.path_or_url === r.url_or_id)
          );
          return existing || {
            id: deterministicId,
            title: r.title,
            artist: r.artist,
            album: r.album || 'Top Hits',
            duration_secs: r.duration_secs || 210,
            path_or_url: r.url_or_id,
            cover_art: r.thumbnail,
            source: r.source,
          };
        })
        .filter(t => t.id === track.id || isLikelyMusicTrack(t, { allowLongDuration: allowLong }));

      queueFromResults = allConverted.length > 0 ? allConverted : [track];
      const curIndex = queueFromResults.findIndex(
        t => t.id === track.id || t.path_or_url === track.path_or_url
      );
      const nextIdx = curIndex >= 0 ? (curIndex + 1) % queueFromResults.length : 0;
      preloadedNextTrackRef.current = queueFromResults[nextIdx];
      setPreloadedNextTrack(queueFromResults[nextIdx]);
      preloadedAlternativesRef.current = queueFromResults.slice(nextIdx + 1, nextIdx + 11);
      setPreloadedAlternatives(queueFromResults.slice(nextIdx + 1, nextIdx + 11));
    }
    activeQueueRef.current = queueFromResults;
    setActiveQueue(queueFromResults);

    playTrackInternal(track);
  };

  const handlePlayArtistMix = (mix: ArtistMix, startTrackOrIndex: SearchResult | number = 0) => {
    if (!mix.tracks || mix.tracks.length === 0) return;

    // Chuyển toàn bộ danh sách bài trong Album Mix sang Track[] giữ nguyên 100% thứ tự với videoId sạch sẽ
    const albumTracks: Track[] = mix.tracks.map((r) => {
      const rawId = (r.url_or_id || '').trim();
      let cleanVid = rawId;
      if (cleanVid.includes('watch?v=')) cleanVid = cleanVid.split('watch?v=')[1].split('&')[0];
      if (cleanVid.includes('youtu.be/')) cleanVid = cleanVid.split('youtu.be/')[1].split('?')[0];
      if (cleanVid.startsWith('yt_')) cleanVid = cleanVid.replace('yt_', '');

      const deterministicId = `youtube_${cleanVid.replace(/[^a-zA-Z0-9_-]/g, '_')}`;

      return {
        id: deterministicId,
        title: r.title,
        artist: r.artist,
        album: r.album || mix.title,
        duration_secs: r.duration_secs || 180,
        path_or_url: cleanVid,
        cover_art: r.thumbnail || mix.cover_art,
        source: r.source || 'youtube',
      };
    });

    let targetIndex = 0;
    if (typeof startTrackOrIndex === 'number') {
      targetIndex = Math.max(0, Math.min(startTrackOrIndex, albumTracks.length - 1));
    } else {
      const foundIdx = albumTracks.findIndex(
        t => t.path_or_url === startTrackOrIndex.url_or_id ||
             t.title.trim().toLowerCase() === startTrackOrIndex.title.trim().toLowerCase()
      );
      if (foundIdx !== -1) targetIndex = foundIdx;
    }

    const currentTrackToPlay = albumTracks[targetIndex];

    // Cài đặt hàng đợi chuẩn xác cho Album nghệ sĩ
    activeQueueRef.current = albumTracks;
    setActiveQueue(albumTracks);
    activeQueueContextRef.current = 'artist_mix';
    setActiveQueueContext('artist_mix');
    setCustomQueueTitle(mix.title ? `Album Mix: ${mix.title}` : null);

    // Khởi tạo preloaded next track là bài tiếp theo trong album
    const nextIdx = (targetIndex + 1) % albumTracks.length;
    preloadedNextTrackRef.current = albumTracks[nextIdx];
    setPreloadedNextTrack(albumTracks[nextIdx]);
    preloadedAlternativesRef.current = albumTracks.slice(nextIdx + 1, nextIdx + 11);
    setPreloadedAlternatives(albumTracks.slice(nextIdx + 1, nextIdx + 11));

    playTrackInternal(currentTrackToPlay);
    showNotification(`▶ Đang phát Album Mix: ${mix.title} • Bài ${targetIndex + 1}/${albumTracks.length}`);
  };

  const localCount = tracks.filter(t => t.source === 'local').length;

  // Heavy memoized views (HomeTrendingView & co.) must not re-render on every
  // playback-clock tick. Pass stable wrappers that always call the latest
  // handler implementations through refs.
  const latestViewHandlersRef = useRef({
    toggleFavorite: handleToggleFavorite,
    playSearchResult: handlePlaySearchResult,
    playArtistMix: handlePlayArtistMix,
    saveArtistMixAsAlbum: handleSaveArtistMixAsAlbum,
    displayedTracks,
  });
  latestViewHandlersRef.current = {
    toggleFavorite: handleToggleFavorite,
    playSearchResult: handlePlaySearchResult,
    playArtistMix: handlePlayArtistMix,
    saveArtistMixAsAlbum: handleSaveArtistMixAsAlbum,
    displayedTracks,
  };
  // Album/library views need the merged catalogue list; dedupe is expensive, so
  // only recompute it when one of the sources actually changes. In the native
  // build the merge runs in Rust (models::Track) and falls back to the JS
  // implementation for the web build.
  const [combinedAvailableTracks, setCombinedAvailableTracks] = useState<Track[]>([]);
  useEffect(() => {
    const raw = [...tracks, ...playedOnlineTracks, ...displayedTracks];
    const runJsFallback = () => setCombinedAvailableTracks(deduplicateTracks(raw));
    const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
    if (!canInvoke) {
      runJsFallback();
      return;
    }
    let cancelled = false;
    invoke<Track[]>('dedupe_tracks', { tracks: raw, preferLocal: false })
      .then(result => {
        if (!cancelled) setCombinedAvailableTracks(result);
      })
      .catch(() => {
        if (!cancelled) runJsFallback();
      });
    return () => {
      cancelled = true;
    };
  }, [tracks, playedOnlineTracks, displayedTracks]);

  const stableOpenAuth = useCallback(() => setIsAuthModalOpen(true), []);
  const stableToggleSmartDj = useCallback(() => setSmartDjEnabled(p => !p), []);
  const stableHomeHandlers = useMemo(
    () => ({
      onPlaySearchResult: (result: SearchResult, allResults?: SearchResult[]) =>
        latestViewHandlersRef.current.playSearchResult(result, allResults),
      onToggleFavorite: (id: string) => {
        const snapshot = latestViewHandlersRef.current;
        const track =
          snapshot.displayedTracks.find(x => x.id === id) || {
            id,
            title: 'Bài hát',
            artist: 'Nghệ sĩ',
            album: 'Spytify',
            duration_secs: 180,
            path_or_url: '',
            source: 'youtube' as const,
          };
        void snapshot.toggleFavorite(track);
      },
      onPlayArtistMix: (mix: ArtistMix, start: SearchResult | number = 0) =>
        latestViewHandlersRef.current.playArtistMix(mix, start),
      onSaveArtistMixAsAlbum: (mix: ArtistMix) =>
        latestViewHandlersRef.current.saveArtistMixAsAlbum(mix),
      onNavigateToAlbums: () => setCurrentView('albums'),
      onAddToAlbum: (track: Track) => {
        setTrackToAddToAlbum(track);
        setIsAddToAlbumModalOpen(true);
      },
    }),
    []
  );

  // Stable callbacks so the memoised title bar skips App re-renders unless its
  // own data changes (playback ticks, menus, chat state, ...).
  const titlebarActionsRef = useRef({
    navigate: handleNavigateView,
    updateLanguage: handleUpdateLanguage,
  });
  titlebarActionsRef.current.navigate = handleNavigateView;
  titlebarActionsRef.current.updateLanguage = handleUpdateLanguage;
  const stableTitlebarActions = useMemo(
    () => ({
      onOpenAuth: () => setIsAuthModalOpen(true),
      onOpenProfile: () => titlebarActionsRef.current.navigate('profile'),
      onOpenConnectModal: () => setIsConnectModalOpen(true),
      onOpenWebsite: () => openWebsite(),
      onOpenWhatsNew: () => setIsWhatsNewOpen(true),
      onLanguageChange: (lang: LanguageCode) => titlebarActionsRef.current.updateLanguage(lang),
    }),
    []
  );

  return (
    <div className="relative spytify-app-shell flex flex-col h-full w-full bg-[#060608] text-[#a0a0a0] overflow-hidden select-none font-sans pt-[env(safe-area-inset-top,0px)]">
      {liquidGlass && seasonalTheme !== 'christmas' && (
        <div className="spytify-liquid-backdrop" aria-hidden="true">
          <div className="spytify-liquid-orb spytify-liquid-orb--primary" />
          <div className="spytify-liquid-orb spytify-liquid-orb--secondary" />
          <div className="spytify-liquid-orb spytify-liquid-orb--accent" />
          {currentTrack?.cover_art && (
            <img
              src={currentTrack.cover_art}
              alt=""
              decoding="async"
              loading="lazy"
              className="spytify-liquid-cover-bleed"
            />
          )}
        </div>
      )}
      {seasonalTheme === 'christmas' && (
        <ChristmasOverlay
          themeMode={themeMode}
          showSnow={christmasSnowEnabled}
          snowMeltEnabled={christmasSnowMeltEnabled}
        />
      )}
      {listenTogetherGuest && (
        <div className="fixed top-12 left-1/2 -translate-x-1/2 z-[95] flex items-center gap-3 px-4 py-2 rounded-full bg-[#121212]/95 border border-white/15 shadow-2xl backdrop-blur-md text-xs text-zinc-100">
          <span className="inline-block w-2 h-2 rounded-full bg-emerald-400 animate-pulse" />
          <span className="font-medium truncate max-w-[240px]">
            {language === 'vi'
              ? `Đang cùng nghe với ${listenTogetherGuest.hostName}`
              : `Listening along with ${listenTogetherGuest.hostName}`}
          </span>
          <button
            type="button"
            onClick={() => {
              leaveListenRoom();
              setListenTogetherGuest(null);
            }}
            className="px-2.5 py-0.5 rounded-full bg-white/10 hover:bg-white/20 text-[11px] font-semibold text-white transition"
          >
            {language === 'vi' ? 'Rời phòng' : 'Leave'}
          </button>
        </div>
      )}
      {!listenTogetherGuest && listenTogetherHostGuestCount > 0 && (
        <div className="fixed top-12 left-1/2 -translate-x-1/2 z-[95] flex items-center gap-2.5 px-4 py-1.5 rounded-full bg-[#121212]/95 border border-emerald-500/30 shadow-2xl backdrop-blur-md text-xs text-zinc-100">
          <span className="inline-block w-2 h-2 rounded-full bg-emerald-400 animate-pulse" />
          <span className="font-medium">
            {language === 'vi'
              ? `🎧 ${listenTogetherHostGuestCount} người đang cùng nghe với bạn`
              : `🎧 ${listenTogetherHostGuestCount} listening along with you`}
          </span>
        </div>
      )}
      {/* iOS Safari Add-to-Home-Screen PWA Banner (iPhone & iPad) */}
      {showIosInstallBanner && (
        <div className="px-3 py-2 bg-[#12121e] border-b border-white/10 flex items-center justify-between gap-2 text-[11px] z-50 flex-shrink-0">
          <div className="flex items-center gap-2 min-w-0">
            <SpytifyBrandLogo
              accentColor={activeAccentColor}
              themeMode={themeMode}
              className="w-7 h-7 rounded-lg"
            />
            <p className="text-zinc-200 leading-tight truncate">
              {isWebSpyJamOnly ? (
                isIpadDevice ? (
                  <>Cài Spy Jam iPad: bấm <strong>Chia sẻ (⬆️)</strong> ở góc trên phải ➔ <strong>Thêm vào MH chính</strong></>
                ) : (
                  <>Cài Spy Jam iPhone: bấm <strong>Chia sẻ (⬆️)</strong> ➔ <strong>Thêm vào MH chính</strong></>
                )
              ) : isIpadDevice ? (
                <>Cài App iPad: bấm <strong>Chia sẻ (⬆️)</strong> ở góc trên phải ➔ <strong>Thêm vào MH chính</strong></>
              ) : (
                <>Cài App iPhone: bấm <strong>Chia sẻ (⬆️)</strong> ➔ <strong>Thêm vào MH chính</strong></>
              )}
            </p>
          </div>
          <button
            type="button"
            onClick={() => {
              setShowIosInstallBanner(false);
              try {
                localStorage.setItem('spytify_ios_pwa_dismissed', '1');
              } catch {}
            }}
            className="p-1 text-zinc-400 hover:text-white flex-shrink-0"
            aria-label="Close"
          >
            <X className="w-4 h-4" />
          </button>
        </div>
      )}

      {/* ─── SPOTIFY UNIFIED CUSTOM TITLEBAR (DESKTOP / TAURI FRAMELESS) ─── */}
      {!effectiveIsMiniBar && !isWebSpyJamOnly && (
        <CustomTitleBar
          currentView={currentView}
          onNavigateView={handleNavigateView}
          canGoBack={canGoBack}
          canGoForward={canGoForward}
          onGoBack={handleGoBack}
          onGoForward={handleGoForward}
          searchQuery={topSearchQuery}
          onSearchChange={handleTopSearchChange}
          currentUser={currentUser}
          onOpenAuth={stableTitlebarActions.onOpenAuth}
          onOpenProfile={stableTitlebarActions.onOpenProfile}
          onOpenConnectModal={stableTitlebarActions.onOpenConnectModal}
          isConnectHostActive={isConnectHostActive}
          isConnectClientActive={isConnectClientActive}
          language={language}
          onLanguageChange={stableTitlebarActions.onLanguageChange}
          themeMode={themeMode}
          isTauriApp={isTauriApp}
          onOpenWebsite={stableTitlebarActions.onOpenWebsite}
          accentColor={activeAccentColor}
          onOpenWhatsNew={isTauriApp ? stableTitlebarActions.onOpenWhatsNew : undefined}
        />
      )}

      {/* ─── DESKTOP FLOATING MINI PLAYER BAR (NO WINDOW TITLEBAR, FILLS ENTIRE SMALL WINDOW) ─── */}
      {effectiveIsMiniBar && (
        <div 
          className="fixed inset-0 w-full h-full z-[100] flex flex-col justify-between overflow-hidden bg-[#07070a] select-none"
          data-tauri-drag-region="true"
          style={{ WebkitAppRegion: 'drag' } as any}
        >
          <DesktopMiniBar
            currentTrack={currentTrack}
            isPlaying={isPlaying}
            duration={duration}
            onTogglePlay={handleTogglePlay}
            onPrev={handleUserPrev}
            onNext={handleUserNext}
            onSeek={handleSeek}
            onRestoreFull={handleRestoreFromDesktopMiniBar}
            onClose={handleCloseMiniBar}
            language={language}
            accentColor={activeAccentColor}
            volume={volume}
            onVolumeChange={handleVolumeChange}
            unreadCount={communityUnreadCount}
            incomingVoiceInvite={primaryBgVoiceInvite}
            onAcceptVoiceInvite={() => handleAcceptBgVoiceInvite()}
            onDeclineVoiceInvite={() => handleDeclineBgVoiceInvite()}
            socialToast={bgSocialToast}
            onClickSocialToast={handleOpenCommunityFromToast}
            onDismissSocialToast={() => setBgSocialToast(null)}
          />
        </div>
      )}

      {/* Spy Minimalist Discord-style Startup Screen */}
      {!isTrayMode && showSplash && (
        <SplashScreen
          onFinish={() => setShowSplash(false)}
          themeMode={themeMode}
          seasonalTheme={seasonalTheme}
          liquidGlass={liquidGlass}
          accentColor={activeAccentColor}
          isSpyJamOnly={isWebSpyJamOnly}
        />
      )}

      {/* ─── NEXT TRACK POPUP (SMOOTH PLAYBACK FLOATING WIDGET) ── */}
      {!isWebSpyJamOnly && isNextTrackPopupVisible && (
        <div 
          ref={nextTrackPopupCallbackRef}
          className={`fixed left-2.5 right-2.5 sm:left-auto z-50 p-2.5 sm:p-3.5 rounded-2xl border shadow-2xl flex flex-col gap-2 sm:gap-2.5 transition-all duration-300 max-h-[55vh] sm:max-h-none overflow-y-auto ${
            themeMode === 'light' ? 'bg-white/98' : 'bg-[#0c0c14]/98'
          } ${
            isPlayerBarMinimized
              ? 'bottom-[calc(100px+env(safe-area-inset-bottom,0px))] md:bottom-[34px]'
              : 'bottom-[calc(122px+env(safe-area-inset-bottom,0px))] md:bottom-[58px]'
          } sm:right-6 md:right-6 ${
            isNextTrackPopupCollapsed ? 'w-auto sm:w-80' : 'w-auto sm:w-88 max-w-full sm:max-w-[calc(100vw-3rem)]'
          }`}
          style={{
            borderColor: `${activeAccentColor}60`,
            boxShadow: themeMode === 'light'
              ? `0 12px 35px rgba(15, 23, 42, 0.14), 0 0 14px ${activeAccentColor}25`
              : `0 12px 35px rgba(0,0,0,0.8), 0 0 16px ${activeAccentColor}30`
          }}
        >
          {isNextTrackPopupCollapsed && nextTrackPopup ? (
            <div className="flex items-center justify-between gap-2.5">
              <div className="flex items-center gap-2 overflow-hidden flex-1">
                <span className="text-[10px] font-mono font-bold uppercase flex-shrink-0" style={{ color: activeAccentColor }}>
                  {currentTrack ? `⏭ ${getTranslation(language, 'popup.nextTrack')}:` : 'SMART DJ:'}
                </span>
                <span className="text-xs font-semibold text-white truncate" title={nextTrackPopup.title}>
                  {sanitizeTrackTitle(nextTrackPopup.title)}
                </span>
              </div>
              <div className="flex items-center gap-1 flex-shrink-0">
                <button
                  onClick={() => {
                    if ((!currentTrack || shouldNextBeNewDiscovery()) && preloadedNextTrackRef.current) {
                      playTrackInternal(preloadedNextTrackRef.current);
                    } else {
                      handleUserNext();
                    }
                  }}
                  className="p-1 text-[#888] hover:text-white cursor-pointer"
                  title={getTranslation(language, 'popup.playNow')}
                >
                  <Play className="w-3 h-3 fill-current" style={{ color: activeAccentColor }} />
                </button>
                <button
                  onClick={() => setIsNextTrackPopupCollapsed(false)}
                  className="p-1 text-[#888] hover:text-white cursor-pointer"
                  title={getTranslation(language, 'popup.expand')}
                >
                  <ChevronUp className="w-3.5 h-3.5" />
                </button>
                <button
                  onClick={handleToggleNextTrackPopupEnabled}
                  className="p-1 text-[#666] hover:text-white cursor-pointer text-xs leading-none"
                  title={getTranslation(language, 'popup.close')}
                >
                  ✕
                </button>
              </div>
            </div>
          ) : (isAiLoadingNext && !nextTrackPopup) ? (
            <div className="flex flex-col gap-2.5 py-1">
              <style>{`
                @keyframes spytifyPopupPulse {
                  0%, 100% { transform: scale(1) translateY(0px); }
                  50% { transform: scale(1.08) translateY(-3px); }
                }
              `}</style>
              {/* Header */}
              <div className="flex items-center justify-between border-b border-[#1c1c28] pb-1.5">
                <span className="text-[10px] font-mono font-bold uppercase tracking-wider flex items-center gap-1.5" style={{ color: activeAccentColor }}>
                  <Sparkles className="w-3.5 h-3.5 animate-pulse" />
                  {getTranslation(language, 'popup.aiAnalyzing')}
                </span>
                <button 
                  onClick={handleToggleNextTrackPopupEnabled}
                  className="text-[#666] hover:text-white transition-colors cursor-pointer text-xs p-1 leading-none"
                  title={getTranslation(language, 'popup.close')}
                >
                  ✕
                </button>
              </div>

              {/* Spy Logo Breathing Glow Box & Analyzing Text */}
              <div className="flex flex-col items-center justify-center py-2.5 select-none">
                <div
                  style={{
                    animation: 'spytifyPopupPulse 1.2s ease-in-out infinite',
                    filter: `drop-shadow(0 4px 16px ${activeAccentColor}80)`,
                  }}
                >
                  <SpytifyBrandLogo
                    accentColor={activeAccentColor}
                    themeMode={themeMode}
                    className="w-12 h-12 rounded-2xl"
                  />
                </div>
                <p className="mt-2 text-xs font-semibold text-white animate-pulse">
                  {getTranslation(language, 'popup.findingRelated')}
                </p>
                <p className="text-[10px] font-mono text-[#888899] mt-0.5 truncate max-w-[220px]">
                  {currentTrack?.title} • {currentTrack?.artist}
                </p>
              </div>

              {/* Shimmer Skeleton Placeholder */}
              <div className="space-y-2 p-2 rounded-xl bg-[#121212]/60 border border-[#1e1e2c]">
                <div className="flex items-center gap-2">
                  <div className="w-8 h-8 rounded-lg bg-[#20202e] animate-pulse flex-shrink-0" />
                  <div className="flex-1 space-y-1.5">
                    <div className="h-2.5 w-4/5 bg-[#252536] rounded-full animate-pulse" />
                    <div className="h-2 w-2/5 bg-[#1b1b26] rounded-full animate-pulse" />
                  </div>
                </div>
              </div>
            </div>
          ) : nextTrackPopup ? (
            <>
              {/* Header */}
              <div className="flex items-center justify-between border-b border-[#1c1c28] pb-1.5">
                <div className="flex items-center gap-2">
                  <span className="text-[10px] font-mono font-bold uppercase tracking-wider flex items-center gap-1.5" style={{ color: activeAccentColor }}>
                    <span className="animate-pulse flex items-center">{currentTrack ? '⏭' : <Sparkles className="w-3 h-3 inline" />}</span>{' '}
                    {currentTrack ? getTranslation(language, 'popup.nextTrack') : getTranslation(language, 'popup.aiMixRecommend')}
                  </span>
                  {nextTrackPopup.isCountdown && typeof nextTrackPopup.remainingSecs === 'number' && (
                    <span 
                      className="text-[9px] font-mono px-1.5 py-0.5 rounded font-bold"
                      style={{ backgroundColor: `${activeAccentColor}25`, color: activeAccentColor }}
                    >
                      {getTranslation(language, 'popup.startsIn')} ~{nextTrackPopup.remainingSecs}s
                    </span>
                  )}
                </div>
                <div className="flex items-center gap-1">
                  <button 
                    onClick={() => setIsNextTrackPopupCollapsed(true)}
                    className="text-[#888] hover:text-white transition-colors cursor-pointer p-1"
                    title={getTranslation(language, 'popup.collapse')}
                  >
                    <ChevronDown className="w-3.5 h-3.5" />
                  </button>
                  <button 
                    onClick={handleToggleNextTrackPopupEnabled}
                    className="text-[#666] hover:text-white transition-colors cursor-pointer text-xs p-1 leading-none"
                    title={getTranslation(language, 'popup.close')}
                  >
                    ✕
                  </button>
                </div>
              </div>

              {/* Main Next Track Card */}
              <div className="flex items-center gap-2.5 p-2 rounded-xl bg-[#141414] border border-[#222230]">
                <div className="w-10 h-10 rounded-lg overflow-hidden bg-[#181824] flex-shrink-0 border border-[#2a2a38]">
                  {nextTrackPopup.thumbnail ? (
                    <img 
                      src={optimizeThumbnailUrl(nextTrackPopup.thumbnail)} 
                      alt={nextTrackPopup.title}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e, nextTrackPopup.thumbnail)}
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
                <div className="flex-1 overflow-hidden">
                  <p className="text-xs font-bold text-white truncate" title={nextTrackPopup.title}>
                    {sanitizeTrackTitle(nextTrackPopup.title)}
                  </p>
                  <p className="text-[11px] text-[#8e8e9f] truncate">
                    {nextTrackPopup.artist}
                  </p>
                  <span className="text-[9px] font-mono text-[#777] uppercase">
                    {nextTrackPopup.source} • {nextTrackPopup.modeLabel}
                  </span>
                </div>
                <button
                  onClick={() => {
                    if ((!currentTrack || shouldNextBeNewDiscovery()) && preloadedNextTrackRef.current) {
                      playTrackInternal(preloadedNextTrackRef.current);
                    } else {
                      handleUserNext();
                    }
                  }}
                  style={{
                    backgroundColor: activeAccentColor,
                    color: getContrastTextColor(activeAccentColor),
                  }}
                  className="w-8 h-8 rounded-lg hover:scale-105 active:scale-95 transition-transform flex-shrink-0 cursor-pointer shadow-sm flex items-center justify-center border border-white/20"
                  title={getTranslation(language, 'popup.playNow')}
                >
                  <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                </button>
              </div>

              {/* Alternatives / Similar Genre Recommendations */}
              {nextTrackPopup.alternatives && nextTrackPopup.alternatives.length > 0 && (
                <div className="space-y-1 pt-0.5">
                  <div className="flex items-center justify-between text-[10px] font-mono font-bold text-[#888899]">
                    <span>{getTranslation(language, 'popup.sameGenre')}</span>
                    <span className="text-[9px] text-[#555]">{getTranslation(language, 'popup.clickToChoose')}</span>
                  </div>
                  <div className="space-y-1 max-h-[44px] overflow-y-auto [scrollbar-width:none] [-ms-overflow-style:none] [&::-webkit-scrollbar]:hidden">
                    {nextTrackPopup.alternatives.map((alt) => (
                      <div
                        key={alt.id}
                        onClick={() => {
                          playTrackInternal(alt);
                        }}
                        className="p-1.5 rounded-lg bg-[#0e0e0e] hover:bg-[#181824] border border-[#1a1a26] hover:border-[#2e2e42] transition-colors flex items-center gap-2 cursor-pointer group"
                      >
                        <div className="w-7 h-7 rounded overflow-hidden bg-[#161616] flex-shrink-0 relative">
                          {alt.cover_art ? (
                            <img 
                              src={optimizeThumbnailUrl(alt.cover_art, alt.path_or_url || alt.id)} 
                              alt={alt.title}
                              referrerPolicy="no-referrer"
                              onError={(e) => handleImageError(e, alt.path_or_url || alt.id)}
                              loading="lazy"
                              decoding="async"
                              className="w-full h-full object-cover" 
                            />
                          ) : (
                            <div className="w-full h-full flex items-center justify-center text-[#555]">
                              <Music className="w-3 h-3" />
                            </div>
                          )}
                          <div className="absolute inset-0 bg-black/40 flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity">
                            <Play className="w-2.5 h-2.5 fill-current text-white" />
                          </div>
                        </div>
                        <div className="flex-1 overflow-hidden">
                          <p className="text-[11px] font-semibold text-white truncate group-hover:text-white" title={alt.title}>
                            {alt.title}
                          </p>
                          <p className="text-[9px] text-[#777] truncate font-mono">
                            {alt.artist} • <span className="uppercase">{alt.source}</span>
                          </p>
                        </div>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </>
          ) : null}
        </div>
      )}
      {/* Toast Notification — Minimal Monochrome */}
      {!isTrayMode && statusMessage && (
        <div
          className={`fixed ${
            isWebSpyJamOnly
              ? 'bottom-4'
              : isPlayerBarMinimized
              ? 'bottom-[calc(96px+env(safe-area-inset-bottom,0px))] md:bottom-[36px]'
              : 'bottom-[calc(116px+env(safe-area-inset-bottom,0px))] md:bottom-[60px]'
          } left-1/2 -translate-x-1/2 z-50 max-w-[calc(100vw-1.5rem)] px-4 sm:px-5 py-2 rounded-full font-sans text-xs flex items-center transition-all duration-300 animate-in fade-in slide-in-from-bottom-3 border backdrop-blur-xl whitespace-nowrap pointer-events-none`}
          style={
            themeMode === 'light'
              ? {
                  backgroundColor: 'rgba(244, 242, 236, 0.96)',
                  color: '#1f242d',
                  borderColor: 'rgba(31, 36, 45, 0.14)',
                  boxShadow: '0 8px 24px rgba(15, 23, 42, 0.10)',
                }
              : {
                  backgroundColor: 'rgba(18, 18, 22, 0.95)',
                  color: '#f4f4f5',
                  borderColor: 'rgba(255, 255, 255, 0.12)',
                  boxShadow: '0 10px 30px rgba(0, 0, 0, 0.55)',
                }
          }
        >
          <span
            className="font-medium tracking-tight truncate"
            style={{ color: themeMode === 'light' ? '#1f242d' : '#f4f4f5' }}
          >
            {statusMessage}
          </span>
        </div>
      )}

      {!isTrayMode && (
        <>
          {isAddToAlbumModalOpen && (
            <Suspense fallback={null}>
              <AddToAlbumModal
                isOpen={isAddToAlbumModalOpen}
                onClose={() => {
                  setIsAddToAlbumModalOpen(false);
                  setTrackToAddToAlbum(null);
                }}
                trackToAdd={trackToAddToAlbum}
                albums={albums}
                onAddTrackToAlbum={handleAddTrackToAlbum}
                onCreateAlbum={handleCreateAlbum}
                language={language}
                accentColor={activeAccentColor}
              />
            </Suspense>
          )}

          {renameTrackTarget && (
            <div className="fixed inset-0 z-[160] flex items-center justify-center bg-black/70 backdrop-blur-md p-4">
              <form
                onSubmit={handleSubmitRenameLocalTrack}
                onClick={e => e.stopPropagation()}
                onKeyDown={e => {
                  if (e.key === 'Escape' && !renameTrackSaving) {
                    e.stopPropagation();
                    setRenameTrackTarget(null);
                  }
                }}
                className={`w-full max-w-md rounded-2xl border p-5 shadow-2xl ${
                  themeMode === 'light'
                    ? 'bg-[#faf9f5] border-slate-200 text-slate-900'
                    : 'bg-[#0e0e0e] border-white/[0.08] text-white'
                }`}
              >
                <div className="flex items-center justify-between gap-3 mb-4">
                  <div className="flex items-center gap-2.5 min-w-0">
                    <span
                      className="w-9 h-9 rounded-xl flex items-center justify-center shrink-0"
                      style={{ backgroundColor: `${activeAccentColor}20`, color: activeAccentColor }}
                    >
                      <Pencil className="w-4 h-4" />
                    </span>
                    <div className="min-w-0">
                      <h3 className="text-sm font-semibold">
                        {pickLang(language, { vi: 'Đổi tên bài hát', en: 'Rename track', ja: '曲名を変更', zh: '重命名歌曲', ko: '곡 이름 변경' })}
                      </h3>
                      <p className={`text-[11px] truncate ${themeMode === 'light' ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {renameTrackTarget.path_or_url}
                      </p>
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={() => setRenameTrackTarget(null)}
                    disabled={renameTrackSaving}
                    className={`w-8 h-8 rounded-lg flex items-center justify-center cursor-pointer ${
                      themeMode === 'light' ? 'hover:bg-slate-200' : 'hover:bg-white/10'
                    }`}
                  >
                    <X className="w-4 h-4" />
                  </button>
                </div>

                <label className="block text-xs">
                  <span className={`block mb-1.5 font-medium ${themeMode === 'light' ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {pickLang(language, { vi: 'Tên mới', en: 'New name', ja: '新しい名前', zh: '新名称', ko: '새 이름' })}
                  </span>
                  <input
                    autoFocus
                    value={renameTrackTitle}
                    onChange={e => setRenameTrackTitle(e.target.value)}
                    onFocus={e => e.currentTarget.select()}
                    maxLength={200}
                    className={`w-full px-3 py-2.5 rounded-xl border outline-none text-sm ${
                      themeMode === 'light'
                        ? 'bg-white border-slate-300 focus:border-slate-500'
                        : 'bg-[#09090c] border-white/[0.08] focus:border-white/25'
                    }`}
                  />
                </label>

                <label className="block text-xs mt-3">
                  <span className={`block mb-1.5 font-medium ${themeMode === 'light' ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {pickLang(language, { vi: 'Tác giả', en: 'Artist', ja: 'アーティスト', zh: '艺术家', ko: '아티스트' })}
                  </span>
                  <input
                    value={renameTrackArtist}
                    onChange={e => setRenameTrackArtist(e.target.value)}
                    maxLength={200}
                    className={`w-full px-3 py-2.5 rounded-xl border outline-none text-sm ${
                      themeMode === 'light'
                        ? 'bg-white border-slate-300 focus:border-slate-500'
                        : 'bg-[#09090c] border-white/[0.08] focus:border-white/25'
                    }`}
                  />
                </label>

                <div className="mt-5 flex items-center justify-end gap-2">
                  <button
                    type="button"
                    onClick={() => setRenameTrackTarget(null)}
                    disabled={renameTrackSaving}
                    className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer ${
                      themeMode === 'light' ? 'bg-slate-100 hover:bg-slate-200' : 'bg-white/[0.06] hover:bg-white/[0.1]'
                    }`}
                  >
                    {pickLang(language, { vi: 'Hủy', en: 'Cancel', ja: 'キャンセル', zh: '取消', ko: '취소' })}
                  </button>
                  <button
                    type="submit"
                    disabled={renameTrackSaving || !renameTrackTitle.trim()}
                    className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer disabled:opacity-50"
                    style={{ backgroundColor: activeAccentColor, color: getContrastTextColor(activeAccentColor) }}
                  >
                    {renameTrackSaving ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Pencil className="w-3.5 h-3.5" />}
                    {pickLang(language, { vi: 'Lưu', en: 'Save', ja: '保存', zh: '保存', ko: '저장' })}
                  </button>
                </div>
              </form>
            </div>
          )}

          {!isWebSpyJamOnly && (
            <>
              {/* Create Custom Album from Selected Downloaded Tracks Modal */}
              {isCreateAlbumFromSelectionOpen && (
                <Suspense fallback={null}>
                  <CreateAlbumFromSelectionModal
                    isOpen={isCreateAlbumFromSelectionOpen}
                    onClose={() => {
                      setIsCreateAlbumFromSelectionOpen(false);
                      setCreateAlbumSelectionTracks(null);
                      setCreateAlbumInitialTitle('');
                      setCreateAlbumInitialSelectAll(false);
                    }}
                    availableTracks={createAlbumSelectionTracks ?? tracks.filter(t => t.source === 'local')}
                    onCreateAlbum={handleCreateAlbumWithSelectedTracks}
                    language={language}
                    accentColor={activeAccentColor}
                    initialTitle={createAlbumInitialTitle}
                    initialSelectAll={createAlbumInitialSelectAll}
                  />
                </Suspense>
              )}

              {/* Download Options Popup (Audio Only vs Video MP4 + Album Checklist) */}
              {pendingDownloadTarget && (
                <Suspense fallback={null}>
                  <DownloadOptionsModal
                    target={pendingDownloadTarget}
                    localTracks={tracks}
                    onClose={() => setPendingDownloadTarget(null)}
                    onConfirmTrack={(track, mode, quality) => {
                      setPendingDownloadTarget(null);
                      executeDownloadTrack(track, mode, quality);
                    }}
                    onConfirmAlbum={(album, selectedTracks, mode, quality) => {
                      setPendingDownloadTarget(null);
                      executeDownloadAlbum(album, selectedTracks, mode, quality);
                    }}
                    language={language}
                    accentColor={activeAccentColor}
                  />
                </Suspense>
              )}
            </>
          )}

          {/* Auth Modal (Lazy) */}
          {isAuthModalOpen && (
            <Suspense fallback={null}>
              <AuthModal
                isOpen={isAuthModalOpen}
                onClose={() => {
                  if (!mustSetupCredentialsUser) {
                    setIsAuthModalOpen(false);
                  }
                }}
                onSuccess={handleLoginSuccess}
                language={language}
                isSpyJamOnly={isWebSpyJamOnly}
                accentColor={activeAccentColor}
                themeMode={themeMode}
                setupCredentialsUser={mustSetupCredentialsUser}
                setupRequirements={mustSetupRequirements}
                onCredentialsCompleted={(updatedUser) => {
                  setMustSetupCredentialsUser(null);
                  setMustSetupRequirements(null);
                  handleLoginSuccess(updatedUser);
                  setIsAuthModalOpen(false);
                }}
                onLogoutForcedSetup={() => {
                  setMustSetupCredentialsUser(null);
                  setMustSetupRequirements(null);
                  setIsAuthModalOpen(false);
                  handleLogout();
                }}
              />
            </Suspense>
          )}

          {/* Software Update Modal (Desktop only — Web stays in sync via GitHub/Vercel) */}
          {isTauriApp && updateInfo && isUpdateModalOpen && (
            <Suspense fallback={null}>
              <UpdateModal
                isOpen={isUpdateModalOpen}
                updateInfo={updateInfo}
                accentColor={activeAccentColor}
                isMandatory={isMandatoryUpdate}
                language={language}
                onClose={() => {
                  if (!isMandatoryUpdate) {
                    setIsUpdateModalOpen(false);
                  }
                }}
              />
            </Suspense>
          )}

          {/* What's New Feature Announcement Modal (Desktop only) */}
          {isTauriApp && isWhatsNewOpen && (
            <Suspense fallback={null}>
              <WhatsNewModal
                isOpen={isWhatsNewOpen}
                onClose={handleCloseWhatsNew}
                version={CURRENT_VERSION}
                language={language}
                accentColor={activeAccentColor}
              />
            </Suspense>
          )}

          {/* Interactive Onboarding Tour (Home/Smart DJ, TrackTable, Queue, Albums, Spy Jam, PlayerBar) */}
          {!effectiveIsMiniBar && (
            <OnboardingTour
              isOpen={isOnboardingOpen}
              onClose={handleCloseOnboarding}
              onNavigateView={handleNavigateView}
              currentView={currentView}
              accentColor={activeAccentColor}
              language={language}
              initialStepId={onboardingInitialStepId}
              onSetQueueOpen={setIsQueueModalOpen}
              recommendMode={recommendMode}
              onCycleRecommendMode={handleCycleRecommendMode}
            />
          )}

          {!isWebSpyJamOnly && (
            <>
              {/* Audio Equalizer (EQ) Modal */}
              {isEqualizerOpen && (
                <Suspense fallback={null}>
                  <EqualizerModal
                    isOpen={isEqualizerOpen}
                    onClose={() => {
                      setIsEqualizerOpen(false);
                      setIsEqualizerActive(loadEqualizerState().enabled);
                    }}
                    currentTrack={currentTrack}
                    accentColor={activeAccentColor}
                    themeMode={themeMode}
                    language={language}
                    crossfadeDuration={crossfadeDuration}
                    onUpdateCrossfadeDuration={setCrossfadeDuration}
                    showVisualizer={showVisualizer}
                    onToggleVisualizer={() => setShowVisualizer(p => !p)}
                    sleepTimerMinutes={sleepTimerMinutes}
                    sleepTimerRemainingSecs={sleepTimerRemainingSecs}
                    onSetSleepTimer={handleSetSleepTimer}
                    playbackRate={playbackRate}
                    onUpdatePlaybackRate={handleUpdatePlaybackRate}
                    audioFxPreset={audioFxPreset}
                    onUpdateAudioFxPreset={handleUpdateAudioFxPreset}
                  />
                </Suspense>
              )}

              {/* Spytify Connect Remote-Only Modal (Lazy) */}
              {isConnectModalOpen && (
                <Suspense fallback={null}>
                  <ConnectModal
                    isOpen={isConnectModalOpen}
                    onClose={() => setIsConnectModalOpen(false)}
                    isHostOnline={isHostOnline}
                    hostName={connectHostName}
                    playbackTarget={connectPlaybackTarget}
                    onSelectTarget={handleSelectConnectTarget}
                    onDisconnect={handleDisconnectConnectClient}
                    currentTrack={currentTrack}
                    isPlaying={isPlaying}
                    accentColor={activeAccentColor}
                    themeMode={themeMode}
                    language={language}
                    isTauriApp={isTauriApp}
                    isConnectHostActive={isConnectHostActive}
                    onToggleConnectHost={isTauriApp ? handleToggleConnectHost : undefined}
                    isClientConnected={isConnectClientActive}
                    onReconnectClient={!isTauriApp ? () => { handleConnectAsClient(true); } : undefined}
                    onOpenFullRemote={!isTauriApp ? () => {
                      setIsConnectModalOpen(false);
                      setIsWebRemoteOpen(true);
                    } : undefined}
                  />
                </Suspense>
              )}
            </>
          )}

          {/* Discord-Style Full-Screen Profile & Settings Overlay (Standalone Spy Jam Web) */}
          {isWebSpyJamOnly && isWebProfileSettingsOpen && (
            <div
              className={`fixed inset-0 z-[110] flex flex-col overflow-hidden animate-in fade-in duration-150 pt-[env(safe-area-inset-top,0px)] pb-[env(safe-area-inset-bottom,0px)] ${
                themeMode === 'light' ? 'bg-slate-50 text-slate-900' : 'bg-[#06060a] text-white'
              }`}
            >
              <div
                className={`px-4 sm:px-6 py-3 border-b flex items-center justify-between flex-shrink-0 ${
                  themeMode === 'light' ? 'bg-white border-slate-200' : 'bg-[#09090f] border-white/10'
                }`}
              >
                <div className="flex items-center gap-2.5 min-w-0">
                  <span
                    className="w-2.5 h-2.5 rounded-full shrink-0"
                    style={{ backgroundColor: activeAccentColor, boxShadow: `0 0 10px ${activeAccentColor}` }}
                  />
                  <h2 className="text-sm font-bold tracking-tight truncate">
                    {language === 'vi' ? 'Cài đặt Hồ sơ & Ứng dụng' : 'User & App Settings'}
                  </h2>
                </div>
                <button
                  type="button"
                  onClick={() => setIsWebProfileSettingsOpen(false)}
                  className={`px-3 py-1.5 rounded-xl border text-xs font-mono font-bold flex items-center gap-1.5 transition-colors cursor-pointer shrink-0 ${
                    themeMode === 'light'
                      ? 'bg-slate-100 hover:bg-slate-200 border-slate-300 text-slate-700'
                      : 'bg-white/5 hover:bg-white/15 border-white/10 text-zinc-300 hover:text-white'
                  }`}
                >
                  <X className="w-3.5 h-3.5" />
                  <span>{language === 'vi' ? 'Đóng (ESC)' : 'Close (ESC)'}</span>
                </button>
              </div>

              <div className="flex-1 overflow-y-auto px-3 py-4 sm:px-6 sm:py-6">
                <Suspense fallback={null}>
                  <ProfileView
                    currentUser={currentUser}
                    language={language}
                    onUpdateLanguage={handleUpdateLanguage}
                    accentColor={accentColor}
                    themeMode={themeMode}
                    seasonalTheme={seasonalTheme}
                    liquidGlass={liquidGlass}
                    christmasSnowEnabled={christmasSnowEnabled}
                    christmasSnowMeltEnabled={christmasSnowMeltEnabled}
                    onUpdateAccentColor={handleUpdateAccentColor}
                    onToggleThemeMode={handleToggleThemeMode}
                    onSelectStandardTheme={handleSelectStandardTheme}
                    onSelectChristmasTheme={handleSelectChristmasTheme}
                    onSelectLiquidGlassTheme={handleSelectLiquidGlassTheme}
                    onToggleChristmasSnow={handleToggleChristmasSnow}
                    onToggleChristmasSnowMelt={handleToggleChristmasSnowMelt}
                    onUpdateAvatar={handleUpdateAvatar}
                    onUpdateBanner={handleUpdateBanner}
                    onUpdateDisplayName={handleUpdateDisplayName}
                    onUpdateBio={handleUpdateBio}
                    onLogout={handleLogout}
                    onOpenAuth={() => {
                      setIsWebProfileSettingsOpen(false);
                      setIsAuthModalOpen(true);
                    }}
                    onPlayTrack={handlePlayTrack}
                    screenShareFps={screenShareFps}
                    onScreenShareFpsChange={handleUpdateScreenShareFps}
                    downloadFolder={downloadFolder}
                    onChangeDownloadFolder={handleChangeDownloadFolder}
                    onOpenDownloadFolder={handleOpenDownloadFolder}
                    onUpdateAlbums={(updatedAlbums) => {
                      persistAlbumsForUser(currentUser?.id, updatedAlbums);
                      setAlbums(updatedAlbums);
                    }}
                    crossfadeDuration={crossfadeDuration}
                    onUpdateCrossfadeDuration={setCrossfadeDuration}
                    volume={volume}
                    onVolumeChange={handleVolumeChange}
                    isBackgroundPlayEnabled={isBackgroundPlayEnabled}
                    onToggleBackgroundPlay={handleToggleBackgroundPlay}
                    isStandaloneWebMode={true}
                    onStartOnboarding={handleStartOnboarding}
                    onStartSpyJamOnboarding={handleStartSpyJamOnboarding}
                    showOnboardingOnStartup={showOnboardingOnStartup}
                    onToggleShowOnboardingOnStartup={handleToggleShowOnboardingOnStartup}
                  />
                </Suspense>
              </div>
            </div>
          )}

          {/* Dedicated Spytify Remote Modal (Phone/Web -> Control Desktop PC Playback) */}
          {!isTauriApp && isWebRemoteOpen && (
            <Suspense fallback={null}>
              <SpytifyRemoteModal
              isOpen={isWebRemoteOpen}
              onClose={() => setIsWebRemoteOpen(false)}
              currentUser={currentUser}
              onOpenAuth={() => {
                setIsWebRemoteOpen(false);
                setIsAuthModalOpen(true);
              }}
              isHostOnline={isHostOnline}
              hostName={connectHostName}
              isClientConnected={isConnectClientActive}
              onReconnect={() => {
                handleConnectAsClient(true)
                  .then((ok) => {
                    spytifyConnect.sendCommand({ type: 'REQUEST_STATE' });
                    if (!ok) {
                      showNotification(
                        language === 'vi'
                          ? 'Đang thử kết nối lại tới Spytify Desktop...'
                          : 'Retrying connection to Spytify Desktop...'
                      );
                    }
                  })
                  .catch(() => {});
              }}
              currentTrack={currentTrack}
              isPlaying={isPlaying}
              duration={duration}
              volume={volume}
              remoteQueue={remoteQueue}
              albums={albums}
              onSearchOnline={handleSearchOnline}
              onPlaySearchResult={(res, allResults) => {
                const track = convertSearchResultToTrack(res);
                const searchQueue = Array.isArray(allResults) && allResults.length > 0
                  ? deduplicateTracks(allResults.map(convertSearchResultToTrack))
                  : [track];
                spytifyConnect.sendCommand({
                  type: 'PLAY_TRACK',
                  track,
                  queue: searchQueue,
                  contextTitle: language === 'vi' ? 'Tìm kiếm Remote' : 'Remote Search',
                });
                setRemoteQueue(searchQueue.slice(0, 50));
                showNotification(
                  language === 'vi'
                    ? `▶ Đang phát "${track.title}" trên máy tính`
                    : `▶ Playing "${track.title}" on Desktop`
                );
              }}
              onAddSearchResultToQueue={(res) => {
                const track = convertSearchResultToTrack(res);
                spytifyConnect.sendCommand({ type: 'ADD_TO_QUEUE', track });
                setRemoteQueue(prev => deduplicateTracks([...prev, track]));
                showNotification(
                  language === 'vi'
                    ? `➕ Đã thêm "${track.title}" vào hàng đợi PC`
                    : `➕ Added "${track.title}" to PC queue`
                );
              }}
              onAddToAlbum={(track) => {
                if (!currentUser) {
                  setIsAuthModalOpen(true);
                  return;
                }
                setTrackToAddToAlbum(track);
                setIsAddToAlbumModalOpen(true);
              }}
              onCreateAlbum={(title) => {
                if (!currentUser) {
                  setIsAuthModalOpen(true);
                  return;
                }
                handleCreateAlbum(title, '');
              }}
              onRemoveTrackFromAlbum={handleRemoveTrackFromAlbum}
              onPlayAlbumTrack={(track, albumTracks, albumTitle) => {
                spytifyConnect.sendCommand({
                  type: 'PLAY_TRACK',
                  track,
                  queue: albumTracks,
                  contextTitle: albumTitle,
                });
                setRemoteQueue(albumTracks.slice(0, 50));
                showNotification(
                  language === 'vi'
                    ? `▶ Đang phát "${track.title}" (${albumTitle}) trên máy tính`
                    : `▶ Playing "${track.title}" (${albumTitle}) on Desktop`
                );
              }}
              onTogglePlay={handleTogglePlay}
              onPrev={handleUserPrev}
              onNext={handleUserNext}
              onSeek={handleSeek}
              onVolumeChange={handleVolumeChange}
              onPlayTrack={handlePlayQueueTrack}
              onRemoveFromQueue={handleRemoveFromQueue}
              accentColor={activeAccentColor}
              themeMode={themeMode}
              language={language}
            />
            </Suspense>
          )}
        </>
      )}

      {/* Snap-zone corner preview while dragging desktop YouTube / local MP4 floating window */}
      {!isMobilePlayerOpen && showYoutubeVideo && (currentTrack?.source === 'youtube' || ((currentTrack?.source === 'local' || currentTrack?.source === 'catalog') && hasLocalMp4Video)) && ytDragPos && ytDragHoverCorner && (
        <div
          aria-hidden="true"
          style={getYtCornerStyle(ytDragHoverCorner)}
          className={`hidden md:block fixed z-[58] pointer-events-none rounded-2xl border-2 border-dashed border-white/40 bg-white/[0.06] backdrop-blur-xs transition-all duration-150 ${ytVideoWindowSizeClass(ytVideoSizeMode)}`}
        />
      )}

      {/* YouTube iframe Channel 1 — mounts over mobile cover art slot or desktop cinema theater */}

      {/* Opaque theater backdrop: the app page must never peek through the
          video area (e.g. when the mini player bar shifts height). */}
      {showYoutubeVideo && (ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen') && (
        <div
          aria-hidden="true"
          data-keep-dark="true"
          style={{ WebkitAppRegion: 'no-drag' } as any}
          className="hidden md:block fixed inset-0 z-[79] bg-[#050507]"
        />
      )}

      {/* Full-layout header bar: rendered outside the video rectangle so the
          title/quality/close controls always stay visible while the MV plays. */}
      {!isMobilePlayerOpen && !effectiveIsMiniBar && showYoutubeVideo && (ytVideoSizeMode === 'full' || ytVideoSizeMode === 'fullscreen') && (currentTrack?.source === 'youtube' || ((currentTrack?.source === 'local' || currentTrack?.source === 'catalog') && hasLocalMp4Video)) && (
        <div data-keep-dark="true" className="hidden md:block fixed top-0 inset-x-0 z-[85] h-10 overflow-hidden bg-[#07070a] border-b border-white/10">
          {renderDesktopYtHeader(
            currentTrack?.source === 'catalog'
              ? 'catalog-spytify'
              : currentTrack?.source === 'local'
              ? 'local-lossless'
              : 'youtube'
          )}
        </div>
      )}

      {ytIframeSrc1 && (
        <div
          data-yt-floating-window="true"
      onPointerDown={handleYtWindowDragStart}
          data-keep-dark="true"
          className={
            effectiveIsMiniBar || (isTauriApp && !showYoutubeVideo)
              ? 'fixed top-0 -left-[9999px] w-[320px] h-[180px] overflow-hidden opacity-0 pointer-events-none'
              : currentTrack?.source === 'youtube' && (activeYtChannel === 1 || !ytIframeSrc2)
              ? (isMobilePlayerOpen
                  ? `fixed rounded-3xl overflow-hidden bg-black shadow-[0_20px_60px_rgba(0,0,0,0.95)] border border-white/20 transition-all duration-300 ${
                      showYoutubeVideo ? 'pointer-events-auto opacity-100' : 'pointer-events-none opacity-100'
                    }`
                  : (showYoutubeVideo
                      ? `max-md:fixed max-md:bottom-[68px] max-md:left-3 max-md:w-12 max-md:h-12 max-md:rounded-lg max-md:overflow-hidden max-md:pointer-events-none max-md:z-0 max-md:opacity-100 md:fixed md:top-[var(--desktop-yt-top,auto)] md:right-[var(--desktop-yt-right,auto)] md:bottom-[var(--desktop-yt-bottom,auto)] md:left-[var(--desktop-yt-left,auto)] md:z-[60] ${ytVideoWindowSizeClass(ytVideoSizeMode)} md:rounded-2xl md:overflow-hidden md:bg-black md:shadow-[0_20px_50px_rgba(0,0,0,0.95)] md:border md:border-white/20 md:ring-1 md:ring-white/10 md:pointer-events-auto md:opacity-100 md:group/mv ${ytDragPos ? '' : 'md:transition-all md:duration-300'}`
                      : 'max-md:fixed max-md:bottom-[68px] max-md:left-3 max-md:w-12 max-md:h-12 max-md:rounded-lg max-md:overflow-hidden max-md:pointer-events-none max-md:z-0 max-md:opacity-100 md:fixed md:top-0 md:-left-[9999px] md:w-[320px] md:h-[180px] md:overflow-hidden md:opacity-0 md:pointer-events-none'
                    ))
              : 'fixed top-0 -left-[9999px] w-[320px] h-[180px] overflow-hidden opacity-0 pointer-events-none'
          }
          style={
            effectiveIsMiniBar || (isTauriApp && !showYoutubeVideo)
              ? ({ left: '-9999px', top: '0px' } as React.CSSProperties)
              : currentTrack?.source === 'youtube' && (activeYtChannel === 1 || !ytIframeSrc2) && isMobilePlayerOpen
              ? (mobileMvRect
                  ? {
                      top: `${mobileMvRect.top}px`,
                      left: `${mobileMvRect.left}px`,
                      width: `${mobileMvRect.width}px`,
                      height: `${mobileMvRect.height}px`,
                      zIndex: showYoutubeVideo ? 95 : 91,
                    }
                  : {
                      top: '16vh',
                      left: '50%',
                      transform: 'translateX(-50%)',
                      width: 'min(92vw, 400px)',
                      aspectRatio: showYoutubeVideo ? '16/9' : '1/1',
                      zIndex: showYoutubeVideo ? 95 : 91,
                    })
              : getDesktopYtWindowStyle(ytVideoSizeMode)
          }
        >
          {/* Mobile Cover Art Overlay in "Ảnh bìa" mode */}
          {!showYoutubeVideo && isMobilePlayerOpen && currentTrack?.source === 'youtube' && activeYtChannel === 1 && (
            <div className="absolute inset-0 z-20 bg-black flex items-center justify-center pointer-events-none select-none rounded-3xl overflow-hidden">
              {currentTrack?.cover_art ? (
                <img
                  src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                  alt={currentTrack.title}
                  referrerPolicy="no-referrer"
                  onError={(e) => handleImageError(e, currentTrack.path_or_url || currentTrack.id)}
                  className="w-full h-full object-cover"
                />
              ) : (
                <Music className="w-16 h-16 text-zinc-600" />
              )}
            </div>
          )}

          {renderVideoAmbientLayer()}
          {/* Desktop Floating Header Bar (Overlay) */}
          {!isMobilePlayerOpen && ytVideoSizeMode !== 'full' && ytVideoSizeMode !== 'fullscreen' && Boolean(showYoutubeVideo && currentTrack?.source === 'youtube' && (activeYtChannel === 1 || !ytIframeSrc2)) && renderDesktopYtHeader()}

          {/* Smooth Cover-Art Poster Overlay while MV iframe buffers */}
          {isYtMvBuffering && showYoutubeVideo && currentTrack?.source === 'youtube' && (activeYtChannel === 1 || !ytIframeSrc2) && (
            <div className="absolute inset-0 z-10 bg-black pointer-events-none select-none overflow-hidden">
              {currentTrack?.cover_art && (
                <img
                  src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                  alt={currentTrack.title}
                  referrerPolicy="no-referrer"
                  className="w-full h-full object-cover opacity-80"
                />
              )}
              <div className="absolute inset-0 bg-gradient-to-t from-black/75 via-black/20 to-transparent" />
              <div className="absolute bottom-2.5 right-2.5 flex items-center gap-1.5 px-2.5 py-1 rounded-full bg-black/70 border border-white/15 text-[11px] font-medium text-white">
                <Loader2 className="w-3 h-3 animate-spin" style={{ color: activeAccentColor }} />
                <span>
                  {pickLang(language, {
                    vi: 'Đang chuyển sang MV...',
                    en: 'Loading MV...',
                    ja: 'MVに切り替え中...',
                    zh: '正在切换至 MV...',
                    ko: 'MV로 전환 중...',
                  })}
                </span>
              </div>
            </div>
          )}

          {!isYtMvBuffering && showYoutubeVideo && currentTrack?.source === 'youtube' && (activeYtChannel === 1 || !ytIframeSrc2) && !ytDragPos && (
            <VideoGestureOverlay
              isPlaying={isPlaying}
              getCurrentTime={() => currentTimeRef.current || 0}
              getDuration={() => Math.max(durationRef.current || 0, currentTrackRef.current?.duration_secs || 0)}
              onTogglePlay={() => {
                void handleTogglePlayRef.current();
              }}
              onSeek={(targetSecs) => {
                void handleSeekRef.current(targetSecs);
              }}
              language={language}
              disabled={Boolean(ytDragPos)}
            />
          )}

          <iframe
            key={ytIframeSrc1}
            ref={ytIframe1Ref}
            src={`https://www.youtube.com/embed/${ytIframeSrc1}?enablejsapi=1&autoplay=1&playsinline=1&controls=0&disablekb=1&modestbranding=1&rel=0&iv_load_policy=3`}
            onLoad={() => handleYtIframeLoad(1)}
            title="YouTube Player 1"
            className="absolute inset-x-0 -top-[68px] z-[1] w-full h-[calc(100%+136px)] border-0 pointer-events-none"
            allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture"
          />
        </div>
      )}

      {/* YouTube iframe Channel 2 — mounts over mobile cover art slot or desktop cinema theater */}
      {ytIframeSrc2 && (
        <div
          data-yt-floating-window="true"
      onPointerDown={handleYtWindowDragStart}
          data-keep-dark="true"
          className={
            effectiveIsMiniBar || (isTauriApp && !showYoutubeVideo)
              ? 'fixed top-0 -left-[9999px] w-[320px] h-[180px] overflow-hidden opacity-0 pointer-events-none'
              : currentTrack?.source === 'youtube' && (activeYtChannel === 2 || !ytIframeSrc1)
              ? (isMobilePlayerOpen
                  ? `fixed rounded-3xl overflow-hidden bg-black shadow-[0_20px_60px_rgba(0,0,0,0.95)] border border-white/20 transition-all duration-300 ${
                      showYoutubeVideo ? 'pointer-events-auto opacity-100' : 'pointer-events-none opacity-100'
                    }`
                  : (showYoutubeVideo
                      ? `max-md:fixed max-md:bottom-[68px] max-md:left-3 max-md:w-12 max-md:h-12 max-md:rounded-lg max-md:overflow-hidden max-md:pointer-events-none max-md:z-0 max-md:opacity-100 md:fixed md:top-[var(--desktop-yt-top,auto)] md:right-[var(--desktop-yt-right,auto)] md:bottom-[var(--desktop-yt-bottom,auto)] md:left-[var(--desktop-yt-left,auto)] md:z-[60] ${ytVideoWindowSizeClass(ytVideoSizeMode)} md:rounded-2xl md:overflow-hidden md:bg-black md:shadow-[0_20px_50px_rgba(0,0,0,0.95)] md:border md:border-white/20 md:ring-1 md:ring-white/10 md:pointer-events-auto md:opacity-100 md:group/mv ${ytDragPos ? '' : 'md:transition-all md:duration-300'}`
                      : 'max-md:fixed max-md:bottom-[68px] max-md:left-3 max-md:w-12 max-md:h-12 max-md:rounded-lg max-md:overflow-hidden max-md:pointer-events-none max-md:z-0 max-md:opacity-100 md:fixed md:top-0 md:-left-[9999px] md:w-[320px] md:h-[180px] md:overflow-hidden md:opacity-0 md:pointer-events-none'
                    ))
              : 'fixed top-0 -left-[9999px] w-[320px] h-[180px] overflow-hidden opacity-0 pointer-events-none'
          }
          style={
            effectiveIsMiniBar || (isTauriApp && !showYoutubeVideo)
              ? ({ left: '-9999px', top: '0px' } as React.CSSProperties)
              : currentTrack?.source === 'youtube' && (activeYtChannel === 2 || !ytIframeSrc1) && isMobilePlayerOpen
              ? (mobileMvRect
                  ? {
                      top: `${mobileMvRect.top}px`,
                      left: `${mobileMvRect.left}px`,
                      width: `${mobileMvRect.width}px`,
                      height: `${mobileMvRect.height}px`,
                      zIndex: showYoutubeVideo ? 95 : 91,
                    }
                  : {
                      top: '16vh',
                      left: '50%',
                      transform: 'translateX(-50%)',
                      width: 'min(92vw, 400px)',
                      aspectRatio: showYoutubeVideo ? '16/9' : '1/1',
                      zIndex: showYoutubeVideo ? 95 : 91,
                    })
              : getDesktopYtWindowStyle(ytVideoSizeMode)
          }
        >
          {/* Mobile Cover Art Overlay in "Ảnh bìa" mode */}
          {!showYoutubeVideo && isMobilePlayerOpen && currentTrack?.source === 'youtube' && activeYtChannel === 2 && (
            <div className="absolute inset-0 z-20 bg-black flex items-center justify-center pointer-events-none select-none rounded-3xl overflow-hidden">
              {currentTrack?.cover_art ? (
                <img
                  src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                  alt={currentTrack.title}
                  referrerPolicy="no-referrer"
                  onError={(e) => handleImageError(e, currentTrack.path_or_url || currentTrack.id)}
                  className="w-full h-full object-cover"
                />
              ) : (
                <Music className="w-16 h-16 text-zinc-600" />
              )}
            </div>
          )}

          {renderVideoAmbientLayer()}
          {/* Desktop Floating Header Bar (Overlay) */}
          {!isMobilePlayerOpen && ytVideoSizeMode !== 'full' && ytVideoSizeMode !== 'fullscreen' && Boolean(showYoutubeVideo && currentTrack?.source === 'youtube' && (activeYtChannel === 2 || !ytIframeSrc1)) && renderDesktopYtHeader()}

          {/* Smooth Cover-Art Poster Overlay while MV iframe buffers */}
          {isYtMvBuffering && showYoutubeVideo && currentTrack?.source === 'youtube' && (activeYtChannel === 2 || !ytIframeSrc1) && (
            <div className="absolute inset-0 z-10 bg-black pointer-events-none select-none overflow-hidden">
              {currentTrack?.cover_art && (
                <img
                  src={optimizeThumbnailUrl(currentTrack.cover_art, currentTrack.path_or_url || currentTrack.id)}
                  alt={currentTrack.title}
                  referrerPolicy="no-referrer"
                  className="w-full h-full object-cover opacity-80"
                />
              )}
              <div className="absolute inset-0 bg-gradient-to-t from-black/75 via-black/20 to-transparent" />
              <div className="absolute bottom-2.5 right-2.5 flex items-center gap-1.5 px-2.5 py-1 rounded-full bg-black/70 border border-white/15 text-[11px] font-medium text-white">
                <Loader2 className="w-3 h-3 animate-spin" style={{ color: activeAccentColor }} />
                <span>
                  {pickLang(language, {
                    vi: 'Đang chuyển sang MV...',
                    en: 'Loading MV...',
                    ja: 'MVに切り替え中...',
                    zh: '正在切换至 MV...',
                    ko: 'MV로 전환 중...',
                  })}
                </span>
              </div>
            </div>
          )}

          {!isYtMvBuffering && showYoutubeVideo && currentTrack?.source === 'youtube' && (activeYtChannel === 2 || !ytIframeSrc1) && !ytDragPos && (
            <VideoGestureOverlay
              isPlaying={isPlaying}
              getCurrentTime={() => currentTimeRef.current || 0}
              getDuration={() => Math.max(durationRef.current || 0, currentTrackRef.current?.duration_secs || 0)}
              onTogglePlay={() => {
                void handleTogglePlayRef.current();
              }}
              onSeek={(targetSecs) => {
                void handleSeekRef.current(targetSecs);
              }}
              language={language}
              disabled={Boolean(ytDragPos)}
            />
          )}

          <iframe
            key={ytIframeSrc2}
            ref={ytIframe2Ref}
            src={`https://www.youtube.com/embed/${ytIframeSrc2}?enablejsapi=1&autoplay=1&playsinline=1&controls=0&disablekb=1&modestbranding=1&rel=0&iv_load_policy=3`}
            onLoad={() => handleYtIframeLoad(2)}
            title="YouTube Player 2"
            className="absolute inset-x-0 -top-[68px] z-[1] w-full h-[calc(100%+136px)] border-0 pointer-events-none"
            allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture"
          />
        </div>
      )}

      {/* Local MP4 Floating Video Window — shares YouTube Stream floating position & 4-corner drag */}
      {localMp4VideoSrc && (currentTrack?.source === 'local' || currentTrack?.source === 'catalog') && (
        <div
          data-yt-floating-window="true"
      onPointerDown={handleYtWindowDragStart}
          data-keep-dark="true"
          className={
            effectiveIsMiniBar || !hasLocalMp4Video || (!showYoutubeVideo && !isMobilePlayerOpen)
              ? 'fixed top-0 -left-[9999px] w-[320px] h-[180px] overflow-hidden opacity-0 pointer-events-none'
              : isMobilePlayerOpen
              ? `fixed rounded-3xl overflow-hidden bg-black shadow-[0_20px_60px_rgba(0,0,0,0.95)] border border-white/20 transition-all duration-300 flex items-center justify-center ${
                  showYoutubeVideo ? 'pointer-events-auto opacity-100' : 'pointer-events-none opacity-0'
                }`
              : `max-md:fixed max-md:bottom-[68px] max-md:left-3 max-md:w-12 max-md:h-12 max-md:rounded-lg max-md:overflow-hidden max-md:pointer-events-none max-md:z-0 max-md:opacity-100 md:fixed md:top-[var(--desktop-yt-top,auto)] md:right-[var(--desktop-yt-right,auto)] md:bottom-[var(--desktop-yt-bottom,auto)] md:left-[var(--desktop-yt-left,auto)] md:z-[60] ${ytVideoWindowSizeClass(ytVideoSizeMode)} md:flex md:items-center md:justify-center md:rounded-2xl md:overflow-hidden md:bg-black md:shadow-[0_20px_50px_rgba(0,0,0,0.95)] md:border md:border-white/20 md:ring-1 md:ring-white/10 md:pointer-events-auto md:opacity-100 md:group/mv ${
                  ytDragPos ? '' : 'md:transition-all md:duration-300'
                }`
          }
          style={
            effectiveIsMiniBar || !hasLocalMp4Video || (!showYoutubeVideo && !isMobilePlayerOpen)
              ? ({ left: '-9999px', top: '0px' } as React.CSSProperties)
              : isMobilePlayerOpen
              ? (mobileMvRect
                  ? {
                      top: `${mobileMvRect.top}px`,
                      left: `${mobileMvRect.left}px`,
                      width: `${mobileMvRect.width}px`,
                      height: `${mobileMvRect.height}px`,
                      zIndex: showYoutubeVideo ? 95 : 91,
                    }
                  : {
                      top: '16vh',
                      left: '50%',
                      transform: 'translateX(-50%)',
                      width: 'min(92vw, 400px)',
                      aspectRatio: showYoutubeVideo ? '16/9' : '1/1',
                      zIndex: showYoutubeVideo ? 95 : 91,
                    })
              : getDesktopYtWindowStyle(ytVideoSizeMode)
          }
        >
          {renderVideoAmbientLayer()}
          {!isMobilePlayerOpen && ytVideoSizeMode !== 'full' && ytVideoSizeMode !== 'fullscreen' && hasLocalMp4Video && showYoutubeVideo && renderDesktopYtHeader(currentTrack?.source === 'catalog' ? 'catalog-spytify' : 'local-lossless')}
          {hasLocalMp4Video && showYoutubeVideo && !ytDragPos && (
            <VideoGestureOverlay
              isPlaying={isPlaying}
              getCurrentTime={() => currentTimeRef.current || 0}
              getDuration={() => Math.max(durationRef.current || 0, currentTrackRef.current?.duration_secs || 0)}
              onTogglePlay={() => {
                void handleTogglePlayRef.current();
              }}
              onSeek={(targetSecs) => {
                void handleSeekRef.current(targetSecs);
              }}
              language={language}
              disabled={Boolean(ytDragPos)}
            />
          )}
          <video
            key={localMp4VideoSrc}
            ref={localVideoRef}
            src={localMp4VideoSrc}
            muted
            playsInline
            preload="metadata"
            controls={false}
            onLoadedMetadata={(e) => {
              const el = e.currentTarget;
              el.muted = true;
              el.volume = 0;
              const hasVideo = el.videoWidth > 0 && el.videoHeight > 0;
              setHasLocalMp4Video(hasVideo);
              if (hasVideo) setLocalVideoAspect(el.videoWidth / el.videoHeight);
              if (!hasVideo) return;

              const activeAudio = onlineAudioRef.current;
              const targetTime =
                activeAudio && activeAudio.src && !Number.isNaN(activeAudio.currentTime)
                  ? activeAudio.currentTime
                  : currentTimeRef.current || 0;
              if (targetTime > 0 && Number.isFinite(el.duration) && el.duration > 0) {
                try {
                  el.currentTime = Math.min(targetTime, Math.max(0, el.duration - 0.05));
                } catch {}
              }
              setShowYoutubeVideo(true);
              if (isPlayingRef.current) {
                el.play().catch(() => {});
              }
            }}
            onError={() => {
              setHasLocalMp4Video(false);
            }}
            className="relative z-[1] w-full h-full object-contain bg-transparent"
          />
        </div>
      )}

      {/* Silent muted YouTube embed pre-check probe for seamless crossfade */}
      {ytProbeVideoId && (
        <div className="fixed -top-96 -left-96 w-1 h-1 overflow-hidden opacity-0 pointer-events-none" aria-hidden="true">
          <iframe
            key={`probe_${ytProbeVideoId}`}
            ref={ytProbeIframeRef}
            src={`https://www.youtube.com/embed/${ytProbeVideoId}?enablejsapi=1&autoplay=1&mute=1&playsinline=1&controls=0&modestbranding=1&rel=0`}
            onLoad={() => {
              try {
                const win = ytProbeIframeRef.current?.contentWindow;
                if (!win) return;
                win.postMessage(JSON.stringify({ event: 'listening', id: 99, channel: 'widget' }), '*');
                win.postMessage(JSON.stringify({ event: 'command', func: 'mute', args: [] }), '*');
                win.postMessage(JSON.stringify({ event: 'command', func: 'setVolume', args: [0] }), '*');
                win.postMessage(JSON.stringify({ event: 'command', func: 'playVideo', args: [] }), '*');
              } catch {}
            }}
            title="YouTube Precheck Probe"
            className="w-full h-full border-0"
            allow="autoplay; encrypted-media"
          />
        </div>
      )}

      {/* SoundCloud Widget 1 — hidden player */}
      {scTrackUrl1 && (
        <div className="fixed -top-1 -left-1 w-1 h-1 overflow-hidden opacity-0 pointer-events-none">
          <iframe
            key={scTrackUrl1}
            ref={scIframe1Ref}
            src={`https://w.soundcloud.com/player/?url=${encodeURIComponent(scTrackUrl1)}&auto_play=true&hide_related=true&show_artwork=false&show_user=false&show_reposts=false&visual=false&color=%2300e5ff`}
            onLoad={() => {
              try {
                if (
                  currentTrackRef.current?.source !== 'soundcloud' ||
                  (!crossfadeActiveRef.current && activeScChannelRef.current !== 1) ||
                  !isPlayingRef.current ||
                  userInitiatedPauseRef.current
                ) {
                  sendScCmd('pause', undefined, 1);
                  sendScCmd('setVolume', 0, 1);
                  return;
                }
                sendScCmd('addEventListener', 'ready', 1);
                sendScCmd('addEventListener', 'play', 1);
                sendScCmd('addEventListener', 'pause', 1);
                sendScCmd('addEventListener', 'finish', 1);
                sendScCmd('addEventListener', 'playProgress', 1);
                sendScCmd('addEventListener', 'seek', 1);
                if (!crossfadeActiveRef.current) {
                  sendScCmd('setVolume', toPerceptualPlayerPercent(volumeRef.current), 1);
                } else if (activeScChannelRef.current === 1) {
                  sendScCmd('setVolume', 0, 1);
                }
              } catch {}
            }}
            title="SoundCloud Player 1"
            className="w-full h-full border-0"
            allow="autoplay"
          />
        </div>
      )}

      {/* SoundCloud Widget 2 — hidden player */}
      {scTrackUrl2 && (
        <div className="fixed -top-1 -left-1 w-1 h-1 overflow-hidden opacity-0 pointer-events-none">
          <iframe
            key={scTrackUrl2}
            ref={scIframe2Ref}
            src={`https://w.soundcloud.com/player/?url=${encodeURIComponent(scTrackUrl2)}&auto_play=true&hide_related=true&show_artwork=false&show_user=false&show_reposts=false&visual=false&color=%2300e5ff`}
            onLoad={() => {
              try {
                if (
                  currentTrackRef.current?.source !== 'soundcloud' ||
                  (!crossfadeActiveRef.current && activeScChannelRef.current !== 2) ||
                  !isPlayingRef.current ||
                  userInitiatedPauseRef.current
                ) {
                  sendScCmd('pause', undefined, 2);
                  sendScCmd('setVolume', 0, 2);
                  return;
                }
                sendScCmd('addEventListener', 'ready', 2);
                sendScCmd('addEventListener', 'play', 2);
                sendScCmd('addEventListener', 'pause', 2);
                sendScCmd('addEventListener', 'finish', 2);
                sendScCmd('addEventListener', 'playProgress', 2);
                sendScCmd('addEventListener', 'seek', 2);
                if (!crossfadeActiveRef.current) {
                  sendScCmd('setVolume', toPerceptualPlayerPercent(volumeRef.current), 2);
                } else if (activeScChannelRef.current === 2) {
                  sendScCmd('setVolume', 0, 2);
                }
              } catch {}
            }}
            title="SoundCloud Player 2"
            className="w-full h-full border-0"
            allow="autoplay"
          />
        </div>
      )}

      {/* Main Layout (Persistently mounted to keep WebRTC, Screen Share, Audio & Radio Bots alive) */}
      <div className={`flex flex-1 overflow-hidden relative ${effectiveIsMiniBar ? 'hidden' : ''}`}>
        {/* Desktop Sidebar */}
        {!isWebSpyJamOnly && (
          <div className="hidden md:flex h-full flex-shrink-0">
            <Sidebar
              currentView={currentView}
              onViewChange={handleNavigateView}
              onSelectFolder={handleSelectFolder}
              localTrackCount={localCount}
              favoritesCount={favorites.size}
              albumCount={albums.length}
              currentUser={currentUser}
              onOpenAuth={stableTitlebarActions.onOpenAuth}
              accentColor={activeAccentColor}
              themeMode={themeMode}
              language={language}
              isCollapsed={isSidebarCollapsed}
              onToggleCollapse={toggleSidebarCollapse}
              communityUnreadCount={communityUnreadCount}
              isAdmin={isAdminUser(currentUser)}
            />
          </div>
        )}

        {/* Mobile Sidebar Drawer (Only on Web on Mobile Phones) */}
        {!isTauriApp && !isWebSpyJamOnly && isMobileSidebarOpen && (
          <div
            className="md:hidden fixed inset-0 z-[70] bg-black/75 backdrop-blur-sm flex"
            onClick={() => setIsMobileSidebarOpen(false)}
          >
            <div className="h-full flex pt-[env(safe-area-inset-top,0px)] pb-[env(safe-area-inset-bottom,0px)]" onClick={(e) => e.stopPropagation()}>
              <Sidebar
                currentView={currentView}
                onViewChange={(view) => {
                  handleNavigateView(view);
                  setIsMobileSidebarOpen(false);
                }}
                onSelectFolder={() => {
                  handleSelectFolder();
                  setIsMobileSidebarOpen(false);
                }}
                localTrackCount={localCount}
                favoritesCount={favorites.size}
                albumCount={albums.length}
                currentUser={currentUser}
                onOpenAuth={() => {
                  setIsAuthModalOpen(true);
                  setIsMobileSidebarOpen(false);
                }}
                accentColor={activeAccentColor}
                themeMode={themeMode}
                language={language}
                isCollapsed={false}
                communityUnreadCount={communityUnreadCount}
                isAdmin={isAdminUser(currentUser)}
              />
            </div>
          </div>
        )}

        <main className="flex-1 flex flex-col overflow-hidden bg-[#000000] min-w-0">
          {/* Admin Realtime Broadcast Banner */}
          {remoteBroadcast && !isBroadcastDismissed && (isTauriApp || remoteBroadcast.type !== 'update') && (
            <div
              className={`px-4 py-2 text-xs flex items-center justify-between border-b transition-all z-50 animate-fadeIn ${
                remoteBroadcast.type === 'alert'
                  ? 'bg-rose-950/80 text-rose-200 border-rose-500/40'
                  : remoteBroadcast.type === 'warning'
                  ? 'bg-amber-950/80 text-amber-200 border-amber-500/40'
                  : remoteBroadcast.type === 'update'
                  ? 'bg-purple-950/80 text-purple-200 border-purple-500/40'
                  : 'bg-cyan-950/80 text-cyan-200 border-cyan-500/40'
              }`}
            >
              <div className="flex items-center gap-2 overflow-hidden truncate">
                <span className="font-bold shrink-0">{remoteBroadcast.title}:</span>
                <span className="truncate opacity-90">{remoteBroadcast.content}</span>
                {remoteBroadcast.actionUrl && (
                  <a
                    href={remoteBroadcast.actionUrl}
                    target="_blank"
                    rel="noreferrer"
                    className="underline font-bold shrink-0 hover:text-white ml-1"
                  >
                    Xem ngay &rarr;
                  </a>
                )}
              </div>
              <button
                onClick={() => {
                  setIsBroadcastDismissed(true);
                  if (remoteBroadcast?.id) {
                    localStorage.setItem(`spytify_dismissed_broadcast_${remoteBroadcast.id}`, 'true');
                  }
                }}
                className="p-1 hover:opacity-100 opacity-70 cursor-pointer ml-3 shrink-0"
                title="Đóng thông báo"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            </div>
          )}

          {/* ─── Persistent Spy Jam / Community View Container (Deferred mount until opened; keeps Voice & Watch Party audio alive when hidden) ─── */}
          <div
            className={
              currentView === 'community'
                ? 'flex-1 p-0 overflow-hidden flex flex-col relative'
                : isCommunityBackgroundBusy
                ? 'fixed inset-0 opacity-0 pointer-events-none -z-50 overflow-hidden flex flex-col'
                : 'hidden'
            }
          >
            {hasMountedCommunity && (
              <ErrorBoundary
                title="Spy Jam tạm thời gặp lỗi"
                description="Bạn có thể tải lại khu vực Spy Jam mà không ảnh hưởng đến nhạc đang phát."
              >
                <Suspense
                  fallback={
                    showSpyJamSplash ? null : (
                      <SpyJamLoadingScreen
                        themeMode={themeMode}
                        seasonalTheme={seasonalTheme}
                        liquidGlass={liquidGlass}
                        accentColor={activeAccentColor}
                      />
                    )
                  }
                >
                  <SpyJamReadySignal onReady={handleSpyJamReady} onUnmount={handleSpyJamUnmount} />
                  <CommunityView
                    currentUser={currentUser}
                    albums={albums}
                    currentTrack={currentTrack}
                    isPlaying={isPlaying}
                    onPlayTrack={handlePlayTrack}
                    onPauseTrack={handlePauseTrack}
                    onOpenAuth={stableTitlebarActions.onOpenAuth}
                    onUpdateBio={handleUpdateBio}
                    onUpdateThought={handleUpdateThought}
                    onUpdateDisplayName={handleUpdateDisplayName}
                    onUpdateAvatar={handleUpdateAvatar}
                    onUpdateBanner={handleUpdateBanner}
                    onCloudProfileUpdate={handleCloudProfileUpdate}
                    screenShareFps={screenShareFps}
                    onScreenShareFpsChange={handleUpdateScreenShareFps}
                    accentColor={activeAccentColor}
                    language={language}
                    themeMode={themeMode}
                    onActiveServerChange={(server) => setCommunityServerColor(server ? server.accent_color : null)}
                    onIncomingVoiceCall={isWebSpyJamOnly ? () => setCurrentView('community') : undefined}
                    isStandaloneDiscordMode={isWebSpyJamOnly}
                    onLogout={handleLogout}
                    onToggleTheme={handleToggleThemeMode}
                    onLanguageChange={stableTitlebarActions.onLanguageChange}
                    onOpenProfileSettings={() => setIsWebProfileSettingsOpen(true)}
                    onOpenRemote={() => {
                      setIsWebRemoteOpen(true);
                      if (currentUser?.id && isSupabaseConfigured()) {
                        cloudSyncPull(currentUser.id)
                          .then(data => {
                            if (data?.albumsLoadedFromCloud || (data?.albums && data.albums.length > 0)) {
                              const localAlbums = loadAlbumsForUser(currentUser.id);
                              const mergedAlbums = mergeCloudAlbumsWithLocal(
                                currentUser.id,
                                localAlbums,
                                data.albums || [],
                                { cloudAlbumsAuthoritative: Boolean(data.albumsLoadedFromCloud) }
                              );
                              persistAlbumsForUser(currentUser.id, mergedAlbums);
                              if (currentUserRef.current?.id === currentUser.id) setAlbums(mergedAlbums);
                            }
                          })
                          .catch(() => {});
                      }
                      handleConnectAsClient(false)
                        .then(() => {
                          spytifyConnect.sendCommand({ type: 'REQUEST_STATE' });
                        })
                        .catch(() => {});
                    }}
                    onAddToAlbum={(track) => {
                      if (!currentUser) {
                        setIsAuthModalOpen(true);
                        return;
                      }
                      setTrackToAddToAlbum(track);
                      setIsAddToAlbumModalOpen(true);
                    }}
                    onSaveSharedAlbum={handleSaveSharedAlbum}
                    isDesktopHostOnline={isHostOnline}
                    isCommunityVisible={currentView === 'community'}
                    onBackgroundActivityChange={handleCommunityBackgroundActivityChange}
                    onVoiceSessionChange={setMiniSpyJamSession}
                    voiceActionsRef={communityVoiceActionsRef}
                    onUnreadCountChange={setCommunityUnreadCount}
                    onInitialDataReady={handleSpyJamDataReady}
                    externalAcceptedInvite={pendingAcceptedVoiceInvite}
                    onConsumeExternalInvite={() => setPendingAcceptedVoiceInvite(null)}
                    externalDismissInviteNonce={externalDismissInviteNonce}
                    externalDismissInviteKey={externalDismissInviteKey}
                    onBackgroundSocialAlert={handleCommunityBackgroundSocialAlert}
                  />
                </Suspense>
              </ErrorBoundary>
            )}
            {showSpyJamSplash && currentView === 'community' && (
              <SpyJamLoadingScreen
                themeMode={themeMode}
                seasonalTheme={seasonalTheme}
                liquidGlass={liquidGlass}
                accentColor={activeAccentColor}
                overlay
                fadingOut={isSpyJamSplashFading}
                ready={isSpyJamSplashReady}
              />
            )}
          </div>

          {/* ─── Main Standard Views Container ─── */}
          {!isWebSpyJamOnly && (
          <div
            ref={mainViewScrollRef}
            onScroll={(e) => {
              if (currentView !== 'community') {
                viewScrollTopsRef.current[activeScrollKey] = e.currentTarget.scrollTop;
              }
            }}
            className={`relative flex-1 overflow-y-auto px-3 py-3 sm:px-5 sm:py-4 md:px-7 md:py-5 ${currentView !== 'community' ? '' : 'hidden'}`}
          >
            {showVisualizer && !showSpyJamSplash && currentView !== 'profile' && currentView !== 'ai_mix' && currentView !== 'community' && (
              <AudioVisualizer 
                isPlaying={isPlaying} 
                language={language} 
                accentColor={activeAccentColor} 
                source={currentTrack?.source} 
                audioElement={onlineAudioRef.current}
                themeMode={themeMode}
                currentTrack={currentTrack}
                isEqualizerActive={isEqualizerActive}
                onEqualizerStateChange={setIsEqualizerActive}
                onOpenEqualizer={() => setIsEqualizerOpen(true)}
              />
            )}

            {currentView === 'music_catalog' ? (
              <Suspense
                fallback={
                  <SpyJamLoadingScreen
                    themeMode={themeMode}
                    seasonalTheme={seasonalTheme}
                    liquidGlass={liquidGlass}
                    accentColor={activeAccentColor}
                    overlay
                    title="Spytify Artist"
                  />
                }
              >
                <MusicCatalogView
                  language={language}
                  accentColor={activeAccentColor}
                  themeMode={themeMode}
                  seasonalTheme={seasonalTheme}
                  liquidGlass={liquidGlass}
                  currentTrack={currentTrack}
                  isPlaying={isPlaying}
                  onTogglePlay={handleTogglePlay}
                  isAdmin={isAdminUser(currentUser)}
                  currentUser={currentUser}
                  onPlayTrack={handlePlayTrack}
                  showNotification={showNotification}
                  onApiAuthRequired={() => setIsAuthModalOpen(true)}
                  initialArtistFilter={pendingCatalogArtistId}
                  onConsumeInitialArtistFilter={() => setPendingCatalogArtistId(null)}
                />
              </Suspense>
            ) : currentView === 'albums' ? (
              <Suspense fallback={null}>
                <AlbumsView
                  albums={albums}
                  selectedAlbumId={selectedAlbumId}
                  onSelectAlbumId={setSelectedAlbumId}
                  onCreateAlbum={handleCreateAlbum}
                  onImportAlbum={(title, description, importedTracks, coverArt) =>
                    handleCreateAlbum(title, description, importedTracks, coverArt)
                  }
                  onDeleteAlbum={handleDeleteAlbum}
                  onUpdateAlbum={handleUpdateAlbum}
                  onRemoveTrackFromAlbum={handleRemoveTrackFromAlbum}
                  onPlayTrack={handlePlayTrack}
                  onPlayAlbum={handlePlayAlbum}
                  currentTrack={currentTrack}
                  isPlaying={isPlaying}
                  favorites={favorites}
                  onToggleFavorite={stableHomeHandlers.onToggleFavorite}
                  onTogglePlay={handleTogglePlay}
                  accentColor={activeAccentColor}
                  themeMode={themeMode}
                  seasonalTheme={seasonalTheme}
                  language={language}
                  availableTracks={combinedAvailableTracks}
                  onDownloadAlbum={handleDownloadAlbum}
                  onCancelDownloadAlbum={handleCancelDownloadAlbum}
                  downloadingAlbumId={downloadingAlbumId}
                  onDownloadTrack={handleDownloadTrack}
                  downloadingTrackIds={downloadingTrackIds}
                  currentUser={currentUser}
                  onPlayNext={handlePlayNextInQueue}
                  onAddToQueue={handleAddTrackToQueue}
                />
              </Suspense>
            ) : currentView === 'library' ? (
              <HomeTrendingView
                currentUser={currentUser}
                accentColor={activeAccentColor}
                language={language}
                {...stableHomeHandlers}
                currentTrack={currentTrack}
                isPlaying={isPlaying}
                favorites={favorites}
                albums={albums}
              />
            ) : currentView === 'ai_mix' ? (
              <Suspense fallback={null}>
                <AiMixView
                  currentUser={currentUser}
                  allTracks={tracks}
                  onPlayTrack={handlePlayTrack}
                  onOpenAuth={stableOpenAuth}
                  smartDjEnabled={smartDjEnabled}
                  onToggleSmartDj={stableToggleSmartDj}
                  accentColor={activeAccentColor}
                  language={language}
                  onPlaySearchResult={handlePlaySearchResult}
                  currentTrack={currentTrack}
                  isPlaying={isPlaying}
                  favorites={favorites}
                  onToggleFavorite={stableHomeHandlers.onToggleFavorite}
                />
              </Suspense>
            ) : currentView === 'profile' ? (
              <Suspense fallback={null}>
                <ProfileView
                  currentUser={currentUser}
                  language={language}
                  onUpdateLanguage={handleUpdateLanguage}
                  accentColor={accentColor}
                  themeMode={themeMode}
                  seasonalTheme={seasonalTheme}
                  liquidGlass={liquidGlass}
                  christmasSnowEnabled={christmasSnowEnabled}
                  christmasSnowMeltEnabled={christmasSnowMeltEnabled}
                  onUpdateAccentColor={handleUpdateAccentColor}
                  onToggleThemeMode={handleToggleThemeMode}
                  onSelectStandardTheme={handleSelectStandardTheme}
                  onSelectChristmasTheme={handleSelectChristmasTheme}
                  onSelectLiquidGlassTheme={handleSelectLiquidGlassTheme}
                  onToggleChristmasSnow={handleToggleChristmasSnow}
                  onToggleChristmasSnowMelt={handleToggleChristmasSnowMelt}
                  onUpdateAvatar={handleUpdateAvatar}
                  onUpdateBanner={handleUpdateBanner}
                  onUpdateDisplayName={handleUpdateDisplayName}
                  onUpdateBio={handleUpdateBio}
                  onLogout={handleLogout}
                  onOpenAuth={stableTitlebarActions.onOpenAuth}
                  onPlayTrack={handlePlayTrack}
                  screenShareFps={screenShareFps}
                  onScreenShareFpsChange={handleUpdateScreenShareFps}
                  downloadFolder={downloadFolder}
                  onChangeDownloadFolder={handleChangeDownloadFolder}
                  onOpenDownloadFolder={handleOpenDownloadFolder}
                  onOpenUpdateModal={isTauriApp ? (info) => {
                    setUpdateInfo(info);
                    setIsUpdateModalOpen(true);
                  } : undefined}
                  onUpdateAlbums={(updatedAlbums) => {
                    persistAlbumsForUser(currentUser?.id, updatedAlbums);
                    setAlbums(updatedAlbums);
                  }}
                  crossfadeDuration={crossfadeDuration}
                  onUpdateCrossfadeDuration={setCrossfadeDuration}
                  volume={volume}
                  onVolumeChange={handleVolumeChange}
                  isBackgroundPlayEnabled={isBackgroundPlayEnabled}
                  onToggleBackgroundPlay={handleToggleBackgroundPlay}
                  onStartOnboarding={handleStartOnboarding}
                  onStartSpyJamOnboarding={handleStartSpyJamOnboarding}
                  showOnboardingOnStartup={showOnboardingOnStartup}
                  onToggleShowOnboardingOnStartup={handleToggleShowOnboardingOnStartup}
                />
              </Suspense>
            ) : currentView === 'search' ? (
              <Suspense fallback={null}>
                <SearchView
                  language={language}
                  onPlaySearchResult={handlePlaySearchResult}
                  onSearchOnline={handleSearchOnline}
                  localTracks={tracks}
                  onTrackSelect={handlePlayTrack}
                  currentTrack={currentTrack}
                  accentColor={activeAccentColor}
                  initialQuery={topSearchQuery}
                  onQueryChange={setTopSearchQuery}
                  onAddToQueue={handleAddTrackToQueue}
                  onPlayNext={handlePlayNextInQueue}
                  onAddToAlbum={(track) => {
                    setTrackToAddToAlbum(track);
                    setIsAddToAlbumModalOpen(true);
                  }}
                  catalogTracks={spytifyCatalogTracks}
                  catalogArtists={spytifyCatalogArtists}
                  onOpenCatalogArtist={(artist) => {
                    setPendingCatalogArtistId(artist.id);
                    handleNavigateView('music_catalog');
                  }}
                  onPlayCatalogTrack={async (catalogTrack) => {
                    const streamUrl = await getCatalogStreamUrl(catalogTrack.id);
                    if (!streamUrl) {
                      showNotification(
                        pickLang(language, {
                          vi: 'Không tạo được link phát cho bài này.',
                          en: 'Could not create a stream URL for this track.',
                          ja: 'この曲の再生URLを作成できません。',
                          zh: '无法为该歌曲创建播放链接。',
                          ko: '이 곡의 재생 URL을 만들 수 없습니다.',
                        })
                      );
                      return;
                    }
                    const videoUrl = catalogTrack.has_video
                      ? await getCatalogVideoUrl(catalogTrack.id)
                      : null;
                    handlePlayTrack(catalogTrackToTrack(catalogTrack, streamUrl, videoUrl) as Track);
                  }}
                />
              </Suspense>
            ) : (currentView === 'youtube' || currentView === 'soundcloud' || currentView === 'audius' || currentView === 'local' || currentView === 'favorites') ? (
              (() => {
                const viewKey = currentView as LibraryAlbumViewKey;
                const runPlatformQuickTag = async (
                  platform: OnlinePlatformKey,
                  tag: PlatformQuickTag
                ) => {
                  const suffix =
                    platform === 'soundcloud'
                      ? ' (SoundCloud)'
                      : platform === 'audius'
                      ? ' (Audius 320K)'
                      : '';
                  showNotification(`${getTranslation(language, 'toast.searching')}: "${tag.label}"${suffix}...`);
                  let results: SearchResult[] = [];
                  if (tag.trendingCategory) {
                    try {
                      results = await invoke<SearchResult[]>('get_trending_hits', {
                        category: tag.trendingCategory,
                        forceRefresh: false,
                      });
                    } catch {
                      results = [];
                    }
                  }
                  if (!results || results.length === 0) {
                    results = await handleSearchOnline(tag.query, platform);
                  }
                  if (results.length > 0) {
                    handlePlaySearchResult(results[0], results);
                  }
                };
                const config =
                  viewKey === 'youtube'
                    ? {
                        badge: pickLang(language, {
                          vi: 'Thư viện YouTube',
                          en: 'YouTube Library',
                          ja: 'YouTubeライブラリ',
                          zh: 'YouTube 媒体库',
                          ko: 'YouTube 라이브러리',
                        }),
                        title: getTranslation(language, 'stream.youtubeTitle'),
                        subtitle: getTranslation(language, 'stream.youtubeSub'),
                        sourceTintColor: '#ef4444',
                        onOpenSearch: () => setCurrentView('search'),
                        quickQueries: getPlatformQuickTags('youtube', language),
                        onRunQuickQuery: (tag: PlatformQuickTag) => runPlatformQuickTag('youtube', tag),
                      }
                    : viewKey === 'soundcloud'
                    ? {
                        badge: pickLang(language, {
                          vi: 'Thư viện SoundCloud',
                          en: 'SoundCloud Library',
                          ja: 'SoundCloudライブラリ',
                          zh: 'SoundCloud 媒体库',
                          ko: 'SoundCloud 라이브러리',
                        }),
                        title: getTranslation(language, 'stream.soundcloudTitle'),
                        subtitle: getTranslation(language, 'stream.soundcloudSub'),
                        sourceTintColor: '#f97316',
                        onOpenSearch: () => setCurrentView('search'),
                        quickQueries: getPlatformQuickTags('soundcloud', language),
                        onRunQuickQuery: (tag: PlatformQuickTag) => runPlatformQuickTag('soundcloud', tag),
                      }
                    : viewKey === 'audius'
                    ? {
                        badge: pickLang(language, {
                          vi: 'Thư viện Audius Hi-Fi',
                          en: 'Audius Hi-Fi Library',
                          ja: 'Audius Hi-Fiライブラリ',
                          zh: 'Audius Hi-Fi 媒体库',
                          ko: 'Audius Hi-Fi 라이브러리',
                        }),
                        title: getTranslation(language, 'stream.audiusTitle'),
                        subtitle: getTranslation(language, 'stream.audiusSub'),
                        sourceTintColor: activeAccentColor,
                        onOpenSearch: () => setCurrentView('search'),
                        quickQueries: getPlatformQuickTags('audius', language),
                        onRunQuickQuery: (tag: PlatformQuickTag) => runPlatformQuickTag('audius', tag),
                      }
                    : viewKey === 'local'
                    ? {
                        badge: getTranslation(language, 'view.localBadge'),
                        title: getTranslation(language, 'view.localTitle'),
                        subtitle: getTranslation(language, 'view.dbSyncedCount', { count: displayedTracks.length }),
                        sourceTintColor: activeAccentColor,
                        folderPath: localFolder,
                        onSelectFolder: handleSelectFolder,
                        onSelectAudioFiles: handleSelectAudioFiles,
                        onRescanLocalFolders: () => {
                          void runScanSavedLocalFolders({ notify: true });
                        },
                        onCreateAlbumFromDownloaded: handleCreateAlbumFromDownloaded,
                        onReorderTracks: (newLocalTracks: Track[]) => {
                          setTracks(prev => {
                            const nonLocalTracks = prev.filter(t => t.source !== 'local');
                            return [...newLocalTracks, ...nonLocalTracks];
                          });
                          try {
                            const orderKeys = newLocalTracks.map(t => t.path_or_url || t.id || t.title);
                            localStorage.setItem('spytify_local_tracks_order', JSON.stringify(orderKeys));
                          } catch {}
                        },
                      }
                    : {
                        badge: getTranslation(language, 'view.favoritesBadge'),
                        title: getTranslation(language, 'view.favoritesTitle'),
                        subtitle: getTranslation(language, 'view.dbSyncedCount', { count: displayedTracks.length }),
                        sourceTintColor: '#f43f5e',
                      };

                return (
                  <Suspense fallback={null}>
                    <LibraryAlbumView
                      viewKey={viewKey}
                      badge={config.badge}
                      title={config.title}
                      subtitle={config.subtitle}
                      folderPath={config.folderPath}
                      sourceTintColor={config.sourceTintColor}
                      tracks={displayedTracks}
                      localTracks={tracks.filter(t => t.source === 'local')}
                      currentTrack={currentTrack}
                      isPlaying={isPlaying}
                      favorites={favorites}
                      volume={volume}
                      onVolumeChange={handleVolumeChange}
                      recommendMode={recommendMode}
                      onCycleRecommendMode={handleCycleRecommendMode}
                      onTrackSelect={handlePlayTrack}
                      onTogglePlay={handleTogglePlay}
                      onToggleFavorite={(id) => {
                        const t = displayedTracks.find(x => x.id === id);
                        if (t) handleToggleFavorite(t);
                      }}
                      onAddToAlbum={(track) => {
                        setTrackToAddToAlbum(track);
                        setIsAddToAlbumModalOpen(true);
                      }}
                      onDownloadTrack={handleDownloadTrack}
                      onRenameTrack={handleRenameLocalTrack}
                      downloadingTrackIds={downloadingTrackIds}
                      onOpenMobilePlayer={() => setIsMobilePlayerOpen(true)}
                      onToggleMv={handleToggleYoutubeVideo}
                      showMv={showYoutubeVideo}
                      onReorderTracks={config.onReorderTracks}
                      accentColor={activeAccentColor}
                      themeMode={themeMode}
                      seasonalTheme={seasonalTheme}
                      language={language}
                      currentUser={currentUser}
                      onSelectFolder={config.onSelectFolder}
                      onSelectAudioFiles={config.onSelectAudioFiles}
                      onRescanLocalFolders={config.onRescanLocalFolders}
                      onCreateAlbumFromDownloaded={config.onCreateAlbumFromDownloaded}
                      onOpenSearch={config.onOpenSearch}
                      quickQueries={config.quickQueries}
                      onRunQuickQuery={config.onRunQuickQuery}
                    />
                  </Suspense>
                );
              })()
            ) : null}
          </div>
          )}
        </main>
      </div>

      {/* Mini Spy Jam Bar (hiển thị khi đang trong phòng thoại / Watch Party và duyệt các mục ngoài Spy Jam) */}
      {currentView !== 'community' && !isWebSpyJamOnly && !effectiveIsMiniBar && miniSpyJamSession?.connected && (
        <div
          className={`spyjam-font h-11 px-3 sm:px-4 border-t flex items-center justify-between gap-2 sm:gap-3 flex-shrink-0 z-30 select-none backdrop-blur-xl ${
            themeMode === 'light'
              ? 'bg-white/95 border-slate-200 text-slate-900'
              : 'bg-[#0e0e13]/95 border-white/[0.08] text-zinc-100'
          }`}
        >
          {/* Left: Connected Voice Channel + Optional Active Watch Party */}
          <div
            onClick={() => {
              setCurrentView('community');
              communityVoiceActionsRef.current?.returnToVoiceRoom();
            }}
            className="flex items-center gap-2 sm:gap-2.5 min-w-0 flex-1 cursor-pointer group"
            title={language === 'vi' ? 'Bấm để quay lại phòng thoại Spy Jam' : 'Click to return to Spy Jam voice room'}
          >
            <span className="w-2 h-2 rounded-full bg-emerald-400 animate-pulse flex-shrink-0" />
            <div className="flex items-center gap-1.5 min-w-0">
              <span className="text-xs font-semibold tracking-tight truncate max-w-[130px] sm:max-w-[200px] group-hover:underline">
                {miniSpyJamSession.channelName}
              </span>
              <span className={`text-[11px] truncate hidden sm:inline max-w-[140px] ${themeMode === 'light' ? 'text-slate-500' : 'text-zinc-400'}`}>
                · {miniSpyJamSession.serverName}
              </span>
            </div>

            {miniSpyJamSession.watchPartyOpen && (
              <div
                className={`flex items-center gap-1.5 rounded-md border pl-2 pr-1 py-0.5 min-w-0 max-w-[165px] sm:max-w-[280px] ${
                  themeMode === 'light'
                    ? 'bg-slate-100 border-slate-200 text-slate-800'
                    : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                }`}
              >
                <Tv className="w-3 h-3 text-red-400 flex-shrink-0" />
                <span className="text-[11px] font-medium truncate">
                  {miniSpyJamSession.watchPartyTitle || 'Watch Party'}
                </span>
                {miniSpyJamSession.watchPartyTitle && (
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      communityVoiceActionsRef.current?.toggleWatchPartyPlayPause();
                    }}
                    className={`w-5 h-5 rounded flex items-center justify-center flex-shrink-0 cursor-pointer transition-colors ${
                      themeMode === 'light'
                        ? 'hover:bg-slate-200 text-slate-700'
                        : 'hover:bg-white/[0.12] text-zinc-200'
                    }`}
                    title={
                      miniSpyJamSession.watchPartyIsPlaying
                        ? (language === 'vi' ? 'Tạm dừng Watch Party' : 'Pause Watch Party')
                        : (language === 'vi' ? 'Phát tiếp Watch Party' : 'Play Watch Party')
                    }
                  >
                    {miniSpyJamSession.watchPartyIsPlaying ? <Pause className="w-3 h-3" /> : <Play className="w-3 h-3" />}
                  </button>
                )}
              </div>
            )}
          </div>

          {/* Right: Pro UI Monochrome Voice Controls */}
          <div className="flex items-center gap-1.5 flex-shrink-0" style={{ WebkitAppRegion: 'no-drag' } as any}>
            <button
              type="button"
              onClick={() => communityVoiceActionsRef.current?.toggleMute()}
              className={`w-8 h-8 rounded-lg border flex items-center justify-center transition-colors cursor-pointer ${
                miniSpyJamSession.isMuted
                  ? 'bg-red-500/15 border-red-500/30 text-red-400'
                  : themeMode === 'light'
                  ? 'bg-slate-100 hover:bg-slate-200 border-slate-200 text-slate-700'
                  : 'bg-[#181820] hover:bg-[#22222b] border-white/[0.08] text-zinc-300 hover:text-white'
              }`}
              title={miniSpyJamSession.isMuted ? (language === 'vi' ? 'Bật Mic' : 'Unmute Mic') : (language === 'vi' ? 'Tắt Mic' : 'Mute Mic')}
            >
              {miniSpyJamSession.isMuted ? <MicOff className="w-3.5 h-3.5" /> : <Mic className="w-3.5 h-3.5" />}
            </button>

            <button
              type="button"
              onClick={() => communityVoiceActionsRef.current?.toggleDeafen()}
              className={`w-8 h-8 rounded-lg border flex items-center justify-center transition-colors cursor-pointer ${
                miniSpyJamSession.isDeafened
                  ? 'bg-red-500/15 border-red-500/30 text-red-400'
                  : themeMode === 'light'
                  ? 'bg-slate-100 hover:bg-slate-200 border-slate-200 text-slate-700'
                  : 'bg-[#181820] hover:bg-[#22222b] border-white/[0.08] text-zinc-300 hover:text-white'
              }`}
              title={miniSpyJamSession.isDeafened ? (language === 'vi' ? 'Bật Loa' : 'Undeafen') : (language === 'vi' ? 'Tắt Loa' : 'Deafen')}
            >
              {miniSpyJamSession.isDeafened ? <VolumeX className="w-3.5 h-3.5" /> : <Headphones className="w-3.5 h-3.5" />}
            </button>

            <button
              type="button"
              onClick={() => {
                setCurrentView('community');
                communityVoiceActionsRef.current?.returnToVoiceRoom();
              }}
              className={`h-8 px-2.5 rounded-lg border text-xs font-medium flex items-center gap-1.5 transition-colors cursor-pointer ${
                themeMode === 'light'
                  ? 'bg-slate-100 hover:bg-slate-200 border-slate-200 text-slate-800'
                  : 'bg-white/[0.07] hover:bg-white/[0.12] border-white/[0.1] text-zinc-100'
              }`}
              title={language === 'vi' ? 'Quay lại phòng Spy Jam' : 'Return to Spy Jam room'}
            >
              <ArrowUpRight className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">{language === 'vi' ? 'Vào phòng' : 'Return'}</span>
            </button>

            <button
              type="button"
              onClick={() => communityVoiceActionsRef.current?.leaveVoice()}
              className="w-8 h-8 rounded-lg bg-red-500/15 hover:bg-red-500/25 border border-red-500/25 text-red-400 hover:text-red-300 flex items-center justify-center transition-colors cursor-pointer"
              title={language === 'vi' ? 'Rời phòng thoại' : 'Disconnect'}
            >
              <PhoneOff className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>
      )}

      {/* Ultra Hi-Fi Player Bar */}
      {!effectiveIsMiniBar && !isWebSpyJamOnly && (
        <PlayerBar
          language={language}
          isCompact={true}
                      isMinimized={isPlayerBarMinimized || !currentTrack}
          onToggleMinimize={() => {
              if (!currentTrack) return;
              const nextState = applyManualPlayerBarToggle(
              {
                isMinimized: isPlayerBarMinimizedRef.current,
                autoMinimizeInSpyJam: spyJamAutoMinimizeRef.current,
                manuallyMinimizedOutsideSpyJam: userManuallyMinimizedRef.current,
              },
              currentView
            );
            if (nextState.autoMinimizeInSpyJam !== spyJamAutoMinimizeRef.current) {
              spyJamAutoMinimizeRef.current = nextState.autoMinimizeInSpyJam;
              saveSpyJamAutoMinimizePreference(nextState.autoMinimizeInSpyJam);
            }
            userManuallyMinimizedRef.current = nextState.manuallyMinimizedOutsideSpyJam;
            isPlayerBarMinimizedRef.current = nextState.isMinimized;
            setIsPlayerBarMinimized(nextState.isMinimized);
          }}
          currentTrack={currentTrack}
          upcomingTrack={effectiveUpcomingTrack}
          previousTrack={previousTrack}
          upcomingModeLabel={nextTrackPopup?.modeLabel || getPlaylistModeLabel(activeQueueContext)}
          isPlaying={isPlaying}
          duration={duration}
          volume={volume}
          isFavorite={currentTrack ? favorites.has(currentTrack.id) : false}
          repeatMode={repeatMode}
          isShuffle={isShuffle}
          onToggleRepeat={() => {
            setRepeatMode(prev => {
              if (prev === 'all') return 'one';
              if (prev === 'one') return 'off';
              return 'all';
            });
          }}
          onToggleShuffle={() => setIsShuffle(p => !p)}
          onTogglePlay={handleTogglePlay}
          onPrev={handleUserPrev}
          onNext={handleUserNext}
          onSeek={handleSeek}
          onVolumeChange={handleVolumeChange}
          onToggleFavorite={() => currentTrack && handleToggleFavorite(currentTrack)}
          accentColor={activeAccentColor}
          onAddToAlbum={() => {
            if (currentTrack) {
              setTrackToAddToAlbum(currentTrack);
              setIsAddToAlbumModalOpen(true);
            }
          }}
          onDownload={handleDownloadTrack}
          isDownloading={currentTrack ? downloadingTrackIds.has(currentTrack.id) : false}
          sleepTimerMinutes={sleepTimerMinutes}
          sleepTimerRemainingSecs={sleepTimerRemainingSecs}
          onSetSleepTimer={handleSetSleepTimer}
          onToggleVisualizer={() => setShowVisualizer(p => !p)}
          showVisualizer={showVisualizer}
          themeMode={themeMode}
          recommendMode={recommendMode}
          onCycleRecommendMode={handleCycleRecommendMode}
          crossfadeDuration={crossfadeDuration}
          onUpdateCrossfadeDuration={setCrossfadeDuration}
          isCrossfading={isCrossfading}
          onOpenEqualizer={() => setIsEqualizerOpen(true)}
          isEqualizerActive={isEqualizerActive}
          isBackgroundPlayEnabled={isBackgroundPlayEnabled}
          onToggleBackgroundPlay={handleToggleBackgroundPlay}
          onToggleMv={handleToggleYoutubeVideo}
          showMv={showYoutubeVideo}
          hasLocalVideo={Boolean((currentTrack?.source === 'local' || currentTrack?.source === 'catalog') && hasLocalMp4Video)}
          hasDownloadedAudio={Boolean(currentTrackDownloadState?.hasLocalAudio)}
          hasDownloadedVideo={Boolean(currentTrackDownloadState?.hasLocalVideo)}
          isMobilePlayerOpen={isMobilePlayerOpen}
          onToggleMobilePlayer={setIsMobilePlayerOpen}
          isConnectHostActive={isConnectHostActive}
          onToggleConnectHost={isTauriApp ? handleToggleConnectHost : undefined}
          isConnectClientActive={isConnectClientActive}
          isHostOnline={isHostOnline}
          playbackTarget={connectPlaybackTarget}
          onToggleConnectClient={!isTauriApp ? handleToggleConnectClient : undefined}
          onOpenConnectModal={!isTauriApp ? () => setIsWebRemoteOpen(true) : () => setIsConnectModalOpen(true)}
          onOpenKaraoke={() => {
            setIsQueueModalOpen(false);
            setIsKaraokeModalOpen(prev => !prev);
          }}
          isKaraokeOpen={isKaraokeModalOpen}
          onOpenQueue={() => {
            setIsKaraokeModalOpen(false);
            setIsQueueModalOpen(prev => !prev);
          }}
          isQueueOpen={isQueueModalOpen}
          onToggleMiniWidget={handleToggleMiniWidget}
          isPinned={effectiveIsMiniBar || isMiniWidget}
        />
      )}

      {/* Mobile Bottom Navigation Bar (Only for Web on Mobile Phones, NEVER on Desktop Tauri) */}
      {!isTauriApp && !isWebSpyJamOnly && (
        <nav
          className={`md:hidden flex items-center justify-around border-t z-40 flex-shrink-0 pb-[env(safe-area-inset-bottom,0px)] select-none ${
            themeMode === 'light'
              ? 'bg-white/95 border-slate-200 text-slate-500'
              : 'bg-[#050508]/95 border-[#161620] text-[#777788]'
          } backdrop-blur-xl`}
        >
          {[
            { view: 'library' as ViewType, label: language === 'vi' ? 'Trang chủ' : 'Home', icon: <AudioLines className="w-4 h-4" /> },
            { view: 'search' as ViewType, label: language === 'vi' ? 'Tìm kiếm' : 'Search', icon: <Search className="w-4 h-4" /> },
            { view: 'community' as ViewType, label: 'Spy Jam', icon: <SpyJamIcon className="w-4 h-4" /> },
            { view: 'albums' as ViewType, label: 'Album', icon: <Layers className="w-4 h-4" /> },
            { view: 'profile' as ViewType, label: language === 'vi' ? 'Hồ sơ' : 'Profile', icon: <UserIcon className="w-4 h-4" /> },
          ].map((item) => {
            const isActive = currentView === item.view;
            return (
              <button
                key={item.view}
                type="button"
                onClick={() => setCurrentView(item.view)}
                className="flex-1 flex flex-col items-center justify-center gap-0.5 py-2 px-1 text-[10px] font-semibold transition-colors cursor-pointer"
                style={{ color: isActive ? activeAccentColor : undefined }}
              >
                <span>{item.icon}</span>
                <span className="truncate max-w-[64px]">{item.label}</span>
              </button>
            );
          })}
        </nav>
      )}

      {/* Karaoke & Synced Lyrics Mode Modal */}
      {!isWebSpyJamOnly && (
        <>
          {isKaraokeModalOpen && !isQueueModalOpen && !effectiveIsMiniBar && (
            <Suspense fallback={null}>
              <KaraokeModal
                isOpen={isKaraokeModalOpen && !isQueueModalOpen && !effectiveIsMiniBar}
                onClose={() => setIsKaraokeModalOpen(false)}
                currentTrack={currentTrack}
                isPlaying={isPlaying}
                duration={duration}
                onTogglePlay={handleTogglePlay}
                onPrev={handleUserPrev}
                onNext={handleUserNext}
                onSeek={handleSeek}
                onToggleVocalCut={(enabled) => {
                  setVocalCutEnabled(enabled);
                  if (enabled && currentTrack && currentTrack.source === 'youtube' && !ytMusicFallbackActiveRef.current) {
                    const curTime = currentTimeRef.current || 0;
                    fallbackToYoutubeMusicStream(currentTrack).then((ok) => {
                      if (ok && onlineAudioRef.current) {
                        onlineAudioRef.current.currentTime = curTime;
                      }
                    }).catch(() => {});
                  }
                }}
                accentColor={activeAccentColor}
                language={language}
                themeMode={themeMode}
              />
            </Suspense>
          )}

          {/* Up Next & Queue Management Modal */}
          {isQueueModalOpen && !isKaraokeModalOpen && !effectiveIsMiniBar && (
            <Suspense fallback={null}>
              <QueueModal
                isOpen={isQueueModalOpen && !isKaraokeModalOpen && !effectiveIsMiniBar}
                onClose={() => setIsQueueModalOpen(false)}
                currentTrack={currentTrack}
                isPlaying={isPlaying}
                queue={connectPlaybackTarget === 'desktop' && !isTauriApp && remoteQueue.length > 0 ? remoteQueue : (activeQueue.length > 0 ? activeQueue : getEffectiveQueue())}
                onPlayTrack={handlePlayQueueTrack}
                onReorder={handleReorderQueue}
                onSetQueueOrder={handleSetQueueOrder}
                onRemove={handleRemoveFromQueue}
                onClearQueue={() => {
                  setActiveQueue([]);
                  activeQueueRef.current = [];
                  showNotification(language === 'vi' ? 'Đã xoá hàng đợi' : 'Queue cleared');
                }}
                accentColor={activeAccentColor}
                language={language}
                isRemoteDesktop={connectPlaybackTarget === 'desktop' && !isTauriApp}
                smartDjTrack={preloadedNextTrack}
                smartDjAlternatives={preloadedAlternatives.length > 0 ? preloadedAlternatives : preloadedAlternativesRef.current}
                onAddToQueue={handleAddTrackToQueue}
                onPlayNext={handlePlayNextInQueue}
                recommendMode={recommendMode}
                onCycleRecommendMode={handleCycleRecommendMode}
                isAiLoadingSmartDj={isAiLoadingNext}
                onRefreshSmartDj={() => {
                  if (currentTrackRef.current) {
                    setIsAiLoadingNext(true);
                    fetchUpcomingForTrack(currentTrackRef.current);
                  } else {
                    const seeds = getLanguageAiSeeds(language);
                    preloadedNextTrackRef.current = seeds[0];
                    setPreloadedNextTrack(seeds[0]);
                    preloadedAlternativesRef.current = seeds.slice(1, 11);
                    setPreloadedAlternatives(seeds.slice(1, 11));
                  }
                }}
                onAddTrackToAlbum={(track) => {
                  setTrackToAddToAlbum(track);
                  setIsAddToAlbumModalOpen(true);
                }}
                onCreateAlbumFromQueue={(queueTracks, suggestedTitle) => {
                  setCreateAlbumSelectionTracks(queueTracks);
                  setCreateAlbumInitialTitle(suggestedTitle || '');
                  setCreateAlbumInitialSelectAll(true);
                  setIsCreateAlbumFromSelectionOpen(true);
                }}
                activeContextTitle={customQueueTitle || getPlaylistModeLabel(activeQueueContext)}
              />
            </Suspense>
          )}
        </>
      )}

      {/* Corner Floating Invite Stack & Message Popup (when viewing Home/Library/Search in full window) */}
      {!isTrayMode && !effectiveIsMiniBar && currentView !== 'community' && (
        bgVoiceInvites.length > 0 ? (
          <div className="fixed top-14 right-4 z-[135] w-80 max-w-[calc(100vw-2rem)]">
            <VoiceInviteDeck
              invites={bgVoiceInvites}
              anchor="top-right"
              isLight={themeMode === 'light'}
              accentColor={activeAccentColor}
              language={language}
              onAccept={handleAcceptBgVoiceInvite}
              onDecline={handleDeclineBgVoiceInvite}
            />
          </div>
        ) : bgSocialToast ? (
          <div
            onClick={handleOpenCommunityFromToast}
            className={`fixed top-14 right-4 z-[132] w-72 max-w-[calc(100vw-2rem)] rounded-2xl backdrop-blur-xl border p-3 cursor-pointer transition-all animate-in fade-in slide-in-from-top-2 duration-200 ${
              themeMode === 'light'
                ? 'bg-[#f4f2ec]/95 border-[#1f242d]/15 hover:border-[#1f242d]/30 text-[#1f242d] shadow-[0_10px_28px_rgba(15,23,42,0.12)]'
                : 'bg-[#121212]/95 border-white/12 hover:border-white/25 text-zinc-100 shadow-[0_14px_36px_rgba(0,0,0,0.65)]'
            }`}
            title="Bấm để mở Spy Jam"
          >
            <div className="flex items-center gap-2.5">
              <div
                className={`w-9 h-9 rounded-full border flex items-center justify-center shrink-0 overflow-hidden ${
                  themeMode === 'light'
                    ? 'bg-[#e5e1d8] border-[#d8d3c8] text-[#1f242d]'
                    : 'bg-white/[0.08] border-white/[0.12] text-zinc-200'
                }`}
              >
                {bgSocialToast.avatar ? (
                  <img
                    src={bgSocialToast.avatar}
                    alt={bgSocialToast.title}
                    referrerPolicy="no-referrer"
                    className="w-full h-full object-cover"
                  />
                ) : (
                  <MessageCircle className="w-4 h-4" />
                )}
              </div>
              <div className="min-w-0 flex-1">
                <p
                  className={`text-xs font-semibold truncate ${
                    themeMode === 'light' ? 'text-[#1f242d]' : 'text-zinc-100'
                  }`}
                >
                  {bgSocialToast.title}
                </p>
                <p
                  className={`text-[11px] truncate ${
                    themeMode === 'light' ? 'text-[#434a56]' : 'text-zinc-400'
                  }`}
                >
                  {bgSocialToast.body}
                </p>
              </div>
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  setBgSocialToast(null);
                }}
                className={`p-1 rounded-full shrink-0 cursor-pointer transition-colors ${
                  themeMode === 'light'
                    ? 'text-[#69707d] hover:text-[#1f242d] hover:bg-black/5'
                    : 'text-zinc-400 hover:text-white hover:bg-white/10'
                }`}
                title="Đóng"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>
        ) : null
      )}
    </div>
  );
}
