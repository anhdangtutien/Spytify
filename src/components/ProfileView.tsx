import React, { Suspense, lazy, useEffect, useState, useRef, useMemo } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { open, save } from '@tauri-apps/plugin-dialog';
import { User, UserStats, HistoryItem, Track, UserAlbum } from '../types';
import { 
  User as UserIcon, LogOut, Clock, Heart, Headphones, 
  Music, RefreshCw, Disc, Palette, Camera, Trash2, 
  Check, Sparkles, Shield, Sun, Moon, Download, Database, HardDriveDownload,
  Cloud, CloudLightning, Key, ChevronDown, ChevronUp, Globe,
  Folder, FolderOpen, FolderDown, Copy, CheckCheck, ExternalLink, Zap, Power,
  Volume2, Sliders, RotateCcw, Search, Edit3,
  ShieldCheck, CheckCircle2, AlertCircle, Info, Lock,
  KeyRound, AlertTriangle, ArrowUpRight,
  Eye, EyeOff, X, Compass, Crop, Snowflake, TreePine, Droplets, Wrench, MessageCircle, Mail, Send, Image as ImageIcon, Upload
} from 'lucide-react';
import { SpytifyBrandLogo } from './Icons';
import { getContrastTextColor, getReadableAccentColor } from '../utils/trackUtils';
import { openUrl } from '@tauri-apps/plugin-opener';
import { 
  getStoredSupabaseConfig, getCustomSupabaseConfig, saveStoredSupabaseConfig, resetToDefaultSupabase,
  isSupabaseConfigured, cloudSyncPush, cloudSyncPull, SUPABASE_SCHEMA_SQL, testSupabaseConnection,
  getDeletedAlbumIds,
  mergeCloudAlbumsWithLocal,
  cloudSetTwoFactor,
  cloudSetTwoFactorScope,
  cloudResetUserPassword,
  cloudFetchProfilesBasicByIds,
  extractGoogleAvatarFromSessionUser,
  getSupabaseClient,
  isRealPasswordHash,
  submitSupportTicket,
  SupportTicketAttachment,
  SupportTicketCategory,
  cloudLogoutAllDevices,
} from '../services/supabase';
import { generateTotpSecret, getOtpAuthUrl, getQrCodeImageUrl, verifyTotp } from '../services/totp';
import {
  checkStartupUpdatePolicy,
  CURRENT_VERSION,
  fetchLatestReleaseForRepair,
  isStartupUpdateNotifyEnabled,
  setStartupUpdateNotifyEnabled,
  UpdateInfo,
} from '../services/updater';
import { openWebsite, getWebsiteUrl, setWebsiteUrl, DEFAULT_WEBSITE_URL } from '../services/website';

const DEVELOPER_GITHUB_URL = 'https://github.com/anhdangtutien/Spytify';
const DEVELOPER_SUPPORT_EMAIL = 'spytifycorp@gmail.com';
const DEVELOPER_TERMS_URL = 'https://www.spytify.stream/terms.html';

type SupportTicketDraftImage = SupportTicketAttachment & { id: string; sizeBytes: number };

interface SupportTicketDraft {
  category: SupportTicketCategory;
  email: string;
  title: string;
  description: string;
  images: SupportTicketDraftImage[];
}

const SUPPORT_TICKET_DRAFT_KEY = 'spytify_support_ticket_draft_v1';
let inMemoryTicketDraft: SupportTicketDraft | null = null;

function loadSupportTicketDraft(): SupportTicketDraft | null {
  if (inMemoryTicketDraft) return inMemoryTicketDraft;
  try {
    if (typeof sessionStorage === 'undefined') return null;
    const raw = sessionStorage.getItem(SUPPORT_TICKET_DRAFT_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return null;
    const allowedCategories: SupportTicketCategory[] = ['bug', 'security', 'account', 'feature', 'other'];
    const category: SupportTicketCategory = allowedCategories.includes(parsed.category)
      ? parsed.category
      : 'bug';
    const images: SupportTicketDraftImage[] = Array.isArray(parsed.images)
      ? parsed.images
          .filter(
            (img: any): img is SupportTicketDraftImage =>
              Boolean(
                img &&
                  typeof img.id === 'string' &&
                  typeof img.name === 'string' &&
                  typeof img.mimeType === 'string' &&
                  typeof img.dataUrl === 'string' &&
                  img.dataUrl.startsWith('data:image/')
              )
          )
          .slice(0, 3)
          .map((img: any) => ({
            id: img.id,
            name: img.name,
            mimeType: img.mimeType,
            dataUrl: img.dataUrl,
            sizeBytes: Number(img.sizeBytes) || 0,
          }))
      : [];
    const draft: SupportTicketDraft = {
      category,
      email: typeof parsed.email === 'string' ? parsed.email : '',
      title: typeof parsed.title === 'string' ? parsed.title : '',
      description: typeof parsed.description === 'string' ? parsed.description : '',
      images,
    };
    inMemoryTicketDraft = draft;
    return draft;
  } catch {
    return null;
  }
}

function saveSupportTicketDraft(draft: SupportTicketDraft): void {
  inMemoryTicketDraft = draft;
  try {
    if (typeof sessionStorage === 'undefined') return;
    sessionStorage.setItem(SUPPORT_TICKET_DRAFT_KEY, JSON.stringify(draft));
  } catch {
    // Preserve text fields in sessionStorage even if large base64 images exceed quota;
    // inMemoryTicketDraft still keeps the full images across tab switches.
    try {
      sessionStorage.setItem(
        SUPPORT_TICKET_DRAFT_KEY,
        JSON.stringify({ ...draft, images: [] })
      );
    } catch {}
  }
}

function clearSupportTicketDraft(): void {
  inMemoryTicketDraft = null;
  try {
    if (typeof sessionStorage === 'undefined') return;
    sessionStorage.removeItem(SUPPORT_TICKET_DRAFT_KEY);
  } catch {}
}
import { LanguageCode, SUPPORTED_LANGUAGES, getTranslation, pickLang } from '../locales/i18n';
import {
  getSpyAvatars,
  getSpyAvatarPresetId,
  resolveThemedPresetAvatar,
  SPY_AVATARS,
} from '../utils/spyAvatars';
import { evaluatePasswordStrength } from '../utils/authValidation';
import { detectReadableDevicePlatform, getReadableDevicePlatformSync } from '../utils/devicePlatform';
import { PasswordStrengthMeter } from './PasswordStrengthMeter';
import { ImageCropModal } from './ImageCropModal';
import { FeatureNoticeModal, FeatureNoticeState } from './FeatureNoticeModal';
import {
  pauseAccountLifecycle,
  deleteAccountLifecycle,
  matchesDeleteConfirmation,
} from '../services/accountLifecycle';
import { clearAppCache } from '../services/cacheCleanup';
import {
  PerformanceMode,
  PERFORMANCE_TIER_FPS,
  getPerformanceMode,
  setPerformanceMode,
} from '../utils/performanceMode';
import { detectGpuInfo, shortGpuName } from '../utils/gpuInfo';
import {
  DiscordRpcStatus,
  clearDiscordRpcPresence,
  getDiscordRpcStatus,
  isDiscordRpcEnabled,
  setDiscordRpcEnabled,
  testDiscordRpcConnection,
} from '../services/discordRpc';
import {
  resolveWebOAuthRedirectUrl,
  WEB_OAUTH_PENDING_KEY,
  WEB_OAUTH_RETURN_PATH_KEY,
  PENDING_GOOGLE_AVATAR_UID_KEY,
  PASSWORD_RESET_OTP_ACTIVE_KEY,
} from '../utils/oauthRedirect';

const RecapModal = lazy(() =>
  import('./RecapModal').then(m => ({ default: m.RecapModal }))
);

interface ProfileViewProps {
  currentUser: User | null;
  accentColor: string;
  themeMode: 'dark' | 'light';
  seasonalTheme?: 'none' | 'christmas';
  liquidGlass?: boolean;
  christmasSnowEnabled?: boolean;
  christmasSnowMeltEnabled?: boolean;
  onUpdateAccentColor: (color: string) => void;
  onToggleThemeMode: () => void;
  onSelectStandardTheme?: (mode: 'dark' | 'light') => void;
  onSelectChristmasTheme?: (subMode?: 'dark' | 'light') => void;
  onSelectLiquidGlassTheme?: (subMode?: 'dark' | 'light') => void;
  onToggleChristmasSnow?: () => void;
  onToggleChristmasSnowMelt?: () => void;
  onUpdateAvatar: (avatarBase64: string) => void;
  onUpdateBanner?: (banner: string | null, bannerColor?: string | null, localFullResBanner?: string | null) => void;
  onUpdateDisplayName?: (displayName: string) => void;
  onUpdateBio: (bio: string) => void;
  onLogout: () => void;
  onOpenAuth: () => void;
  onPlayTrack: (track: Track) => void;
  language?: LanguageCode;
  onUpdateLanguage?: (lang: LanguageCode) => void;
  downloadFolder?: string;
  onChangeDownloadFolder?: () => void;
  onOpenDownloadFolder?: () => void;
  onOpenUpdateModal?: (info: UpdateInfo) => void;
  onUpdateAlbums: (albums: UserAlbum[]) => void;
  screenShareFps?: 30 | 60;
  onScreenShareFpsChange?: (fps: 30 | 60) => void;
  crossfadeDuration?: number;
  onUpdateCrossfadeDuration?: (durationSecs: number) => void;
  volume?: number;
  onVolumeChange?: (volume: number) => void;
  isBackgroundPlayEnabled?: boolean;
  onToggleBackgroundPlay?: () => void;
  isStandaloneWebMode?: boolean;
  onStartOnboarding?: () => void;
  onStartSpyJamOnboarding?: () => void;
  showOnboardingOnStartup?: boolean;
  onToggleShowOnboardingOnStartup?: (enabled: boolean) => void;
}

// 8 Curated Spy / Classified Theme Colors
export const THEME_PALETTE = [
  { key: 'crimson', name: 'Crimson Red', hex: '#FF2A55', desc: 'Báo động đỏ (Mặc định)' },
  { key: 'cyan', name: 'Cyber Cyan', hex: '#00E5FF', desc: 'Công nghệ Neon' },
  { key: 'gold', name: 'Solar Gold', hex: '#FFE600', desc: 'Đặc vụ Hoàng kim' },
  { key: 'green', name: 'Matrix Green', hex: '#10B981', desc: 'Mạng ngầm Terminal' },
  { key: 'violet', name: 'Phantom Violet', hex: '#A855F7', desc: 'Bóng ma Tàng hình' },
  { key: 'white', name: 'Titanium White', hex: '#FFFFFF', desc: 'Đơn sắc Tối giản' },
  { key: 'orange', name: 'Agent Orange', hex: '#FF6B00', desc: 'Tác chiến Sa mạc' },
  { key: 'blue', name: 'Cobalt Blue', hex: '#3B82F6', desc: 'Tình báo Biển sâu' },
];

export { SPY_AVATARS };

export const ProfileView: React.FC<ProfileViewProps> = ({
  currentUser,
  accentColor: rawAccentColor,
  themeMode,
  seasonalTheme = 'christmas',
  liquidGlass = false,
  christmasSnowEnabled = true,
  christmasSnowMeltEnabled = true,
  onUpdateAccentColor,
  onToggleThemeMode,
  onSelectStandardTheme,
  onSelectChristmasTheme,
  onSelectLiquidGlassTheme,
  onToggleChristmasSnow,
  onToggleChristmasSnowMelt,
  onUpdateAvatar,
  onUpdateBanner,
  onUpdateDisplayName,
  onUpdateBio,
  onLogout,
  onOpenAuth,
  onPlayTrack,
  language = 'vi',
  onUpdateLanguage,
  downloadFolder = '',
  onChangeDownloadFolder,
  onOpenDownloadFolder,
  isStandaloneWebMode = false,
  onOpenUpdateModal,
  onUpdateAlbums,
  crossfadeDuration = 5,
  onUpdateCrossfadeDuration,
  volume,
  onVolumeChange,
  isBackgroundPlayEnabled = true,
  onToggleBackgroundPlay,
  onStartOnboarding,
  onStartSpyJamOnboarding,
  showOnboardingOnStartup = false,
  onToggleShowOnboardingOnStartup,
}) => {
  const accentColor = getReadableAccentColor(rawAccentColor, themeMode);
  const themedPresets = getSpyAvatars(themeMode);
  const activePresetId = getSpyAvatarPresetId(currentUser?.avatar);
  const resolvedUserAvatar = resolveThemedPresetAvatar(currentUser?.avatar, themeMode) || '';
  const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
  const [displayNameInput, setDisplayNameInput] = useState(currentUser?.display_name || '');
  useEffect(() => {
    setDisplayNameInput(currentUser?.display_name || '');
  }, [currentUser?.display_name]);
  const [currentCrossfade, setCurrentCrossfade] = useState<number>(() => {
    try {
      const v = localStorage.getItem('spytify_crossfade_duration');
      return v !== null ? parseInt(v, 10) : crossfadeDuration;
    } catch {
      return crossfadeDuration;
    }
  });

  useEffect(() => {
    setCurrentCrossfade(crossfadeDuration);
  }, [crossfadeDuration]);

  const handleUpdateCrossfade = (secs: number) => {
    setCurrentCrossfade(secs);
    try {
      localStorage.setItem('spytify_crossfade_duration', String(secs));
    } catch {}
    onUpdateCrossfadeDuration?.(secs);
  };
  const [stats, setStats] = useState<UserStats>({ total_played: 0, favorite_count: 0, top_artist: null });
  const [history, setHistory] = useState<HistoryItem[]>([]);
  const [loading, setLoading] = useState(false);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const bannerFileInputRef = useRef<HTMLInputElement>(null);
  const backupInputRef = useRef<HTMLInputElement>(null);
  const albumsStorageKey = currentUser
    ? `spytify_user_albums_${currentUser.id}`
    : 'spytify_user_albums_guest';

  // Close to Tray, Launch on Startup & Updater state
  const [closeToTray, setCloseToTray] = useState<boolean>(() => {
    const saved = localStorage.getItem('spytify_close_to_tray');
    return saved !== 'false';
  });
  const [launchOnStartup, setLaunchOnStartup] = useState<boolean>(() => {
    try {
      return localStorage.getItem('spytify_launch_on_startup') === 'true';
    } catch {
      return false;
    }
  });
  const [isTogglingStartup, setIsTogglingStartup] = useState(false);
  const [launchStartupMsg, setLaunchStartupMsg] = useState<string | null>(null);
  const [isCheckingUpdate, setIsCheckingUpdate] = useState(false);
  const [isPreparingRepair, setIsPreparingRepair] = useState(false);
  const [updateStatusMsg, setUpdateStatusMsg] = useState<string | null>(null);
  const [copiedContactItem, setCopiedContactItem] = useState<'email' | 'diagnostics' | 'ticket_id' | null>(null);
  const [notifyUpdateOnStartup, setNotifyUpdateOnStartup] = useState<boolean>(() =>
    isStartupUpdateNotifyEnabled()
  );
  const [accountActionModal, setAccountActionModal] = useState<'pause' | 'delete' | null>(null);
  const [deleteConfirmInput, setDeleteConfirmInput] = useState('');
  const [accountActionLoading, setAccountActionLoading] = useState(false);
  const [accountActionError, setAccountActionError] = useState<string | null>(null);
  const [showClearCacheModal, setShowClearCacheModal] = useState(false);
  const [isClearingCache, setIsClearingCache] = useState(false);
  const [clearCacheStatusMsg, setClearCacheStatusMsg] = useState<string | null>(null);
  const [showRecapModal, setShowRecapModal] = useState(false);
  const [recapHistory, setRecapHistory] = useState<HistoryItem[] | null>(null);
  const [discordRpcEnabled, setDiscordRpcEnabledState] = useState<boolean>(() =>
    isDiscordRpcEnabled()
  );
  const [perfMode, setPerfMode] = useState<PerformanceMode>(() => getPerformanceMode());
  const gpuInfo = useMemo(() => detectGpuInfo(), []);

  const [gpuAccelEnabled, setGpuAccelEnabled] = useState(true);
  const [gpuRestartNeeded, setGpuRestartNeeded] = useState(false);
  const [gpuDetailsOpen, setGpuDetailsOpen] = useState(false);

  useEffect(() => {
    const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
    if (!canInvoke) {
      try {
        const saved = localStorage.getItem('spytify_hardware_acceleration');
        if (saved === '0' || saved === '1') setGpuAccelEnabled(saved === '1');
      } catch {}
      return;
    }
    invoke<boolean>('get_gpu_acceleration_pref')
      .then(enabled => setGpuAccelEnabled(Boolean(enabled)))
      .catch(() => {});
  }, []);

  const handleToggleGpuAcceleration = () => {
    const next = !gpuAccelEnabled;
    setGpuAccelEnabled(next);
    try {
      localStorage.setItem('spytify_hardware_acceleration', next ? '1' : '0');
    } catch {}
    const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
    if (!canInvoke) return;
    invoke('set_gpu_acceleration_pref', { enabled: next })
      .then(() => setGpuRestartNeeded(true))
      .catch(() => setGpuRestartNeeded(false));
  };
  const [discordRpcStatus, setDiscordRpcStatus] = useState<DiscordRpcStatus>(() =>
    getDiscordRpcStatus()
  );
  const [isTestingDiscordRpc, setIsTestingDiscordRpc] = useState(false);
  const [featureNotice, setFeatureNotice] = useState<FeatureNoticeState | null>(null);

  useEffect(() => {
    const onRpcStatus = (ev: Event) => {
      const detail = (ev as CustomEvent<DiscordRpcStatus>).detail;
      if (detail) setDiscordRpcStatus(detail);
    };
    window.addEventListener('spytify:discord-rpc-status', onRpcStatus as EventListener);
    return () => {
      window.removeEventListener('spytify:discord-rpc-status', onRpcStatus as EventListener);
    };
  }, []);

  const handleOpenRecap = async () => {
    setShowRecapModal(true);
    if (currentUser && !isWebShim) {
      try {
        const rows = await invoke<HistoryItem[]>('db_get_history', {
          userId: currentUser.id,
          limit: 200,
        });
        if (Array.isArray(rows) && rows.length > 0) {
          setRecapHistory(rows);
        }
      } catch {}
    }
  };

  const handleToggleDiscordRpc = (next: boolean) => {
    setDiscordRpcEnabledState(next);
    setDiscordRpcEnabled(next);
    if (!next) {
      clearDiscordRpcPresence().catch(() => {});
    }
    window.dispatchEvent(new CustomEvent('spytify:discord-rpc-changed', { detail: { enabled: next } }));
  };

  const handleSelectPerformanceMode = (next: PerformanceMode) => {
    setPerfMode(next);
    setPerformanceMode(next);
  };

  const handleConfirmClearCache = async () => {
    if (isClearingCache) return;
    setIsClearingCache(true);
    try {
      const summary = await clearAppCache();
      const totalItems =
        summary.clearedStorageKeys + summary.clearedCacheBuckets + summary.clearedDesktopItems;
      setClearCacheStatusMsg(
        totalItems > 0
          ? pickLang(language, {
              vi: `Đã dọn ${totalItems} mục bộ nhớ đệm tạm thời.`,
              en: `Cleared ${totalItems} temporary cache items.`,
              ja: `一時キャッシュを${totalItems}件削除しました。`,
              zh: `已清理 ${totalItems} 项临时缓存。`,
              ko: `임시 캐시 ${totalItems}개 항목을 정리했습니다.`,
            })
          : pickLang(language, {
              vi: 'Bộ nhớ đệm hiện đã sạch.',
              en: 'App cache is already clean.',
              ja: 'キャッシュはすでに空です。',
              zh: '应用缓存已清空。',
              ko: '앱 캐시가 이미 비어 있습니다.',
            })
      );
      setShowClearCacheModal(false);
    } finally {
      setIsClearingCache(false);
    }
  };

  useEffect(() => {
    if (!clearCacheStatusMsg) return;
    const timer = setTimeout(() => setClearCacheStatusMsg(null), 6000);
    return () => clearTimeout(timer);
  }, [clearCacheStatusMsg]);

  const renderClearCacheSection = (variant: 'card' | 'row' | 'mobile') => {
    const title = pickLang(language, {
      vi: 'Bộ nhớ đệm (App Cache)',
      en: 'App Cache',
      ja: 'アプリキャッシュ (App Cache)',
      zh: '应用缓存 (App Cache)',
      ko: '앱 캐시 (App Cache)',
    });
    const desc = pickLang(language, {
      vi: 'Xóa dữ liệu đệm tạm thời (cache tìm kiếm, avatar, file cập nhật tạm). Không xóa tài khoản, album hay nhạc đã tải.',
      en: 'Clear temporary search, avatar, and updater caches. Preserves accounts, albums, settings, and offline music.',
      ja: '検索・アバター・更新用の一時キャッシュを削除します。アカウント、アルバム、設定、オフライン音楽は保持されます。',
      zh: '清理临时搜索、头像和更新缓存。不会影响账号、专辑、设置或已下载的离线音乐。',
      ko: '검색, 아바타, 업데이트 임시 캐시를 정리합니다. 계정, 앨범, 설정 및 오프라인 음악은 유지됩니다.',
    });
    const btnLabel = pickLang(language, {
      vi: 'Dọn cache',
      en: 'Clear Cache',
      ja: 'キャッシュを削除',
      zh: '清理缓存',
      ko: '캐시 지우기',
    });

    if (variant === 'mobile') {
      return (
        <div className="pt-2 border-t border-white/5 space-y-1.5 text-xs">
          <div className="flex items-center justify-between gap-2">
            <div className="min-w-0">
              <p className={themeMode === 'light' ? 'text-slate-800 font-semibold' : 'text-zinc-200 font-semibold'}>
                {title}
              </p>
              <p className="text-[11px] text-zinc-400 leading-tight mt-0.5">
                {pickLang(language, {
                  vi: 'Dọn dữ liệu đệm tạm thời',
                  en: 'Remove temporary cache files',
                  ja: '一時キャッシュファイルを削除',
                  zh: '清除临时缓存文件',
                  ko: '임시 캐시 파일 삭제',
                })}
              </p>
            </div>
            <button
              type="button"
              onClick={() => setShowClearCacheModal(true)}
              className="px-3 py-1.5 rounded-lg text-[11px] font-semibold border border-white/10 bg-white/5 hover:bg-white/10 text-white flex items-center gap-1.5 cursor-pointer transition-colors shrink-0"
            >
              <Trash2 className="w-3.5 h-3.5 text-zinc-400" />
              <span>{btnLabel}</span>
            </button>
          </div>
          {clearCacheStatusMsg && (
            <p className="text-[11px] text-emerald-400">{clearCacheStatusMsg}</p>
          )}
        </div>
      );
    }

    const inner = (
      <>
        <div className="flex items-center gap-3 min-w-0">
          {variant === 'card' && (
            <div
              className={`w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 ${
                isLight ? 'bg-slate-100 text-slate-700' : 'bg-white/[0.05] text-zinc-300'
              }`}
            >
              <Trash2 className="w-4 h-4" />
            </div>
          )}
          <div className="min-w-0">
            <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
              {title}
            </p>
            <p className={`text-xs mt-0.5 leading-relaxed ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
              {desc}
            </p>
            {clearCacheStatusMsg && (
              <p className="text-xs text-emerald-400 mt-1">{clearCacheStatusMsg}</p>
            )}
          </div>
        </div>
        <button
          type="button"
          onClick={() => setShowClearCacheModal(true)}
          className={`${btnSecondaryCls} flex items-center gap-1.5 self-start sm:self-center shrink-0`}
        >
          <Trash2 className="w-3.5 h-3.5 text-zinc-400" />
          <span>{btnLabel}</span>
        </button>
      </>
    );

    return variant === 'card' ? (
      <div className={`${cardCls} p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3`}>
        {inner}
      </div>
    ) : (
      <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        {inner}
      </div>
    );
  };

  const openAccountActionModal = (mode: 'pause' | 'delete') => {
    setAccountActionModal(mode);
    setDeleteConfirmInput('');
    setAccountActionError(null);
  };

  const handleConfirmAccountAction = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!currentUser || !accountActionModal || accountActionLoading) return;
    if (accountActionModal === 'delete' && !matchesDeleteConfirmation(deleteConfirmInput, currentUser.username)) {
      setAccountActionError(
        pickLang(language, {
          vi: `Vui lòng nhập chính xác "@${currentUser.username}" để xác nhận.`,
          en: `Please type "@${currentUser.username}" to confirm.`,
          ja: `確認のため「@${currentUser.username}」を正確に入力してください。`,
          zh: `请输入“@${currentUser.username}”以确认删除。`,
          ko: `확인을 위해 "@${currentUser.username}"을(를) 정확히 입력해 주세요.`,
        })
      );
      return;
    }

    setAccountActionLoading(true);
    setAccountActionError(null);
    try {
      if (accountActionModal === 'pause') {
        await pauseAccountLifecycle(currentUser);
      } else {
        await deleteAccountLifecycle(currentUser);
      }
      setAccountActionModal(null);
      setDeleteConfirmInput('');
      onLogout();
    } catch (err: any) {
      setAccountActionError(
        err?.message ||
          pickLang(language, {
            vi: 'Không thể thực hiện thao tác lúc này.',
            en: 'Unable to complete this action right now.',
            ja: '現在この操作を完了できません。',
            zh: '暂时无法完成此操作。',
            ko: '지금은 이 작업을 완료할 수 없습니다.',
          })
      );
    } finally {
      setAccountActionLoading(false);
    }
  };
  const [userBio, setUserBio] = useState(() => {
    try {
      return localStorage.getItem('spytify_user_bio') || getTranslation(language, 'settings.defaultBio');
    } catch {
      return getTranslation(language, 'settings.defaultBio');
    }
  });
  const [isEditingBio, setIsEditingBio] = useState(false);

  useEffect(() => {
    invoke<boolean>('get_launch_on_startup')
      .then((enabled) => {
        const val = Boolean(enabled);
        setLaunchOnStartup(val);
        try {
          localStorage.setItem('spytify_launch_on_startup', val ? 'true' : 'false');
        } catch {}
      })
      .catch(() => {});
  }, []);

  const handleToggleLaunchOnStartup = async (enabled: boolean) => {
    setIsTogglingStartup(true);
    setLaunchStartupMsg(null);
    try {
      const actual = await invoke<boolean>('set_launch_on_startup', { enabled });
      setLaunchOnStartup(Boolean(actual));
      try {
        localStorage.setItem('spytify_launch_on_startup', actual ? 'true' : 'false');
      } catch {}
      setLaunchStartupMsg(
        actual
          ? getTranslation(language, 'settings.launchEnabledToast')
          : getTranslation(language, 'settings.launchDisabledToast')
      );
    } catch (e: any) {
      setLaunchStartupMsg(
        typeof e === 'string' || e?.message
          ? String(typeof e === 'string' ? e : e.message)
          : getTranslation(language, 'settings.startupChangeError')
      );
    } finally {
      setIsTogglingStartup(false);
    }
  };

  const handleToggleCloseToTray = async (enabled: boolean) => {
    setCloseToTray(enabled);
    localStorage.setItem('spytify_close_to_tray', enabled ? 'true' : 'false');
    try {
      await invoke('set_close_to_tray', { enabled });
    } catch (e) {
      console.warn('Failed to set close to tray in backend:', e);
    }
  };

  const handleManualCheckUpdate = async () => {
    setIsCheckingUpdate(true);
    setUpdateStatusMsg(null);
    try {
      const res = await checkStartupUpdatePolicy(true);
      if (res && res.hasUpdate && res.info) {
        if (onOpenUpdateModal) {
          onOpenUpdateModal(res.info);
        }
      } else {
        setUpdateStatusMsg(getTranslation(language, 'settings.latestVersion', { version: `v${CURRENT_VERSION}` }));
        setTimeout(() => setUpdateStatusMsg(null), 4000);
      }
    } catch (e: any) {
      setUpdateStatusMsg(
        getTranslation(language, 'settings.updateCheckError', { error: e?.message || String(e) })
      );
      setTimeout(() => setUpdateStatusMsg(null), 5000);
    } finally {
      setIsCheckingUpdate(false);
    }
  };

  const handleRepairReinstallApp = async () => {
    setIsPreparingRepair(true);
    setUpdateStatusMsg(null);
    try {
      const repairInfo = await fetchLatestReleaseForRepair();
      if (onOpenUpdateModal) {
        onOpenUpdateModal(repairInfo);
      }
    } catch (e: any) {
      setUpdateStatusMsg(
        getTranslation(language, 'settings.updateCheckError', { error: e?.message || String(e) })
      );
      setTimeout(() => setUpdateStatusMsg(null), 5000);
    } finally {
      setIsPreparingRepair(false);
    }
  };

  const handleCopyContactItem = async (key: 'email' | 'diagnostics' | 'ticket_id', value: string) => {
    try {
      await navigator.clipboard.writeText(value);
      setCopiedContactItem(key);
      setTimeout(() => {
        setCopiedContactItem(prev => (prev === key ? null : prev));
      }, 2000);
    } catch {}
  };

  const handleOpenContactUrl = async (url: string) => {
    try {
      await openUrl(url);
    } catch {
      window.open(url, '_blank', 'noopener,noreferrer');
    }
  };

  // Popup Gửi Ticket / Báo lỗi tới Email Nhà phát triển (tự lưu nháp khi thoát hoặc chuyển tab)
  const initialTicketDraft = loadSupportTicketDraft();
  const [showBugTicketModal, setShowBugTicketModal] = useState(false);
  const [ticketCategory, setTicketCategory] = useState<SupportTicketCategory>(
    initialTicketDraft?.category || 'bug'
  );
  const [isTicketCategoryOpen, setIsTicketCategoryOpen] = useState(false);
  const ticketCategoryDropdownRef = useRef<HTMLDivElement | null>(null);
  const [ticketEmail, setTicketEmail] = useState(initialTicketDraft?.email || '');
  const [ticketGoogleEmail, setTicketGoogleEmail] = useState<string | null>(null);
  const [ticketTitle, setTicketTitle] = useState(initialTicketDraft?.title || '');
  const [ticketDescription, setTicketDescription] = useState(initialTicketDraft?.description || '');
  const [ticketImages, setTicketImages] = useState<SupportTicketDraftImage[]>(
    initialTicketDraft?.images || []
  );
  const [ticketImageDragging, setTicketImageDragging] = useState(false);
  const ticketImageInputRef = useRef<HTMLInputElement | null>(null);
  const [ticketSubmitting, setTicketSubmitting] = useState(false);
  const [ticketError, setTicketError] = useState<string | null>(null);
  const [ticketDeviceInfo, setTicketDeviceInfo] = useState<string>(() => getReadableDevicePlatformSync());
  const [ticketResult, setTicketResult] = useState<{
    ticketId: string;
    emailSent: boolean;
    supportEmail: string;
  } | null>(null);

  useEffect(() => {
    const hasDraftContent =
      ticketCategory !== 'bug' ||
      Boolean(ticketTitle) ||
      Boolean(ticketDescription) ||
      ticketImages.length > 0;
    if (!hasDraftContent) {
      clearSupportTicketDraft();
      return;
    }
    saveSupportTicketDraft({
      category: ticketCategory,
      email: ticketEmail,
      title: ticketTitle,
      description: ticketDescription,
      images: ticketImages,
    });
  }, [ticketCategory, ticketEmail, ticketTitle, ticketDescription, ticketImages]);

  useEffect(() => {
    if (!showBugTicketModal) {
      setIsTicketCategoryOpen(false);
      return;
    }
    if (!isTicketCategoryOpen) return;
    const handlePointerDown = (event: MouseEvent) => {
      if (
        ticketCategoryDropdownRef.current &&
        !ticketCategoryDropdownRef.current.contains(event.target as Node)
      ) {
        setIsTicketCategoryOpen(false);
      }
    };
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setIsTicketCategoryOpen(false);
      }
    };
    document.addEventListener('mousedown', handlePointerDown);
    document.addEventListener('keydown', handleKeyDown);
    return () => {
      document.removeEventListener('mousedown', handlePointerDown);
      document.removeEventListener('keydown', handleKeyDown);
    };
  }, [showBugTicketModal, isTicketCategoryOpen]);

  const handleOpenBugTicketModal = () => {
    const profileEmail = (currentUser?.email || '').trim().toLowerCase();
    const validProfileEmail = profileEmail.includes('@') ? profileEmail : '';
    const savedDraft = loadSupportTicketDraft();
    setTicketCategory(savedDraft?.category || 'bug');
    setIsTicketCategoryOpen(false);
    setTicketEmail(savedDraft?.email?.trim() ? savedDraft.email : validProfileEmail);
    setTicketGoogleEmail(validProfileEmail || null);
    setTicketTitle(savedDraft?.title || '');
    setTicketDescription(savedDraft?.description || '');
    setTicketImages(savedDraft?.images || []);
    setTicketImageDragging(false);
    setTicketError(null);
    setTicketResult(null);
    setShowBugTicketModal(true);

    void detectReadableDevicePlatform()
      .then((formatted) => {
        if (formatted) setTicketDeviceInfo(formatted);
      })
      .catch(() => {});

    if (isSupabaseConfigured()) {
      void (async () => {
        try {
          const sb = getSupabaseClient();
          const { data: sessData } = (await sb?.auth.getSession()) || {};
          const sessionEmail = sessData?.session?.user?.email?.trim().toLowerCase() || '';
          if (sessionEmail && sessionEmail.includes('@')) {
            setTicketGoogleEmail(sessionEmail);
            setTicketEmail((prev) => (prev.trim() ? prev : sessionEmail));
          }
        } catch {}
      })();
    }
  };

  const handleClearBugTicketDraft = () => {
    clearSupportTicketDraft();
    const profileEmail = (currentUser?.email || '').trim().toLowerCase();
    const fallbackEmail =
      ticketGoogleEmail || (profileEmail.includes('@') ? profileEmail : '');
    setTicketCategory('bug');
    setTicketEmail(fallbackEmail);
    setTicketTitle('');
    setTicketDescription('');
    setTicketImages([]);
    setTicketError(null);
  };

  const MAX_TICKET_IMAGES = 3;
  const MAX_TICKET_IMAGE_BYTES = 850 * 1024;

  const estimateBase64Bytes = (dataUrl: string): number => {
    const commaIdx = dataUrl.indexOf(',');
    if (commaIdx < 0) return 0;
    const b64 = dataUrl.slice(commaIdx + 1);
    const pad = b64.endsWith('==') ? 2 : b64.endsWith('=') ? 1 : 0;
    return Math.max(0, Math.floor((b64.length * 3) / 4) - pad);
  };

  const compressSupportImageFile = (file: File, fallbackIdx: number): Promise<SupportTicketAttachment & { id: string; sizeBytes: number }> =>
    new Promise((resolve, reject) => {
      const mime = String(file.type || '').toLowerCase();
      if (!mime.startsWith('image/') || mime === 'image/svg+xml') {
        reject(new Error('INVALID_IMAGE_TYPE'));
        return;
      }
      const allowedDirect = new Set(['image/png', 'image/jpeg', 'image/jpg', 'image/webp', 'image/gif']);
      const cleanName = (file.name || '').trim() || `screenshot-${fallbackIdx + 1}.png`;
      const reader = new FileReader();
      reader.onerror = () => reject(new Error('READ_FAILED'));
      reader.onload = () => {
        const rawDataUrl = typeof reader.result === 'string' ? reader.result : '';
        if (!rawDataUrl) {
          reject(new Error('READ_FAILED'));
          return;
        }
        if (allowedDirect.has(mime) && file.size <= 350 * 1024) {
          const normalizedMime = mime === 'image/jpg' ? 'image/jpeg' : mime;
          const fixedDataUrl =
            mime === 'image/jpg'
              ? rawDataUrl.replace(/^data:image\/jpg;/i, 'data:image/jpeg;')
              : rawDataUrl;
          resolve({
            id: `img_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
            name: cleanName,
            mimeType: normalizedMime,
            dataUrl: fixedDataUrl,
            sizeBytes: estimateBase64Bytes(fixedDataUrl) || file.size,
          });
          return;
        }

        const img = new Image();
        img.onerror = () => reject(new Error('DECODE_FAILED'));
        img.onload = () => {
          const maxDim = 1440;
          const scale = Math.min(1, maxDim / Math.max(img.width || 1, img.height || 1));
          const w = Math.max(1, Math.round((img.width || 1) * scale));
          const h = Math.max(1, Math.round((img.height || 1) * scale));
          const canvas = document.createElement('canvas');
          canvas.width = w;
          canvas.height = h;
          const ctx = canvas.getContext('2d');
          if (!ctx) {
            reject(new Error('CANVAS_FAILED'));
            return;
          }
          ctx.drawImage(img, 0, 0, w, h);
          let outUrl = canvas.toDataURL('image/jpeg', 0.82);
          let outBytes = estimateBase64Bytes(outUrl);
          if (outBytes > MAX_TICKET_IMAGE_BYTES) {
            outUrl = canvas.toDataURL('image/jpeg', 0.65);
            outBytes = estimateBase64Bytes(outUrl);
          }
          if (outBytes <= 0 || outBytes > MAX_TICKET_IMAGE_BYTES) {
            reject(new Error('IMAGE_TOO_LARGE'));
            return;
          }
          const jpgName = cleanName.replace(/\.[^.]+$/, '') + '.jpg';
          resolve({
            id: `img_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
            name: jpgName,
            mimeType: 'image/jpeg',
            dataUrl: outUrl,
            sizeBytes: outBytes,
          });
        };
        img.src = rawDataUrl;
      };
      reader.readAsDataURL(file);
    });

  const handleAddTicketImageFiles = async (fileList: FileList | File[]) => {
    const files = Array.from(fileList || []).filter((f) => f && f.size > 0);
    if (files.length === 0) return;

    const remainingSlots = MAX_TICKET_IMAGES - ticketImages.length;
    if (remainingSlots <= 0) {
      setTicketError(
        pickLang(language, {
          vi: `Chỉ hỗ trợ đính kèm tối đa ${MAX_TICKET_IMAGES} ảnh.`,
          en: `Up to ${MAX_TICKET_IMAGES} images can be attached.`,
          ja: `画像は最大${MAX_TICKET_IMAGES}枚まで添付できます。`,
          zh: `最多支持上传 ${MAX_TICKET_IMAGES} 张图片。`,
          ko: `최대 ${MAX_TICKET_IMAGES}장까지 이미지를 첨부할 수 있습니다.`,
        })
      );
      return;
    }

    const candidates = files.slice(0, remainingSlots);
    const added: Array<SupportTicketAttachment & { id: string; sizeBytes: number }> = [];
    for (let i = 0; i < candidates.length; i += 1) {
      try {
        const compressed = await compressSupportImageFile(candidates[i], ticketImages.length + added.length);
        added.push(compressed);
      } catch (err: any) {
        const code = err?.message || '';
        setTicketError(
          code === 'IMAGE_TOO_LARGE'
            ? pickLang(language, {
                vi: 'Ảnh quá lớn sau khi nén (tối đa ~850 KB/ảnh). Vui lòng chọn ảnh nhẹ hơn.',
                en: 'Image is too large even after compression (max ~850 KB per image).',
                ja: '圧縮後の画像サイズが大きすぎます（1枚あたり最大約850 KB）。',
                zh: '图片压缩后仍然过大（单张上限约 850 KB）。',
                ko: '압축 후에도 이미지 크기가 너무 큽니다(장당 최대 약 850 KB).',
              })
            : pickLang(language, {
                vi: 'Chỉ hỗ trợ dán hoặc tải lên tệp ảnh (PNG, JPG, WEBP, GIF).',
                en: 'Only image files (PNG, JPG, WEBP, GIF) are supported.',
                ja: '画像ファイル（PNG、JPG、WEBP、GIF）のみ対応しています。',
                zh: '仅支持 PNG、JPG、WEBP 或 GIF 格式的图片。',
                ko: '이미지 파일(PNG, JPG, WEBP, GIF)만 지원됩니다.',
              })
        );
      }
    }

    if (added.length > 0) {
      setTicketError(null);
      setTicketImages((prev) => [...prev, ...added].slice(0, MAX_TICKET_IMAGES));
    }
    if (files.length > remainingSlots) {
      setTicketError(
        pickLang(language, {
          vi: `Đã chọn tối đa ${MAX_TICKET_IMAGES} ảnh đính kèm.`,
          en: `Maximum of ${MAX_TICKET_IMAGES} images attached.`,
          ja: `添付可能な画像は最大${MAX_TICKET_IMAGES}枚です。`,
          zh: `最多可附加 ${MAX_TICKET_IMAGES} 张图片。`,
          ko: `최대 ${MAX_TICKET_IMAGES}장의 이미지만 첨부됩니다.`,
        })
      );
    }
  };

  const handleTicketDescriptionPaste = (e: React.ClipboardEvent<HTMLElement>) => {
    const items = Array.from(e.clipboardData?.items || []);
    const imageFiles = items
      .filter((item) => item.kind === 'file' && item.type.startsWith('image/'))
      .map((item) => item.getAsFile())
      .filter((f): f is File => Boolean(f));

    if (imageFiles.length === 0) {
      const fallbackFiles = Array.from(e.clipboardData?.files || []).filter((f) =>
        f.type.startsWith('image/')
      );
      if (fallbackFiles.length === 0) return;
      imageFiles.push(...fallbackFiles);
    }

    const plainText = e.clipboardData?.getData('text/plain') || '';
    if (!plainText) {
      e.preventDefault();
    }
    void handleAddTicketImageFiles(imageFiles);
  };

  const buildTicketMailtoUrl = () => {
    const cleanTitle = ticketTitle.trim() || 'Báo lỗi Spytify';
    const subject = `[Spytify ${ticketCategory.toUpperCase()} v${CURRENT_VERSION}] ${cleanTitle}`;
    const bodyLines = [
      `Email liên hệ: ${ticketEmail.trim() || currentUser?.email || 'N/A'}`,
      `Tài khoản: ${currentUser?.username ? `@${currentUser.username}` : 'Khách'}`,
      `Phân loại: ${ticketCategory}`,
      `Phiên bản: v${CURRENT_VERSION}`,
      `Thiết bị: ${ticketDeviceInfo}`,
      '',
      ticketDescription.trim(),
    ].join('\n');
    return `mailto:${DEVELOPER_SUPPORT_EMAIL}?subject=${encodeURIComponent(subject)}&body=${encodeURIComponent(bodyLines)}`;
  };

  const handleSubmitBugTicket = async (e: React.FormEvent) => {
    e.preventDefault();
    setTicketError(null);
    const cleanEmail = ticketEmail.trim().toLowerCase();
    const cleanTitle = ticketTitle.trim();
    const cleanDesc = ticketDescription.trim();

    if (!cleanEmail || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail)) {
      setTicketError(
        pickLang(language, {
          vi: 'Vui lòng nhập đúng địa chỉ Email của bạn để nhà phát triển phản hồi.',
          en: 'Please enter a valid email address so the developer can reply.',
          ja: '開発者が返信できるよう有効なメールアドレスを入力してください。',
          zh: '请输入有效的邮箱地址以便开发者回复。',
          ko: '개발자가 회신할 수 있도록 유효한 이메일을 입력하세요.',
        })
      );
      return;
    }
    if (cleanTitle.length < 4) {
      setTicketError(
        pickLang(language, {
          vi: 'Tiêu đề ngắn gọn cần tối thiểu 4 ký tự.',
          en: 'Title must be at least 4 characters.',
          ja: 'タイトルは4文字以上で入力してください。',
          zh: '标题至少需要 4 个字符。',
          ko: '제목은 최소 4자 이상이어야 합니다.',
        })
      );
      return;
    }
    if (cleanDesc.length < 10) {
      setTicketError(
        pickLang(language, {
          vi: 'Mô tả chi tiết lỗi cần tối thiểu 10 ký tự.',
          en: 'Description must be at least 10 characters.',
          ja: '詳細説明は10文字以上で入力してください。',
          zh: '详细描述至少需要 10 个字符。',
          ko: '상세 설명은 최소 10자 이상이어야 합니다.',
        })
      );
      return;
    }

    setTicketSubmitting(true);
    try {
      const res = await submitSupportTicket({
        email: cleanEmail,
        category: ticketCategory,
        title: cleanTitle,
        description: cleanDesc,
        attachments: ticketImages.map(({ name, mimeType, dataUrl }) => ({
          name,
          mimeType,
          dataUrl,
        })),
        appVersion: CURRENT_VERSION,
        platform: ticketDeviceInfo,
        username: currentUser?.username || '',
      });
      if (!res.ok || !res.ticketId) {
        setTicketError(
          res.error ||
            pickLang(language, {
              vi: 'Không thể gửi ticket lên máy chủ lúc này. Bạn có thể bấm "Gửi bằng ứng dụng Mail" bên dưới.',
              en: 'Could not submit ticket right now. You can use "Open Mail App" below.',
              ja: '現在チケットを送信できませんでした。下の「メールアプリで送信」をお使いください。',
              zh: '暂时无法提交工单，您可以使用下方的"通过邮件应用发送"。',
              ko: '지금 티켓을 보낼 수 없습니다. 아래 "메일 앱으로 보내기"를 이용하세요.',
            })
        );
        return;
      }
      clearSupportTicketDraft();
      setTicketResult({
        ticketId: res.ticketId,
        emailSent: Boolean(res.emailSent),
        supportEmail: res.supportEmail || DEVELOPER_SUPPORT_EMAIL,
      });
      setTicketCategory('bug');
      setTicketTitle('');
      setTicketDescription('');
      setTicketImages([]);
    } catch (err: any) {
      setTicketError(
        err?.message ||
          pickLang(language, {
            vi: 'Gửi ticket thất bại.',
            en: 'Failed to submit ticket.',
            ja: 'チケットの送信に失敗しました。',
            zh: '提交工单失败。',
            ko: '티켓 전송 실패.',
          })
      );
    } finally {
      setTicketSubmitting(false);
    }
  };

  // Supabase Cloud State (Only custom settings are editable; system default keys are never exposed in input boxes)
  const [supabaseConfig, setSupabaseConfig] = useState(getCustomSupabaseConfig());
  const [showSupabaseSettings, setShowSupabaseSettings] = useState(false);
  const [isCloudSyncing, setIsCloudSyncing] = useState(false);
  const [cloudStatusMsg, setCloudStatusMsg] = useState<string | null>(null);

  // Google Authenticator 2FA State
  const [twoFactorEnabled, setTwoFactorEnabled] = useState<boolean>(() => currentUser?.two_factor_enabled || false);
  const [twoFactorScope, setTwoFactorScope] = useState<'both' | 'login' | 'reset_password'>(
    () => (currentUser?.two_factor_scope as 'both' | 'login' | 'reset_password') || 'both'
  );
  const [show2FaModal, setShow2FaModal] = useState(false);
  const [secret2Fa, setSecret2Fa] = useState('');
  const [code2FaInput, setCode2FaInput] = useState('');
  const [copiedSecret, setCopiedSecret] = useState(false);
  const [twoFactorLoading, setTwoFactorLoading] = useState(false);
  const [twoFactorError, setTwoFactorError] = useState<string | null>(null);

  // Popup xác nhận hủy 2FA
  const [showDisable2FaConfirmModal, setShowDisable2FaConfirmModal] = useState(false);

  const [logoutAllLoading, setLogoutAllLoading] = useState(false);
  const [logoutAllMsg, setLogoutAllMsg] = useState<{ ok: boolean; text: string } | null>(null);

  const handleLogoutAllDevices = async () => {
    if (!currentUser?.id) return;
    setLogoutAllLoading(true);
    setLogoutAllMsg(null);
    try {
      const res = await cloudLogoutAllDevices();
      if (res.ok) {
        setLogoutAllMsg({
          ok: true,
          text: pickLang(language, {
            vi: 'Đã thu hồi toàn bộ phiên đăng nhập trên thiết bị khác.',
            en: 'All other device sessions have been revoked.',
            ja: '他のデバイスのすべてのセッションを取り消しました。',
            zh: '已注销其他设备上的所有登录会话。',
            ko: '다른 기기의 모든 세션을 로그아웃했습니다.',
          }),
        });
      } else {
        setLogoutAllMsg({
          ok: false,
          text:
            res.error ||
            pickLang(language, {
              vi: 'Không thể thu hồi phiên trên máy chủ.',
              en: 'Could not revoke other sessions.',
              ja: 'セッションを取り消せませんでした。',
              zh: '无法注销其他会话。',
              ko: '세션을 취소할 수 없습니다.',
            }),
        });
      }
    } finally {
      setLogoutAllLoading(false);
    }
  };

  // Popup Đổi / Reset Mật Khẩu
  const [showChangePasswordModal, setShowChangePasswordModal] = useState(false);
  const [changePasswordVerifyMode, setChangePasswordVerifyMode] = useState<'email_otp' | 'password' | 'authenticator'>('password');
  const [currentPasswordInput, setCurrentPasswordInput] = useState('');
  const [changePasswordTotpInput, setChangePasswordTotpInput] = useState('');
  const [changePasswordOtpInput, setChangePasswordOtpInput] = useState('');
  const [changePasswordOtpSent, setChangePasswordOtpSent] = useState(false);
  const [changePasswordOtpSending, setChangePasswordOtpSending] = useState(false);
  const [changePasswordOtpCooldown, setChangePasswordOtpCooldown] = useState(0);
  const [newPasswordInput, setNewPasswordInput] = useState('');
  const [confirmNewPasswordInput, setConfirmNewPasswordInput] = useState('');
  const [changePasswordLoading, setChangePasswordLoading] = useState(false);
  const [changePasswordError, setChangePasswordError] = useState<string | null>(null);
  const [changePasswordSuccess, setChangePasswordSuccess] = useState<string | null>(null);
  const [showNewPasswordPlain, setShowNewPasswordPlain] = useState(false);

  useEffect(() => {
    if (changePasswordOtpCooldown <= 0) return;
    const timer = setInterval(() => {
      setChangePasswordOtpCooldown((prev) => (prev <= 1 ? 0 : prev - 1));
    }, 1000);
    return () => clearInterval(timer);
  }, [changePasswordOtpCooldown]);

  // Sync 2FA state from SQLite on component mount
  useEffect(() => {
    if (currentUser?.id) {
      invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: currentUser.id })
        .then(([enabled, secret, scope]) => {
          setTwoFactorEnabled(enabled);
          const currentScope = (scope as 'both' | 'login' | 'reset_password') || 'both';
          setTwoFactorScope(currentScope);
          if (currentUser) {
            currentUser.two_factor_enabled = enabled;
            if (secret) currentUser.two_factor_secret = secret;
            currentUser.two_factor_scope = currentScope;
          }
        })
        .catch(() => {});
    }
  }, [currentUser?.id]);

  const handleUpdate2FaScope = async (scope: 'both' | 'login' | 'reset_password') => {
    if (!currentUser?.id) return;
    setTwoFactorScope(scope);
    try {
      await invoke('auth_set_two_factor_scope', {
        userId: currentUser.id,
        scope,
      });
      if (isSupabaseConfigured()) {
        await cloudSetTwoFactorScope(currentUser.id, scope);
      }
      if (currentUser) {
        currentUser.two_factor_scope = scope;
        try {
          const stored = localStorage.getItem('soundify_user');
          if (stored) {
            const parsed = JSON.parse(stored);
            parsed.two_factor_scope = scope;
            localStorage.setItem('soundify_user', JSON.stringify(parsed));
          }
        } catch {}
      }
    } catch (err: any) {
      console.warn('Could not update 2FA scope:', err);
    }
  };

  const handleOpen2FaSetup = () => {
    const newSecret = generateTotpSecret(16);
    setSecret2Fa(newSecret);
    setCode2FaInput('');
    setTwoFactorError(null);
    setCopiedSecret(false);
    setShow2FaModal(true);
  };

  const handleCopySecret = () => {
    if (secret2Fa) {
      navigator.clipboard.writeText(secret2Fa);
      setCopiedSecret(true);
      setTimeout(() => setCopiedSecret(false), 2500);
    }
  };

  const handleConfirm2FaSetup = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!currentUser?.id || !secret2Fa) return;
    setTwoFactorError(null);
    setTwoFactorLoading(true);

    try {
      const isValid = await verifyTotp(code2FaInput, secret2Fa);
      if (!isValid) {
        setTwoFactorError(getTranslation(language, 'auth.invalidCode') || 'Mã xác nhận gồm 6 chữ số không đúng hoặc đã hết hạn!');
        setTwoFactorLoading(false);
        return;
      }

      // Save to SQLite
      await invoke('auth_set_two_factor', {
        userId: currentUser.id,
        secret: secret2Fa,
        enabled: true,
        scope: twoFactorScope,
      });

      // Save to Supabase Cloud if configured
      if (isSupabaseConfigured()) {
        await cloudSetTwoFactor(currentUser.id, secret2Fa, true, twoFactorScope);
      }

      setTwoFactorEnabled(true);
      if (currentUser) {
        currentUser.two_factor_enabled = true;
        currentUser.two_factor_secret = secret2Fa;
        currentUser.two_factor_scope = twoFactorScope;
        try {
          const stored = localStorage.getItem('soundify_user');
          if (stored) {
            const parsed = JSON.parse(stored);
            parsed.two_factor_enabled = true;
            parsed.two_factor_secret = secret2Fa;
            parsed.two_factor_scope = twoFactorScope;
            localStorage.setItem('soundify_user', JSON.stringify(parsed));
          }
        } catch {}
      }

      setShow2FaModal(false);
      setFeatureNotice({
        tone: 'success',
        title: pickLang(language, {
          vi: 'Đã bật bảo mật 2FA',
          en: '2FA Enabled',
          ja: '2段階認証を有効化しました',
          zh: '已开启两步验证 (2FA)',
          ko: '2단계 인증 활성화됨',
        }),
        message: pickLang(language, {
          vi: 'Đã kích hoạt Google Authenticator (2FA) thành công! Tài khoản của bạn được bảo mật tuyệt đối.',
          en: 'Google Authenticator (2FA) has been activated successfully! Your account is now protected.',
          ja: 'Google Authenticator (2FA) が正常に有効化されました！アカウントは安全に保護されています。',
          zh: '已成功启用 Google Authenticator (2FA)！您的账号现已受到全面保护。',
          ko: 'Google Authenticator (2FA)가 성공적으로 활성화되었습니다! 계정이 안전하게 보호됩니다.',
        }),
      });
    } catch (err: any) {
      setTwoFactorError(err?.message || 'Không thể kích hoạt 2FA lúc này.');
    } finally {
      setTwoFactorLoading(false);
    }
  };

  const handleConfirmDisable2Fa = async () => {
    if (!currentUser?.id) return;
    try {
      await invoke('auth_set_two_factor', {
        userId: currentUser.id,
        secret: '',
        enabled: false,
        scope: 'both',
      });
      if (isSupabaseConfigured()) {
        await cloudSetTwoFactor(currentUser.id, '', false, 'both');
      }
      setTwoFactorEnabled(false);
      setShowDisable2FaConfirmModal(false);
      if (currentUser) {
        currentUser.two_factor_enabled = false;
        currentUser.two_factor_secret = undefined;
        try {
          const stored = localStorage.getItem('soundify_user');
          if (stored) {
            const parsed = JSON.parse(stored);
            parsed.two_factor_enabled = false;
            delete parsed.two_factor_secret;
            localStorage.setItem('soundify_user', JSON.stringify(parsed));
          }
        } catch {}
      }
    } catch (err: any) {
      setFeatureNotice({
        tone: 'error',
        message:
          pickLang(language, {
            vi: 'Không thể tắt 2FA: ',
            en: 'Could not disable 2FA: ',
            ja: '2段階認証を無効化できませんでした: ',
            zh: '无法关闭两步验证: ',
            ko: '2단계 인증을 해제할 수 없습니다: ',
          }) + (err?.message || String(err)),
      });
    }
  };

  const requires2FaForReset = twoFactorEnabled && (twoFactorScope === 'both' || twoFactorScope === 'reset_password');
  const hasLinkedGoogle = Boolean(currentUser?.email && currentUser.email.includes('@'));

  const handleOpenChangePasswordModal = () => {
    setCurrentPasswordInput('');
    setChangePasswordTotpInput('');
    setChangePasswordOtpInput('');
    setChangePasswordOtpSent(false);
    setChangePasswordOtpSending(false);
    setChangePasswordOtpCooldown(0);
    setNewPasswordInput('');
    setConfirmNewPasswordInput('');
    setShowNewPasswordPlain(false);
    setChangePasswordError(null);
    setChangePasswordSuccess(null);
    setChangePasswordVerifyMode(requires2FaForReset ? 'authenticator' : 'password');
    setShowChangePasswordModal(true);
  };

  const handleSendChangePasswordOtp = async () => {
    setChangePasswordError(null);
    setChangePasswordSuccess(null);
    const cleanMail = (currentUser?.email || '').trim().toLowerCase();
    if (!cleanMail || !cleanMail.includes('@')) {
      setChangePasswordError(
        pickLang(language, {
          vi: 'Tài khoản chưa liên kết Email hợp lệ để gửi mã OTP.',
          en: 'No valid linked email is available to send an OTP code.',
          ja: 'OTP を送信できる有効なメールアドレスが連携されていません。',
          zh: '当前账号未绑定有效邮箱，无法发送验证码。',
          ko: 'OTP를 보낼 유효한 이메일이 연결되어 있지 않습니다.',
        })
      );
      return;
    }
    const client = getSupabaseClient();
    if (!client) {
      setChangePasswordError(
        pickLang(language, {
          vi: 'Chưa kết nối Supabase Cloud để gửi mã OTP qua Email.',
          en: 'Supabase Cloud is not configured to send Email OTP.',
          ja: 'メール OTP を送信するための Supabase Cloud が設定されていません。',
          zh: '未配置 Supabase Cloud，无法发送邮箱验证码。',
          ko: '이메일 OTP를 전송할 Supabase Cloud가 구성되지 않았습니다.',
        })
      );
      return;
    }
    setChangePasswordOtpSending(true);
    try {
      const { error: otpErr } = await client.auth.signInWithOtp({
        email: cleanMail,
        options: { shouldCreateUser: true },
      });
      if (otpErr) {
        const rawMsg = String(otpErr.message || '');
        const lower = rawMsg.toLowerCase();
        if (lower.includes('rate limit') || lower.includes('security purposes') || lower.includes('seconds')) {
          throw new Error(
            pickLang(language, {
              vi: 'Bạn thao tác hơi nhanh, vui lòng đợi khoảng 60 giây rồi gửi lại mã.',
              en: 'Too many requests. Please wait ~60 seconds before requesting another code.',
              ja: '操作が速すぎます。約 60 秒待ってから再送信してください。',
              zh: '操作过于频繁，请等待约 60 秒后再重新发送。',
              ko: '요청이 너무 빠릅니다. 약 60초 후에 다시 시도하세요.',
            })
          );
        }
        throw new Error(
          rawMsg ||
            pickLang(language, {
              vi: 'Không thể gửi email OTP.',
              en: 'Failed to send Email OTP.',
              ja: 'メール OTP の送信に失敗しました。',
              zh: '发送邮箱验证码失败。',
              ko: '이메일 OTP 전송에 실패했습니다.',
            })
        );
      }
      setChangePasswordOtpSent(true);
      setChangePasswordOtpCooldown(60);
      setChangePasswordSuccess(
        pickLang(language, {
          vi: `Đã gửi mã OTP qua Email (${cleanMail}). Vui lòng kiểm tra hộp thư hoặc mục Spam.`,
          en: `An OTP code has been sent to ${cleanMail}. Please check your inbox or Spam folder.`,
          ja: `確認コードを ${cleanMail} に送信しました。受信トレイまたは迷惑メールフォルダをご確認ください。`,
          zh: `已将验证码发送至 ${cleanMail}，请查收收件箱或垃圾邮件。`,
          ko: `인증 코드를 ${cleanMail}(으)로 보냈습니다. 받은편지함 또는 스팸함을 확인하세요.`,
        })
      );
    } catch (err: any) {
      setChangePasswordError(
        err?.message ||
          pickLang(language, {
            vi: 'Không thể gửi mã OTP.',
            en: 'Failed to send OTP code.',
            ja: 'OTP コードを送信できませんでした。',
            zh: '无法发送验证码。',
            ko: 'OTP 코드를 보낼 수 없습니다.',
          })
      );
    } finally {
      setChangePasswordOtpSending(false);
    }
  };

  const handleSaveNewPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setChangePasswordError(null);
    setChangePasswordSuccess(null);
    if (!currentUser?.id) return;

    const pwdCheck = evaluatePasswordStrength(newPasswordInput, language);
    if (!pwdCheck.isValid) {
      setChangePasswordError(pwdCheck.error || 'Mật khẩu mới chưa đạt yêu cầu bảo mật.');
      return;
    }
    if (newPasswordInput !== confirmNewPasswordInput) {
      setChangePasswordError('Xác nhận mật khẩu mới không khớp.');
      return;
    }

    setChangePasswordLoading(true);
    let shouldClearTempOtpSession = false;
    try {
      let verifiedOtpAccessToken: string | null = null;
      let verifiedTotpCode: string | null = null;

      // 1. Xác thực danh tính
      if (requires2FaForReset || changePasswordVerifyMode === 'authenticator') {
        const cleanTotp = changePasswordTotpInput.trim();
        if (cleanTotp.length < 6) {
          throw new Error('Vui lòng nhập đủ 6 chữ số từ Google Authenticator.');
        }
        let secret = secret2Fa || currentUser.two_factor_secret;
        if (!secret) {
          try {
            const check = await invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: currentUser.id });
            if (check && check[1]) secret = check[1];
          } catch {}
        }
        if (secret) {
          const isValid = await verifyTotp(cleanTotp, secret);
          if (!isValid) {
            throw new Error('Mã Google Authenticator (6 chữ số) không chính xác hoặc đã hết hạn.');
          }
        } else if (!isSupabaseConfigured()) {
          throw new Error('Chưa tìm thấy khóa bí mật 2FA của tài khoản này.');
        }
        verifiedTotpCode = cleanTotp;
      } else if (changePasswordVerifyMode === 'email_otp' && hasLinkedGoogle) {
        const cleanMail = (currentUser?.email || '').trim().toLowerCase();
        const cleanOtp = changePasswordOtpInput.trim();
        if (!cleanMail || !cleanMail.includes('@')) {
          throw new Error('Tài khoản chưa có Email hợp lệ để xác minh OTP.');
        }
        if (cleanOtp.length < 6) {
          throw new Error('Vui lòng nhập đầy đủ mã OTP đã gửi về Email của bạn.');
        }
        const client = getSupabaseClient();
        if (!client) {
          throw new Error('Chưa kết nối Supabase Cloud để xác minh mã Email OTP.');
        }
        try {
          sessionStorage.setItem(PASSWORD_RESET_OTP_ACTIVE_KEY, '1');
        } catch {}
        shouldClearTempOtpSession = true;
        const { data: verifyData, error: verifyErr } = await client.auth.verifyOtp({
          email: cleanMail,
          token: cleanOtp,
          type: 'email',
        });
        const accessToken = !verifyErr ? (verifyData?.session?.access_token || null) : null;
        if (!accessToken || !(verifyData?.session || verifyData?.user)) {
          throw new Error(
            pickLang(language, {
              vi: 'Mã OTP qua Email không chính xác hoặc đã hết hạn.',
              en: 'Email OTP code is incorrect or expired.',
              ja: 'メール OTP コードが正しくないか、有効期限が切れています。',
              zh: '邮箱验证码不正确或已过期。',
              ko: '이메일 OTP 코드가 올바르지 않거나 만료되었습니다.',
            })
          );
        }
        verifiedOtpAccessToken = accessToken;
      } else {
        // Xác thực qua mật khẩu hiện tại
        if (!currentPasswordInput) {
          throw new Error('Vui lòng nhập mật khẩu hiện tại của bạn.');
        }
        const creds = await invoke<[string, string] | null>('auth_get_credentials', { userId: currentUser.id }).catch(() => null);
        if (creds && isRealPasswordHash(creds[0])) {
          const passwordOk = await invoke<boolean>('auth_verify_password', {
            userId: currentUser.id,
            password: currentPasswordInput,
          }).catch(() => false);
          if (!passwordOk) {
            throw new Error('Mật khẩu hiện tại không chính xác.');
          }
        }
      }

      // 2. Đồng bộ mật khẩu mới lên Cloud trước (máy chủ xác thực bắt buộc trước khi coi là thành công)
      if (isSupabaseConfigured()) {
        let serverErrorDetail = '';
        const cloudOk = await cloudResetUserPassword(currentUser.id, '', '', {
          newPasswordPlain: newPasswordInput,
          currentPasswordPlain: changePasswordVerifyMode === 'password' ? currentPasswordInput : undefined,
          otpAccessToken: verifiedOtpAccessToken,
          totpCode: verifiedTotpCode,
          onError: (msg, status) => {
            serverErrorDetail = msg ? `${msg} (HTTP ${status})` : `HTTP ${status}`;
          },
        });
        if (!cloudOk) {
          const baseErr = pickLang(language, {
            vi: 'Xác minh trên máy chủ thất bại. Vui lòng kiểm tra lại thông tin xác thực và thử lại.',
            en: 'Server verification failed. Please double-check your credentials and try again.',
            ja: 'サーバーでの本人確認に失敗しました。認証情報をご確認のうえ再試行してください。',
            zh: '服务器验证失败，请核对您的凭据后重试。',
            ko: '서버 인증에 실패했습니다. 인증 정보를 확인한 후 다시 시도하세요.',
          });
          throw new Error(serverErrorDetail ? `${baseErr} [${serverErrorDetail}]` : baseErr);
        }
      }

      // 3. Cập nhật mật khẩu mới vào SQLite nội bộ sau khi Cloud đã xác nhận
      await invoke<[string, string]>('auth_update_password', {
        userId: currentUser.id,
        newPassword: newPasswordInput,
      }).catch(() => {});

      // 4. Cập nhật bộ nhớ Đăng nhập nhanh (chỉ cập nhật nếu tài khoản này đã bật lưu mật khẩu trước đó)
      try {
        const raw = localStorage.getItem('spytify_saved_account_profiles');
        if (raw) {
          const list = JSON.parse(raw);
          if (Array.isArray(list)) {
            const updatedList = list.map((acc: any) =>
              acc?.id === currentUser.id && acc?.savedPassword
                ? { ...acc, savedPassword: newPasswordInput }
                : acc
            );
            localStorage.setItem('spytify_saved_account_profiles', JSON.stringify(updatedList));
          }
        }
      } catch {}

      setChangePasswordSuccess('🎉 Đổi mật khẩu thành công!');
      setTimeout(() => {
        setShowChangePasswordModal(false);
        setCurrentPasswordInput('');
        setChangePasswordTotpInput('');
        setChangePasswordOtpInput('');
        setChangePasswordOtpSent(false);
        setChangePasswordOtpCooldown(0);
        setNewPasswordInput('');
        setConfirmNewPasswordInput('');
        setShowNewPasswordPlain(false);
        setChangePasswordSuccess(null);
      }, 1500);
    } catch (err: any) {
      setChangePasswordError(err?.message || 'Không thể đổi mật khẩu lúc này.');
    } finally {
      if (shouldClearTempOtpSession) {
        await getSupabaseClient()?.auth.signOut({ scope: 'local' }).catch(() => {});
        try {
          sessionStorage.removeItem(PASSWORD_RESET_OTP_ACTIVE_KEY);
        } catch {}
      }
      setChangePasswordLoading(false);
    }
  };

  // Sync Avatar directly from linked Google account
  const [isSyncingGoogleAvatar, setIsSyncingGoogleAvatar] = useState(false);
  const handleSyncGoogleAvatar = async () => {
    if (!currentUser?.id) return;
    setIsSyncingGoogleAvatar(true);
    try {
      const sb = getSupabaseClient();
      if (!sb) {
        setFeatureNotice({
          tone: 'warning',
          message: pickLang(language, {
            vi: 'Chưa kết nối Supabase Cloud để lấy ảnh đại diện Google.',
            en: 'Supabase Cloud is not connected to sync your Google avatar.',
            ja: 'Googleアバターを取得するにはSupabaseクラウド接続が必要です。',
            zh: '尚未连接 Supabase Cloud，无法获取 Google 头像。',
            ko: 'Google 프로필 사진을 가져오려면 Supabase 클라우드 연결이 필요합니다.',
          }),
        });
        return;
      }

      // 1. Check current Supabase Google Auth session
      const { data: sessData } = await sb.auth.getSession();
      const sess = sessData?.session;
      if (sess?.user && (!currentUser.email || sess.user.email?.toLowerCase() === currentUser.email.toLowerCase())) {
        const gAv = await extractGoogleAvatarFromSessionUser(sess.user, sess.provider_token);
        if (gAv) {
          onUpdateAvatar(gAv);
          return;
        }
      }

      // 2. Check Cloud spytify_profiles if already saved on another device
      const profMap = await cloudFetchProfilesBasicByIds([currentUser.id]);
      const cloudAv = profMap[currentUser.id]?.avatar;
      if (cloudAv && !cloudAv.startsWith('data:image/')) {
        onUpdateAvatar(cloudAv);
        return;
      }

      // 3. Otherwise trigger quick Google OAuth2 sign-in to fetch fresh Google profile picture
      if (isWebShim) {
        const redirectTo = resolveWebOAuthRedirectUrl(window.location);
        try {
          sessionStorage.setItem(PENDING_GOOGLE_AVATAR_UID_KEY, currentUser.id);
          sessionStorage.setItem(WEB_OAUTH_PENDING_KEY, '1');
          sessionStorage.setItem(WEB_OAUTH_RETURN_PATH_KEY, new URL(redirectTo).pathname);
        } catch {}
        await sb.auth.signInWithOAuth({
          provider: 'google',
          options: { redirectTo, queryParams: { prompt: 'select_account' } },
        });
        return;
      }

      const redirectUri = await invoke<string>('oauth_prepare_callback_server');
      const { data, error: oauthErr } = await sb.auth.signInWithOAuth({
        provider: 'google',
        options: {
          redirectTo: redirectUri,
          skipBrowserRedirect: true,
          queryParams: { access_type: 'offline', prompt: 'select_account' },
        },
      });
      if (oauthErr || !data?.url) throw oauthErr || new Error('Không thể mở đăng nhập Google');
      await openUrl(data.url);
      const callback = await invoke<{ code?: string | null; access_token?: string | null; refresh_token?: string | null; error?: string | null }>('oauth_wait_for_callback');
      if (callback.error) throw new Error(callback.error);
      let sUser: any = null;
      let pTok: string | null = null;
      if (callback.code) {
        const { data: sd } = await sb.auth.exchangeCodeForSession(callback.code);
        sUser = sd?.session?.user || sd?.user;
        pTok = sd?.session?.provider_token || null;
      } else if (callback.access_token && callback.refresh_token) {
        const { data: sd } = await sb.auth.setSession({ access_token: callback.access_token, refresh_token: callback.refresh_token });
        sUser = sd?.session?.user || sd?.user;
        pTok = sd?.session?.provider_token || null;
      }
      const fetchedAv = await extractGoogleAvatarFromSessionUser(sUser, pTok);
      if (fetchedAv) {
        onUpdateAvatar(fetchedAv);
      } else {
        setFeatureNotice({
          tone: 'warning',
          message: pickLang(language, {
            vi: 'Không lấy được ảnh đại diện từ tài khoản Google này.',
            en: 'Could not retrieve the profile picture from this Google account.',
            ja: 'このGoogleアカウントからプロフィール画像を取得できませんでした。',
            zh: '无法从此 Google 账号获取头像。',
            ko: '이 Google 계정에서 프로필 이미지를 가져올 수 없습니다.',
          }),
        });
      }
    } catch (err: any) {
      setFeatureNotice({
        tone: 'error',
        message:
          pickLang(language, {
            vi: 'Không thể đồng bộ Avatar Google: ',
            en: 'Could not sync Google Avatar: ',
            ja: 'Googleアバターを同期できませんでした: ',
            zh: '无法同步 Google 头像: ',
            ko: 'Google 아바타를 동기화할 수 없습니다: ',
          }) + (err?.message || String(err)),
      });
    } finally {
      setIsSyncingGoogleAvatar(false);
    }
  };

  // Vercel Landing Page Website State
  const [siteUrl, setSiteUrl] = useState(() => getWebsiteUrl());
  const [isEditingSiteUrl, setIsEditingSiteUrl] = useState(false);
  const [tempSiteUrl, setTempSiteUrl] = useState(siteUrl);

  const loadUserData = async () => {
    if (!currentUser) return;
    setLoading(true);
    try {
      const [s, h] = await Promise.all([
        invoke<UserStats>('db_get_stats', { userId: currentUser.id }),
        invoke<HistoryItem[]>('db_get_history', { userId: currentUser.id, limit: 30 }),
      ]);
      setStats(s);
      setHistory(h);
    } catch (e) {
      console.error(e);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadUserData();
  }, [currentUser]);

  const [pendingAvatarCrop, setPendingAvatarCrop] = useState<{
    src: string;
    file?: File;
    isObjectUrl: boolean;
  } | null>(null);

  const closePendingAvatarCrop = () => {
    setPendingAvatarCrop((prev) => {
      if (prev?.isObjectUrl && prev.src) {
        try {
          URL.revokeObjectURL(prev.src);
        } catch {}
      }
      return null;
    });
  };

  useEffect(() => {
    return () => {
      if (pendingAvatarCrop?.isObjectUrl && pendingAvatarCrop.src) {
        try {
          URL.revokeObjectURL(pendingAvatarCrop.src);
        } catch {}
      }
    };
  }, [pendingAvatarCrop]);

  // Open interactive cropper when user chooses an avatar file from computer
  const handleImageFileChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;

    const objectUrl = URL.createObjectURL(file);
    setPendingAvatarCrop({
      src: objectUrl,
      file,
      isObjectUrl: true,
    });
  };

  const handleClearAvatar = () => {
    onUpdateAvatar('');
  };

  const profileBanner =
    currentUser?.banner ??
    (currentUser?.id ? localStorage.getItem(`spytify_user_banner_${currentUser.id}`) : null);
  const profileBannerColor =
    currentUser?.banner_color ??
    (currentUser?.id ? localStorage.getItem(`spytify_user_banner_color_${currentUser.id}`) : null);

  const [pendingBannerCrop, setPendingBannerCrop] = useState<{
    src: string;
    file?: File;
    isObjectUrl: boolean;
  } | null>(null);

  const closePendingBannerCrop = () => {
    setPendingBannerCrop((prev) => {
      if (prev?.isObjectUrl && prev.src) {
        try {
          URL.revokeObjectURL(prev.src);
        } catch {}
      }
      return null;
    });
  };

  useEffect(() => {
    return () => {
      if (pendingBannerCrop?.isObjectUrl && pendingBannerCrop.src) {
        try {
          URL.revokeObjectURL(pendingBannerCrop.src);
        } catch {}
      }
    };
  }, [pendingBannerCrop]);

  const handleBannerFileChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;

    const objectUrl = URL.createObjectURL(file);
    setPendingBannerCrop({
      src: objectUrl,
      file,
      isObjectUrl: true,
    });
  };

  const handleClearBanner = () => {
    onUpdateBanner?.(null);
  };

  const [showEditMediaModal, setShowEditMediaModal] = useState(false);
  const [showAvatarDeleteChoices, setShowAvatarDeleteChoices] = useState(false);

  const openEditMediaModal = () => {
    if (!currentUser) {
      onOpenAuth();
      return;
    }
    setShowAvatarDeleteChoices(false);
    setShowEditMediaModal(true);
  };

  const closeEditMediaModal = () => {
    setShowAvatarDeleteChoices(false);
    setShowEditMediaModal(false);
  };

  const renderProfileBannerCard = (compact = false) => (
    <div
      data-keep-dark="true"
      role="button"
      tabIndex={0}
      onClick={() => (currentUser ? bannerFileInputRef.current?.click() : onOpenAuth())}
      onKeyDown={(e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          if (currentUser) bannerFileInputRef.current?.click();
          else onOpenAuth();
        }
      }}
      title={pickLang(language, {
        vi: 'Đổi ảnh bìa (3:1)',
        en: 'Change Banner (3:1)',
        ja: 'バナー変更 (3:1)',
        zh: '更换横幅 (3:1)',
        ko: '배너 변경 (3:1)',
      })}
      className={
        compact
          ? 'relative w-full aspect-[3/1] max-h-[124px] sm:max-h-[144px] overflow-hidden border-b border-black/10 cursor-pointer group/banner select-none'
          : `relative w-full aspect-[3/1] rounded-2xl overflow-hidden border shadow-sm cursor-pointer group/banner select-none ${
              isLight ? 'border-black/10' : 'border-white/[0.08]'
            }`
      }
      style={{
        background: profileBanner
          ? '#0c0d12'
          : profileBannerColor || `linear-gradient(125deg, ${accentColor}38 0%, #1c1e26 52%, #0c0d12 100%)`,
      }}
    >
      {profileBanner && (
        <img
          src={profileBanner}
          alt="Profile banner"
          referrerPolicy="no-referrer"
          className="w-full h-full object-cover object-center"
        />
      )}
      <div data-keep-dark="true" className="absolute inset-0 bg-black/45 opacity-0 group-hover/banner:opacity-100 flex items-center justify-center transition-opacity pointer-events-none">
        <span className="w-11 h-11 rounded-full bg-black/65 border border-white/20 backdrop-blur-md flex items-center justify-center text-white shadow-lg">
          <Camera className="w-5 h-5" />
        </span>
      </div>
    </div>
  );

  // ──────────────── SUPABASE CLOUD SYNC ACTIONS ────────────────
  const [copiedSql, setCopiedSql] = useState(false);
  const [isTestingConnection, setIsTestingConnection] = useState(false);

  const handleCopySql = () => {
    navigator.clipboard.writeText(SUPABASE_SCHEMA_SQL);
    setCopiedSql(true);
    setCloudStatusMsg(getTranslation(language, 'settings.cloudSqlCopied'));
    setTimeout(() => {
      setCopiedSql(false);
      setCloudStatusMsg(null);
    }, 4000);
  };

  const handleTestConnection = async () => {
    setIsTestingConnection(true);
    if (supabaseConfig.url && supabaseConfig.anonKey) {
      saveStoredSupabaseConfig(supabaseConfig.url, supabaseConfig.anonKey);
    }
    const res = await testSupabaseConnection();
    setCloudStatusMsg(res.message);
    setIsTestingConnection(false);
    setTimeout(() => setCloudStatusMsg(null), 6000);
  };

  const handleSaveSupabase = (e: React.FormEvent) => {
    e.preventDefault();
    saveStoredSupabaseConfig(supabaseConfig.url, supabaseConfig.anonKey);
    setSupabaseConfig(getCustomSupabaseConfig());
    setCloudStatusMsg(
      getTranslation(language, supabaseConfig.url ? 'settings.cloudConfigSaved' : 'settings.cloudDefaultRestored')
    );
    setTimeout(() => setCloudStatusMsg(null), 3000);
  };

  const handleResetToDefaultSupabase = () => {
    resetToDefaultSupabase();
    setSupabaseConfig(getCustomSupabaseConfig());
    setCloudStatusMsg(getTranslation(language, 'settings.cloudDefaultRestored'));
    setTimeout(() => setCloudStatusMsg(null), 3000);
  };

  const handleTriggerCloudSync = async () => {
    if (!currentUser) {
      setFeatureNotice({
        tone: 'warning',
        message: getTranslation(language, 'settings.cloudLoginRequired'),
      });
      return;
    }
    if (!isSupabaseConfigured()) {
      setShowSupabaseSettings(true);
      setFeatureNotice({
        tone: 'warning',
        message: getTranslation(language, 'settings.cloudConfigRequired'),
      });
      return;
    }

    setIsCloudSyncing(true);
    setCloudStatusMsg(getTranslation(language, 'settings.cloudSyncProgress'));

    try {
      // 1. Pull data from Cloud first
      const cloudData = await cloudSyncPull(currentUser.id);
      if (cloudData) {
        if (cloudData.albumsLoadedFromCloud || (cloudData.albums && cloudData.albums.length > 0)) {
          const storedAlbums = localStorage.getItem(albumsStorageKey);
          const localAlbums: UserAlbum[] = storedAlbums ? JSON.parse(storedAlbums) : [];
          const mergedAlbums = mergeCloudAlbumsWithLocal(
            currentUser.id,
            localAlbums,
            cloudData.albums || [],
            { cloudAlbumsAuthoritative: Boolean(cloudData.albumsLoadedFromCloud) }
          );
          localStorage.setItem(albumsStorageKey, JSON.stringify(mergedAlbums));
          onUpdateAlbums(mergedAlbums);
        }
        if (cloudData.avatar && !currentUser.avatar) {
          onUpdateAvatar(cloudData.avatar);
        }
        if (cloudData.accentColor && cloudData.accentColor !== rawAccentColor) {
          onUpdateAccentColor(cloudData.accentColor);
        }
      }

      if (cloudData && cloudData.history && cloudData.history.length > 0) {
        // Insert remote history into local SQLite if missing
        for (const h of cloudData.history) {
          let trk: any = h.track_json ? (typeof h.track_json === 'string' ? JSON.parse(h.track_json) : h.track_json) : null;
          if (!trk) {
            trk = {
              id: h.track_id,
              title: h.track_title,
              artist: h.artist,
              album: 'History Track',
              duration_secs: h.duration_secs,
              path_or_url: h.path_or_url || h.track_id,
              cover_art: h.cover_art,
              source: h.source || 'youtube',
            };
          }
          invoke('db_add_history', { userId: currentUser.id, track: trk }).catch(console.error);
        }
        setHistory(cloudData.history);
      }

      // 2. Push current local state to Cloud
      const storedAlbums = localStorage.getItem(albumsStorageKey);
      const deletedIds = getDeletedAlbumIds(currentUser.id);
      const parsedLocalAlbums: UserAlbum[] = storedAlbums ? JSON.parse(storedAlbums) : [];
      const localAlbums = parsedLocalAlbums.filter(alb => alb && !deletedIds.has(alb.id));
      await cloudSyncPush(currentUser.id, {
        albums: localAlbums,
        avatar: currentUser.avatar || '',
        accentColor: rawAccentColor,
        themeMode: themeMode,
        language: language,
        history: history.slice(0, 30),
      });

      setCloudStatusMsg(getTranslation(language, 'settings.cloudSyncSuccess'));
      setTimeout(() => setCloudStatusMsg(null), 3000);
    } catch (err) {
      console.error(err);
      setCloudStatusMsg(getTranslation(language, 'settings.cloudSyncError'));
    } finally {
      setIsCloudSyncing(false);
    }
  };

  const applyBackupContent = (jsonStr: string) => {
    try {
      const data = JSON.parse(jsonStr);
      if (data.albums && Array.isArray(data.albums)) {
        localStorage.setItem(albumsStorageKey, JSON.stringify(data.albums));
        onUpdateAlbums(data.albums);
      }
      if (data.avatar) {
        onUpdateAvatar(data.avatar);
      }
      if (data.accentColor) {
        onUpdateAccentColor(data.accentColor);
      }
      if (data.themeMode && data.themeMode !== themeMode) {
        onToggleThemeMode();
      }
      if (data.history && Array.isArray(data.history) && currentUser) {
        for (const h of data.history) {
          let trk: any = h.track_json ? (typeof h.track_json === 'string' ? JSON.parse(h.track_json) : h.track_json) : null;
          if (!trk) {
            trk = {
              id: h.track_id,
              title: h.track_title,
              artist: h.artist,
              album: 'History Track',
              duration_secs: h.duration_secs,
              path_or_url: h.path_or_url || h.track_id,
              cover_art: h.cover_art,
              source: h.source || 'youtube',
            };
          }
          invoke('db_add_history', { userId: currentUser.id, track: trk }).catch(console.error);
        }
      }
      setFeatureNotice({
        tone: 'success',
        message: getTranslation(language, 'settings.backupImportSuccess'),
        onConfirm: () => window.location.reload(),
      });
    } catch (err) {
      setFeatureNotice({
        tone: 'error',
        message: getTranslation(language, 'settings.backupImportInvalid', { error: String(err) }),
      });
    }
  };

  // Cross-Device Backup: Export Vault to JSON using Native Windows Dialog
  const handleExportBackup = async () => {
    try {
      const storedAlbums = localStorage.getItem(albumsStorageKey);
      const albumsData = storedAlbums ? JSON.parse(storedAlbums) : [];
      const backupData = {
        app: 'Spytify',
        version: '1.0',
        exported_at: new Date().toISOString(),
        user: currentUser,
        avatar: currentUser?.avatar || localStorage.getItem('spytify_guest_avatar') || '',
        accentColor: rawAccentColor,
        themeMode: themeMode,
        albums: albumsData,
        history: history.slice(0, 30),
      };

      const jsonStr = JSON.stringify(backupData, null, 2);

      // 1. Try Native Tauri save file dialog
      try {
        const filePath = await save({
          filters: [{ name: 'Spytify Backup Vault', extensions: ['json'] }],
          defaultPath: `spytify_vault_${currentUser?.username || 'agent'}_backup.json`,
        });
        if (filePath) {
          await invoke('save_text_file', { path: filePath, content: jsonStr });
          setFeatureNotice({
            tone: 'success',
            message: getTranslation(language, 'settings.backupExportSuccess', { path: filePath }),
          });
          return;
        }
      } catch (nativeErr) {
        console.warn('Native save dialog fallback:', nativeErr);
      }

      // 2. Browser DOM fallback
      const blob = new Blob([jsonStr], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `spytify_vault_${currentUser?.username || 'agent'}_backup.json`;
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      URL.revokeObjectURL(url);
    } catch (err) {
      console.error('Failed to export backup:', err);
      setFeatureNotice({
        tone: 'error',
        message: getTranslation(language, 'settings.backupExportError', { error: String(err) }),
      });
    }
  };

  // Cross-Device Backup: Import Vault from JSON using Native Windows Dialog
  const handleNativeImportBackup = async () => {
    try {
      let content = '';
      try {
        const selected = await open({
          multiple: false,
          filters: [{ name: 'Spytify Backup Vault', extensions: ['json'] }],
        });
        if (selected && typeof selected === 'string') {
          content = await invoke<string>('read_text_file', { path: selected });
        }
      } catch (nativeErr) {
        console.warn('Native open dialog fallback:', nativeErr);
      }

      if (content) {
        applyBackupContent(content);
        return;
      }

      // Fallback to HTML input
      backupInputRef.current?.click();
    } catch (err) {
      console.error('Failed to import backup:', err);
      backupInputRef.current?.click();
    }
  };

  const handleHtmlFileChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = (event) => {
      applyBackupContent(event.target?.result as string);
    };
    reader.readAsText(file);
    e.target.value = '';
  };

  type SettingsSectionKey =
    | 'account'
    | 'profile_appearance'
    | 'account_status'
    | 'playback'
    | 'download_storage'
    | 'cloud_sync'
    | 'system'
    | 'language'
    | 'activity_history'
    | 'about_contact';

  const [activeTab, setActiveTab] = useState<SettingsSectionKey>('profile_appearance');
  const [searchFilter, setSearchFilter] = useState('');
  const settingsScrollRef = useRef<HTMLDivElement>(null);
  const sectionRefs = useRef<Partial<Record<SettingsSectionKey, HTMLElement | null>>>({});
  const scrollLockUntilRef = useRef<number>(0);

  const isLight = themeMode === 'light';
  const cardCls = `rounded-xl border ${
    isLight ? 'bg-white border-slate-200 shadow-xs' : 'bg-[#111115] border-white/[0.08]'
  }`;
  const subCardCls = `rounded-lg border ${
    isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.06]'
  }`;
  const dividerCls = isLight ? 'border-slate-200' : 'border-white/[0.06]';
  const btnSecondaryCls = `px-3 py-1.5 rounded-lg text-xs font-medium border transition-colors cursor-pointer ${
    isLight
      ? 'bg-slate-100 hover:bg-slate-200 border-slate-200 text-slate-800'
      : 'bg-white/[0.05] hover:bg-white/[0.1] border-white/[0.08] text-zinc-200 hover:text-white'
  }`;
  const headingCls = `text-base sm:text-lg font-semibold tracking-tight ${isLight ? 'text-slate-900' : 'text-white'}`;
  const subtextCls = `text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`;

  const scrollToSection = (key: SettingsSectionKey) => {
    setActiveTab(key);
    scrollLockUntilRef.current = Date.now() + 520;
    const container = settingsScrollRef.current;
    const target = sectionRefs.current[key];
    if (container && target) {
      const containerRect = container.getBoundingClientRect();
      const targetRect = target.getBoundingClientRect();
      const nextTop = container.scrollTop + (targetRect.top - containerRect.top) - 24;
      container.scrollTo({ top: Math.max(0, nextTop), behavior: 'smooth' });
    }
  };

  const handleSettingsScroll = () => {
    if (Date.now() < scrollLockUntilRef.current) return;
    const container = settingsScrollRef.current;
    if (!container) return;
    const visibleKeys: SettingsSectionKey[] = [
      'profile_appearance',
      'account',
      'account_status',
      'playback',
      ...(isStandaloneWebMode ? [] : (['download_storage'] as const)),
      'cloud_sync',
      'system',
      'language',
      ...(isStandaloneWebMode ? [] : (['activity_history'] as const)),
      'about_contact',
    ];
    if (container.scrollTop + container.clientHeight >= container.scrollHeight - 24) {
      const lastKey = visibleKeys[visibleKeys.length - 1];
      if (lastKey) setActiveTab(prev => (prev === lastKey ? prev : lastKey));
      return;
    }
    const containerRect = container.getBoundingClientRect();
    let active: SettingsSectionKey = visibleKeys[0];
    for (const key of visibleKeys) {
      const el = sectionRefs.current[key];
      if (!el) continue;
      const relTop = el.getBoundingClientRect().top - containerRect.top;
      if (relTop <= 96) {
        active = key;
      }
    }
    setActiveTab(prev => (prev === active ? prev : active));
  };

  return (
    <div className={`flex-1 flex flex-col md:flex-row h-full overflow-y-auto md:overflow-hidden select-none ${themeMode === 'light' ? 'bg-[#f8fafc]' : 'bg-[#09090b]'}`}>
      {/* Hidden File Inputs */}
      <input 
        ref={fileInputRef} 
        type="file" 
        accept="image/*" 
        onChange={handleImageFileChange} 
        className="hidden" 
      />
      <input 
        ref={bannerFileInputRef} 
        type="file" 
        accept="image/*" 
        onChange={handleBannerFileChange} 
        className="hidden" 
      />
      <input 
        ref={backupInputRef} 
        type="file" 
        accept=".json" 
        onChange={handleHtmlFileChange} 
        className="hidden" 
      />

      {/* ──────── MOBILE SETTINGS VIEW (CLEAN, MINIMAL & STREAMLINED) ──────── */}
      <div className="md:hidden flex-1 overflow-y-auto p-4 pb-6 space-y-4">
        {/* Mobile Header */}
        <div className="flex items-center justify-between pb-2 border-b border-white/10">
          <div>
            <h1 className={`text-lg font-black tracking-tight ${themeMode === 'light' ? 'text-slate-900' : 'text-white'}`}>
              {pickLang(language, { vi: 'Cài đặt', en: 'Settings', ja: '設定', zh: '设置', ko: '설정' })}
            </h1>
            <p className="text-[11px] text-zinc-400 font-medium">
              {pickLang(language, {
                vi: 'Tùy chỉnh Spytify cho điện thoại',
                en: 'Personalize Spytify for mobile',
                ja: 'モバイル向け Spytify をカスタマイズ',
                zh: '为移动端个性化定制 Spytify',
                ko: '모바일용 Spytify 맞춤 설정',
              })}
            </p>
          </div>
          <span className="text-[10px] font-mono px-2 py-0.5 rounded-full bg-white/10 text-zinc-300 border border-white/10">
            v{CURRENT_VERSION}
          </span>
        </div>

        {/* 1. Account Card */}
        <div className={`rounded-2xl border overflow-hidden ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          {renderProfileBannerCard(true)}
          <div className="p-4">
          <div className="flex items-center gap-3">
            <div 
              onClick={() => fileInputRef.current?.click()}
              className="relative w-14 h-14 rounded-2xl overflow-hidden border-2 border-white/20 flex items-center justify-center text-white font-bold text-lg shadow-md flex-shrink-0 cursor-pointer"
              style={{ 
                background: resolvedUserAvatar ? 'transparent' : `linear-gradient(135deg, ${accentColor} 0%, #000000 100%)`,
              }}
            >
              {resolvedUserAvatar ? (
                <img src={resolvedUserAvatar} alt="Avatar" referrerPolicy="no-referrer" className="w-full h-full object-cover" />
              ) : (
                <span>{currentUser ? currentUser.display_name.charAt(0).toUpperCase() : 'S'}</span>
              )}
              <div className="absolute inset-0 bg-black/40 opacity-0 active:opacity-100 flex items-center justify-center transition-opacity">
                <Camera className="w-4 h-4 text-white" />
              </div>
            </div>

            <div className="flex-1 min-w-0">
              <div className="flex items-center gap-2">
                <h2 className={`text-sm font-bold truncate ${themeMode === 'light' ? 'text-slate-900' : 'text-white'}`}>
                  {currentUser ? currentUser.display_name : pickLang(language, { vi: 'Khách chưa đăng nhập', en: 'Guest', ja: 'ゲスト', zh: '未登录访客', ko: '게스트' })}
                </h2>
                {currentUser && (
                  <span className="w-2 h-2 rounded-full bg-emerald-400 animate-pulse flex-shrink-0" />
                )}
              </div>
              <p className="text-xs text-zinc-400 truncate mt-0.5">
                {currentUser?.email || pickLang(language, { vi: 'Chế độ ngoại tuyến / Offline', en: 'Offline Mode', ja: 'オフラインモード', zh: '离线模式', ko: '오프라인 모드' })}
              </p>
            </div>

            {currentUser ? (
              <div className="flex items-center gap-1.5 shrink-0">
                <button
                  type="button"
                  onClick={openEditMediaModal}
                  title={pickLang(language, { vi: 'Chỉnh sửa ảnh hồ sơ', en: 'Edit Profile Media', ja: 'プロフィール画像を編集', zh: '编辑个人资料图片', ko: '프로필 이미지 편집' })}
                  className={`p-1.5 rounded-xl border active:scale-95 transition-all cursor-pointer ${
                    themeMode === 'light'
                      ? 'bg-slate-100 border-slate-200 text-slate-700'
                      : 'bg-white/5 border-white/10 text-zinc-200'
                  }`}
                >
                  <Edit3 className="w-3.5 h-3.5" />
                </button>
                <button
                  type="button"
                  onClick={onLogout}
                  className="px-3 py-1.5 rounded-xl text-xs font-semibold bg-rose-500/10 text-rose-400 border border-rose-500/20 active:scale-95 transition-all cursor-pointer"
                >
                  {pickLang(language, { vi: 'Đăng xuất', en: 'Logout', ja: 'ログアウト', zh: '退出登录', ko: '로그아웃' })}
                </button>
              </div>
            ) : (
              <button
                type="button"
                onClick={onOpenAuth}
                className="px-3.5 py-1.5 rounded-xl text-xs font-bold text-black active:scale-95 transition-all shadow-md cursor-pointer"
                style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
              >
                {pickLang(language, { vi: 'Đăng nhập', en: 'Sign in', ja: 'ログイン', zh: '登录', ko: '로그인' })}
              </button>
            )}
          </div>
          </div>
        </div>

        {/* 2. Playback & Audio Card */}
        <div className={`p-4 rounded-2xl border space-y-3.5 ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          <div className="flex items-center gap-2 text-xs font-bold text-zinc-300">
            <Headphones className="w-4 h-4" style={{ color: accentColor }} />
            <span>{pickLang(language, { vi: 'Phát nhạc & Âm thanh', en: 'Playback & Audio', ja: '再生とオーディオ', zh: '播放与音频', ko: '재생 및 오디오' })}</span>
          </div>

          {/* Background Play Switch */}
          <div className="flex items-center justify-between pt-1">
            <div className="pr-2">
              <p className={`text-xs font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
                {pickLang(language, { vi: 'Phát nhạc khi tắt màn hình', en: 'Background Playback', ja: 'バックグラウンド再生', zh: '后台播放', ko: '백그라운드 재생' })}
              </p>
              <p className="text-[11px] text-zinc-400 leading-tight mt-0.5">
                {pickLang(language, {
                  vi: 'Giữ nhạc phát liên tục khi khoá màn hình iOS / Android',
                  en: 'Keep playing when screen is locked',
                  ja: '画面ロック中も音楽を再生し続けます',
                  zh: '锁屏或切换后台时保持音乐播放',
                  ko: '화면이 잠겨도 음악을 계속 재생합니다',
                })}
              </p>
            </div>
            <button
              type="button"
              onClick={onToggleBackgroundPlay}
              className={`w-12 h-7 rounded-full transition-colors relative cursor-pointer flex-shrink-0 ${
                isBackgroundPlayEnabled ? 'bg-emerald-500' : 'bg-zinc-700'
              }`}
            >
              <span
                className={`absolute top-1 left-1 w-5 h-5 rounded-full bg-white transition-transform ${
                  isBackgroundPlayEnabled ? 'transform translate-x-5' : ''
                }`}
              />
            </button>
          </div>

          {/* Crossfade duration */}
          <div className="pt-2 border-t border-white/5 space-y-1.5">
            <div className="flex items-center justify-between text-xs">
              <span className={`font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
                {pickLang(language, { vi: 'Chuyển bài chéo (Crossfade)', en: 'Crossfade', ja: 'クロスフェード', zh: '淡入淡出过渡', ko: '크로스페이드' })}
              </span>
              <span className="font-mono text-zinc-400">
                {(crossfadeDuration || 0) === 0 ? pickLang(language, { vi: 'Tắt', en: 'Off', ja: 'オフ', zh: '关闭', ko: '끔' }) : `${crossfadeDuration}s`}
              </span>
            </div>
            <div className="grid grid-cols-4 gap-2 pt-1">
              {[0, 3, 6, 12].map((sec) => (
                <button
                  key={sec}
                  type="button"
                  onClick={() => onUpdateCrossfadeDuration?.(sec)}
                  className={`py-1.5 rounded-xl text-xs font-mono font-bold border transition-all cursor-pointer ${
                    (crossfadeDuration || 0) === sec
                      ? 'border-transparent text-black'
                      : 'border-white/10 text-zinc-400 bg-white/5'
                  }`}
                  style={
                    (crossfadeDuration || 0) === sec
                      ? { backgroundColor: accentColor, color: getContrastTextColor(accentColor) }
                      : undefined
                  }
                >
                  {sec === 0 ? pickLang(language, { vi: 'Tắt', en: 'Off', ja: 'オフ', zh: '关闭', ko: '끔' }) : `${sec}s`}
                </button>
              ))}
            </div>
          </div>
        </div>

        {/* 3. Appearance & Theme Card */}
        <div className={`p-4 rounded-2xl border space-y-3.5 ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          <div className="flex items-center gap-2 text-xs font-bold text-zinc-300">
            <Sparkles className="w-4 h-4" style={{ color: accentColor }} />
            <span>{pickLang(language, { vi: 'Giao diện & Màu chủ đạo', en: 'Appearance & Theme', ja: '外観とテーマ', zh: '外观与主题', ko: '테마 및 색상' })}</span>
          </div>

          {/* Theme Mode Picker (Dark / Light / Christmas / Liquid Glass) */}
          <div className="space-y-2.5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className={`text-xs font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
                {pickLang(language, { vi: 'Chế độ hiển thị', en: 'Theme Mode', ja: '表示モード', zh: '显示模式', ko: '화면 모드' })}
              </span>
              <div className="flex flex-wrap items-center gap-1">
                <button
                  type="button"
                  onClick={() => (onSelectStandardTheme ? onSelectStandardTheme('dark') : (themeMode === 'light' && onToggleThemeMode()))}
                  className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border flex items-center gap-1 cursor-pointer transition-colors ${
                    seasonalTheme !== 'christmas' && !liquidGlass && themeMode === 'dark'
                      ? isLight ? 'bg-slate-900 text-white border-slate-900' : 'bg-white text-black border-white'
                      : isLight ? 'bg-slate-100 border-slate-200 text-slate-600' : 'bg-white/5 border-white/10 text-zinc-300'
                  }`}
                >
                  <Moon className="w-3 h-3" />
                  <span>{pickLang(language, { vi: 'Tối', en: 'Dark', ja: 'ダーク', zh: '深色', ko: '다크' })}</span>
                </button>
                <button
                  type="button"
                  onClick={() => (onSelectStandardTheme ? onSelectStandardTheme('light') : (themeMode === 'dark' && onToggleThemeMode()))}
                  className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border flex items-center gap-1 cursor-pointer transition-colors ${
                    seasonalTheme !== 'christmas' && !liquidGlass && themeMode === 'light'
                      ? 'bg-slate-900 text-white border-slate-900'
                      : isLight ? 'bg-slate-100 border-slate-200 text-slate-600' : 'bg-white/5 border-white/10 text-zinc-300'
                  }`}
                >
                  <Sun className="w-3 h-3" />
                  <span>{pickLang(language, { vi: 'Sáng', en: 'Light', ja: 'ライト', zh: '浅色', ko: '라이트' })}</span>
                </button>
                <button
                  type="button"
                  onClick={() => onSelectChristmasTheme?.()}
                  className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border flex items-center gap-1 cursor-pointer transition-colors ${
                    seasonalTheme === 'christmas'
                      ? 'bg-emerald-700 text-white border-emerald-500'
                      : isLight ? 'bg-slate-100 border-slate-200 text-slate-600' : 'bg-white/5 border-white/10 text-zinc-300'
                  }`}
                >
                  <Snowflake className="w-3 h-3" />
                  <span>Noel</span>
                </button>
                <button
                  type="button"
                  onClick={() => onSelectLiquidGlassTheme?.()}
                  className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border flex items-center gap-1 cursor-pointer transition-colors ${
                    liquidGlass && seasonalTheme !== 'christmas'
                      ? isLight
                        ? 'bg-sky-600 text-white border-sky-400 shadow-sm'
                        : 'bg-sky-500/25 text-sky-100 border-sky-400/60 shadow-sm'
                      : isLight ? 'bg-slate-100 border-slate-200 text-slate-600' : 'bg-white/5 border-white/10 text-zinc-300'
                  }`}
                >
                  <Droplets className="w-3 h-3" />
                  <span>Liquid Glass</span>
                </button>
              </div>
            </div>

            {seasonalTheme === 'christmas' && (
              <div className={`flex flex-wrap items-center justify-between gap-2 px-3 py-2 rounded-xl border text-[11px] ${
                isLight ? 'bg-slate-50 border-slate-200 text-slate-700' : 'bg-white/[0.03] border-white/[0.08] text-zinc-200'
              }`}>
                <div className={`inline-flex items-center p-0.5 rounded-lg border ${
                  isLight ? 'bg-slate-200/60 border-slate-200' : 'bg-black/25 border-white/[0.06]'
                }`}>
                  <button
                    type="button"
                    onClick={() => onSelectChristmasTheme?.('dark')}
                    className={`px-2 py-0.5 rounded-md font-semibold cursor-pointer transition-colors ${
                      themeMode === 'dark'
                        ? 'bg-emerald-600 text-white shadow-sm'
                        : isLight
                        ? 'text-slate-600 hover:text-slate-900'
                        : 'text-zinc-400 hover:text-white'
                    }`}
                  >
                    {pickLang(language, { vi: 'Đêm Noel', en: 'Silent Night', ja: '聖夜 (ダーク)', zh: '圣诞夜 (深色)', ko: '성야 (다크)' })}
                  </button>
                  <button
                    type="button"
                    onClick={() => onSelectChristmasTheme?.('light')}
                    className={`px-2 py-0.5 rounded-md font-semibold cursor-pointer transition-colors ${
                      themeMode === 'light'
                        ? 'bg-slate-900 text-white shadow-sm'
                        : isLight
                        ? 'text-slate-600 hover:text-slate-900'
                        : 'text-zinc-400 hover:text-white'
                    }`}
                  >
                    {pickLang(language, { vi: 'Tuyết Trắng', en: 'Winter Frost', ja: '雪景色 (ライト)', zh: '冬雪 (浅色)', ko: '눈꽃 (라이트)' })}
                  </button>
                </div>

                {(onToggleChristmasSnow || onToggleChristmasSnowMelt) && (
                  <div className="flex items-center gap-1.5">
                    {onToggleChristmasSnow && (
                      <button
                        type="button"
                        onClick={onToggleChristmasSnow}
                        className={`px-2 py-0.5 rounded-md font-semibold flex items-center gap-1 cursor-pointer border transition-colors ${
                          christmasSnowEnabled
                            ? isLight
                              ? 'bg-emerald-100 border-emerald-300 text-emerald-900'
                              : 'bg-emerald-500/15 border-emerald-400/35 text-emerald-200'
                            : isLight
                            ? 'bg-white border-slate-200 text-slate-500'
                            : 'bg-white/[0.04] border-white/10 text-zinc-400'
                        }`}
                      >
                        <Snowflake className="w-3 h-3" />
                        <span>{pickLang(language, { vi: 'Tuyết rơi', en: 'Snow', ja: '降雪', zh: '飘雪', ko: '눈 효과' })}</span>
                      </button>
                    )}
                    {onToggleChristmasSnowMelt && (
                      <button
                        type="button"
                        disabled={!christmasSnowEnabled}
                        onClick={onToggleChristmasSnowMelt}
                        className={`px-2 py-0.5 rounded-md font-semibold flex items-center gap-1 border transition-colors ${
                          !christmasSnowEnabled
                            ? isLight
                              ? 'bg-white/60 border-slate-200 text-slate-400 opacity-50 cursor-not-allowed'
                              : 'bg-white/[0.02] border-white/5 text-zinc-500 opacity-50 cursor-not-allowed'
                            : christmasSnowMeltEnabled
                            ? isLight
                              ? 'bg-emerald-100 border-emerald-300 text-emerald-900 cursor-pointer'
                              : 'bg-emerald-500/15 border-emerald-400/35 text-emerald-200 cursor-pointer'
                            : isLight
                            ? 'bg-white border-slate-200 text-slate-500 cursor-pointer'
                            : 'bg-white/[0.04] border-white/10 text-zinc-400 cursor-pointer'
                        }`}
                      >
                        <Sparkles className="w-3 h-3" />
                        <span>{pickLang(language, { vi: 'Tan tuyết', en: 'Melt', ja: '雪解け', zh: '融雪', ko: '눈 녹기' })}</span>
                      </button>
                    )}
                  </div>
                )}
              </div>
            )}

            {liquidGlass && seasonalTheme !== 'christmas' && (
              <div className={`flex flex-wrap items-center justify-between gap-2 px-3 py-2 rounded-xl border text-[11px] ${
                isLight ? 'bg-slate-50 border-slate-200 text-slate-700' : 'bg-white/[0.03] border-white/[0.08] text-zinc-200'
              }`}>
                <span className="font-semibold">
                  {pickLang(language, { vi: 'Sắc thái kính', en: 'Glass Tone', ja: 'ガラストーン', zh: '玻璃色调', ko: '글래스 톤' })}
                </span>
                <div className={`inline-flex items-center p-0.5 rounded-lg border ${
                  isLight ? 'bg-slate-200/60 border-slate-200' : 'bg-black/25 border-white/[0.06]'
                }`}>
                  <button
                    type="button"
                    onClick={() => onSelectLiquidGlassTheme?.('dark')}
                    className={`px-2 py-0.5 rounded-md font-semibold cursor-pointer transition-colors ${
                      themeMode === 'dark'
                        ? 'bg-sky-500 text-white shadow-sm'
                        : isLight
                        ? 'text-slate-600 hover:text-slate-900'
                        : 'text-zinc-400 hover:text-white'
                    }`}
                  >
                    {pickLang(language, { vi: 'Kính tối', en: 'Obsidian Glass', ja: 'ダークガラス', zh: '暗夜琉璃', ko: '옵시디언 글래스' })}
                  </button>
                  <button
                    type="button"
                    onClick={() => onSelectLiquidGlassTheme?.('light')}
                    className={`px-2 py-0.5 rounded-md font-semibold cursor-pointer transition-colors ${
                      themeMode === 'light'
                        ? 'bg-slate-900 text-white shadow-sm'
                        : isLight
                        ? 'text-slate-600 hover:text-slate-900'
                        : 'text-zinc-400 hover:text-white'
                    }`}
                  >
                    {pickLang(language, { vi: 'Kính băng', en: 'Crystal Frost', ja: 'クリスタル', zh: '冰晶浅色', ko: '크리스탈 프로스트' })}
                  </button>
                </div>
              </div>
            )}
          </div>

          {/* Accent Color Swatches */}
          <div className="pt-2 border-t border-white/5 space-y-2">
            <p className={`text-xs font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
              {pickLang(language, { vi: 'Màu chủ đạo', en: 'Accent Color', ja: 'アクセントカラー', zh: '强调色', ko: '강조 색상' })}
            </p>
            <div className="flex items-center gap-2.5 overflow-x-auto pb-1 no-scrollbar">
              {THEME_PALETTE.map((pal) => (
                <button
                  key={pal.hex}
                  type="button"
                  onClick={() => onUpdateAccentColor(pal.hex)}
                  className={`w-8 h-8 rounded-full border-2 flex items-center justify-center transition-transform cursor-pointer ${
                    rawAccentColor.toLowerCase() === pal.hex.toLowerCase()
                      ? 'scale-110 border-white'
                      : 'border-transparent opacity-70'
                  }`}
                  style={{ backgroundColor: pal.hex }}
                >
                  {rawAccentColor.toLowerCase() === pal.hex.toLowerCase() && (
                    <CheckCircle2 className="w-4 h-4 text-black drop-shadow" />
                  )}
                </button>
              ))}
            </div>
          </div>
        </div>

        {/* 4. Language Card */}
        <div className={`p-4 rounded-2xl border space-y-3 ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          <div className="flex items-center gap-2 text-xs font-bold text-zinc-300">
            <Globe className="w-4 h-4" style={{ color: accentColor }} />
            <span>{pickLang(language, { vi: 'Ngôn ngữ', en: 'Language', ja: '言語', zh: '语言', ko: '언어' })}</span>
          </div>
          <div className="grid grid-cols-2 gap-2 pt-1">
            {SUPPORTED_LANGUAGES.map((l) => (
              <button
                key={l.code}
                type="button"
                onClick={() => onUpdateLanguage?.(l.code)}
                className={`py-2 px-3 rounded-xl text-xs font-semibold border flex items-center justify-between transition-all cursor-pointer ${
                  language === l.code
                    ? 'border-white/30 text-white font-bold bg-white/15'
                    : 'border-white/5 text-zinc-400 bg-white/5'
                }`}
              >
                <span>{l.nativeName}</span>
                <span className="text-[10px] font-mono opacity-60">{l.tag}</span>
              </button>
            ))}
          </div>
        </div>

        {/* 5. Cloud Sync & About Card */}
        <div className={`p-4 rounded-2xl border space-y-3 ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          <div className="flex items-center justify-between">
            <div>
              <span className={`text-xs font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
                {pickLang(language, { vi: 'Đồng bộ Cloud', en: 'Cloud Sync', ja: 'クラウド同期', zh: '云同步', ko: '클라우드 동기화' })}
              </span>
              {cloudStatusMsg && (
                <p className="text-[10px] text-zinc-400 truncate">{cloudStatusMsg}</p>
              )}
            </div>
            <button
              type="button"
              onClick={handleTriggerCloudSync}
              disabled={isCloudSyncing}
              className="px-3 py-1.5 rounded-xl text-xs font-semibold bg-white/5 border border-white/10 text-zinc-200 hover:text-white flex items-center gap-1.5 active:scale-95 disabled:opacity-50 cursor-pointer"
            >
              <RefreshCw className={`w-3.5 h-3.5 ${isCloudSyncing ? 'animate-spin' : ''}`} />
              <span>
                {isCloudSyncing
                  ? pickLang(language, { vi: 'Đang đồng bộ...', en: 'Syncing...', ja: '同期中...', zh: '同步中...', ko: '동기화 중...' })
                  : pickLang(language, { vi: 'Đồng bộ ngay', en: 'Sync Now', ja: '今すぐ同期', zh: '立即同步', ko: '지금 동기화' })}
              </span>
            </button>
          </div>

          <div className="pt-2 border-t border-white/5 flex items-center justify-between text-xs text-zinc-400">
            <span>Spytify Music</span>
            <button
              type="button"
              onClick={() => openWebsite()}
              className="text-zinc-300 hover:text-white hover:underline flex items-center gap-1 cursor-pointer"
            >
              <span>www.spytify.stream</span>
              <ArrowUpRight className="w-3 h-3" />
            </button>
          </div>
          {onStartOnboarding && (
            <div className="pt-2 border-t border-white/5 flex items-center justify-between gap-2 flex-wrap text-xs">
              <span className={themeMode === 'light' ? 'text-slate-700 font-medium' : 'text-zinc-300 font-medium'}>
                {pickLang(language, { vi: 'Hướng dẫn sử dụng', en: 'Interactive App Guide', ja: '操作ガイド', zh: '交互式使用指南', ko: '앱 사용 가이드' })}
              </span>
              <div className="flex items-center gap-1.5">
                {onStartSpyJamOnboarding && (
                  <button
                    type="button"
                    onClick={onStartSpyJamOnboarding}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-semibold border border-white/10 bg-white/5 hover:bg-white/10 text-white flex items-center gap-1 cursor-pointer transition-colors"
                  >
                    <Headphones className="w-3.5 h-3.5" style={{ color: accentColor }} />
                    <span>Spy Jam</span>
                  </button>
                )}
                <button
                  type="button"
                  onClick={onStartOnboarding}
                  className="px-3 py-1 rounded-lg text-[11px] font-semibold border border-white/10 bg-white/5 hover:bg-white/10 text-white flex items-center gap-1.5 cursor-pointer transition-colors"
                >
                  <Compass className="w-3.5 h-3.5" style={{ color: accentColor }} />
                  <span>{pickLang(language, { vi: 'Mở hướng dẫn', en: 'Start Guide', ja: 'ガイドを開始', zh: '开始引导', ko: '가이드 시작' })}</span>
                </button>
              </div>
            </div>
          )}

          {renderClearCacheSection('mobile')}
        </div>
      </div>

      {/* ──────── 1. LEFT SIDEBAR (DESKTOP - DISCORD SCROLL-SPY RAIL) ──────── */}
      <div className={`hidden md:flex md:w-60 border-r flex-col justify-between flex-shrink-0 ${
        isLight ? 'bg-slate-50 border-slate-200' : 'bg-[#09090b] border-white/[0.06]'
      }`}>
        <div className="p-3.5 space-y-3.5 flex-1 overflow-y-auto no-scrollbar">
          {/* User Mini Card */}
          <button
            type="button"
            onClick={() => scrollToSection('profile_appearance')}
            className={`w-full p-2.5 rounded-xl border flex items-center gap-3 text-left transition-colors cursor-pointer ${
              isLight
                ? 'bg-white border-slate-200 hover:bg-slate-50'
                : 'bg-[#111115] border-white/[0.08] hover:bg-white/[0.06]'
            }`}
          >
            <div
              className="w-9 h-9 rounded-full overflow-hidden border border-white/15 flex items-center justify-center text-white font-semibold text-sm flex-shrink-0"
              style={{
                background: resolvedUserAvatar ? 'transparent' : `linear-gradient(135deg, ${accentColor} 0%, #111115 100%)`,
              }}
            >
              {resolvedUserAvatar ? (
                <img src={resolvedUserAvatar} alt="Avatar" referrerPolicy="no-referrer" className="w-full h-full object-cover" />
              ) : (
                <span>{currentUser ? currentUser.display_name.charAt(0).toUpperCase() : 'S'}</span>
              )}
            </div>
            <div className="flex-1 min-w-0">
              <p className={`text-xs font-semibold truncate ${isLight ? 'text-slate-900' : 'text-white'}`}>
                {currentUser ? currentUser.display_name : getTranslation(language, 'profile.guest')}
              </p>
              <span className={`text-[11px] flex items-center gap-1 mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                <Edit3 className="w-2.5 h-2.5 shrink-0" />
                <span className="truncate">{getTranslation(language, 'settings.editProfile')}</span>
              </span>
            </div>
          </button>

          {/* Search Box */}
          <div className="relative">
            <Search className="w-3.5 h-3.5 absolute left-2.5 top-2.5 text-zinc-500" />
            <input
              type="text"
              value={searchFilter}
              onChange={e => setSearchFilter(e.target.value)}
              placeholder={getTranslation(language, 'settings.search')}
              className={`w-full h-8 pl-8 pr-7 rounded-lg text-xs outline-none border transition-colors ${
                isLight
                  ? 'bg-white text-slate-900 border-slate-200 focus:border-slate-400 placeholder-slate-400'
                  : 'bg-[#111115] text-white border-white/[0.08] focus:border-white/25 placeholder-zinc-500'
              }`}
            />
            {searchFilter && (
              <button
                type="button"
                onClick={() => setSearchFilter('')}
                className="absolute right-2 top-2 text-zinc-500 hover:text-zinc-200 cursor-pointer"
                title={pickLang(language, { vi: 'Xóa tìm kiếm', en: 'Clear search', ja: '検索をクリア', zh: '清除搜索', ko: '검색 지우기' })}
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>

          {/* Nav Categories */}
          <div className="space-y-4 pt-1">
            {[
              {
                groupLabel: getTranslation(language, 'settings.userGroup'),
                items: [
                  { key: 'profile_appearance' as SettingsSectionKey, label: getTranslation(language, 'settings.navAppearance'), icon: Palette },
                  { key: 'account' as SettingsSectionKey, label: getTranslation(language, 'settings.navAccount'), icon: UserIcon },
                  { key: 'account_status' as SettingsSectionKey, label: getTranslation(language, 'settings.navAccountStatus'), icon: ShieldCheck },
                ],
              },
              {
                groupLabel: getTranslation(language, 'settings.appGroup'),
                items: [
                  { key: 'playback' as SettingsSectionKey, label: pickLang(language, { vi: 'Phát nhạc & Âm thanh', en: 'Playback', ja: '再生とオーディオ', zh: '播放与音频', ko: '재생 및 오디오' }), icon: Headphones },
                  { key: 'download_storage' as SettingsSectionKey, label: getTranslation(language, 'settings.navDownloads'), icon: FolderDown },
                  { key: 'cloud_sync' as SettingsSectionKey, label: getTranslation(language, 'settings.navCloud'), icon: Cloud },
                  { key: 'system' as SettingsSectionKey, label: getTranslation(language, 'settings.navSystem'), icon: Zap },
                  { key: 'language' as SettingsSectionKey, label: getTranslation(language, 'settings.navLanguage'), icon: Globe },
                  { key: 'activity_history' as SettingsSectionKey, label: getTranslation(language, 'settings.navHistory'), icon: Clock },
                  { key: 'about_contact' as SettingsSectionKey, label: getTranslation(language, 'settings.navAboutContact'), icon: Info },
                ].filter(item => !isStandaloneWebMode || (item.key !== 'download_storage' && item.key !== 'activity_history')),
              },
            ].map((group) => {
              const filteredItems = group.items.filter(
                item => !searchFilter || item.label.toLowerCase().includes(searchFilter.toLowerCase())
              );
              if (filteredItems.length === 0) return null;
              return (
                <div key={group.groupLabel}>
                  <p className={`text-[10px] font-semibold uppercase tracking-wider px-2.5 mb-1.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                    {group.groupLabel}
                  </p>
                  <div className="space-y-0.5">
                    {filteredItems.map(item => {
                      const isCur = activeTab === item.key;
                      const Icon = item.icon;
                      return (
                        <button
                          key={item.key}
                          type="button"
                          onClick={() => scrollToSection(item.key)}
                          className={`relative w-full px-3 py-1.5 rounded-lg text-xs font-medium flex items-center gap-2.5 transition-colors text-left cursor-pointer ${
                            isCur
                              ? isLight ? 'bg-slate-200/80 text-slate-900 font-semibold' : 'bg-white/[0.08] text-white font-semibold'
                              : isLight ? 'text-slate-600 hover:bg-slate-200/50 hover:text-slate-900' : 'text-zinc-400 hover:text-zinc-100 hover:bg-white/[0.04]'
                          }`}
                        >
                          {isCur && (
                            <span
                              className="absolute left-0 top-1.5 bottom-1.5 w-[3px] rounded-full"
                              style={{ backgroundColor: accentColor }}
                            />
                          )}
                          <Icon
                            className="w-3.5 h-3.5 shrink-0"
                            style={{ color: isCur ? accentColor : undefined }}
                          />
                          <span className="truncate">{item.label}</span>
                        </button>
                      );
                    })}
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* Bottom Logout */}
        <div className={`p-3 border-t ${dividerCls}`}>
          {currentUser ? (
            <button
              type="button"
              onClick={onLogout}
              className="w-full px-3 py-2 rounded-lg text-xs font-medium text-red-400 hover:bg-red-500/10 hover:text-red-300 flex items-center gap-2 transition-colors cursor-pointer"
            >
              <LogOut className="w-3.5 h-3.5" />
              <span>{getTranslation(language, 'settings.logout')}</span>
            </button>
          ) : (
            <button
              type="button"
              onClick={onOpenAuth}
              style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
              className="w-full px-3 py-2 rounded-lg text-xs font-semibold flex items-center justify-center gap-2 cursor-pointer transition-opacity hover:opacity-90"
            >
              <span>{getTranslation(language, 'profile.loginBtn')}</span>
            </button>
          )}
        </div>
      </div>

      {/* ──────── 2. RIGHT CONTENT PANE (DISCORD SINGLE-PAGE SCROLLABLE SETTINGS) ──────── */}
      <div
        ref={settingsScrollRef}
        onScroll={handleSettingsScroll}
        className="hidden md:block flex-1 md:overflow-y-auto scroll-smooth"
      >
        <div className="w-full max-w-3xl mx-auto px-6 sm:px-8 py-6 space-y-10">
          {/* ─── SECTION 1: PROFILE & APPEARANCE ─── */}
          <section
            ref={(el) => {
              sectionRefs.current.profile_appearance = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>{getTranslation(language, 'settings.navAppearance')}</h2>
              <p className={subtextCls}>{getTranslation(language, 'settings.appearanceDescription')}</p>
            </div>

            {/* Unified Profile Hero Studio Card (3:1 Banner + Avatar + Display Name) */}
            <div className={`${cardCls} overflow-hidden @container`}>
              {renderProfileBannerCard(true)}

              <div className="px-4 pb-3">
                <div className="flex items-end justify-between gap-2.5 flex-wrap">
                  <div className="flex items-end gap-3 min-w-0 flex-1">
                    <button
                      type="button"
                      onClick={() => (currentUser ? fileInputRef.current?.click() : onOpenAuth())}
                      title={getTranslation(language, 'profile.uploadAvatar')}
                      className={`relative w-16 h-16 rounded-full -mt-8 z-10 overflow-hidden shrink-0 cursor-pointer group/avatar ring-[3px] shadow-lg flex items-center justify-center text-white font-bold text-lg transition-transform active:scale-95 ${
                        isLight ? 'ring-white' : 'ring-[#111115]'
                      }`}
                      style={{
                        background: resolvedUserAvatar
                          ? isLight
                            ? '#ffffff'
                            : '#111115'
                          : `linear-gradient(135deg, ${accentColor} 0%, #111115 100%)`,
                      }}
                    >
                      {resolvedUserAvatar ? (
                        <img
                          src={resolvedUserAvatar}
                          alt="Avatar"
                          referrerPolicy="no-referrer"
                          className="w-full h-full object-cover"
                        />
                      ) : (
                        <span>{currentUser ? currentUser.display_name.charAt(0).toUpperCase() : 'S'}</span>
                      )}
                      <span className="absolute inset-0 bg-black/55 opacity-0 group-hover/avatar:opacity-100 flex items-center justify-center transition-opacity">
                        <Camera className="w-4 h-4 text-white" />
                      </span>
                    </button>

                    <div className="min-w-0 flex-1 pt-1.5">
                      <h3 className={`text-sm font-bold truncate leading-tight ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {currentUser ? currentUser.display_name : getTranslation(language, 'profile.guest')}
                      </h3>
                      <p className={`text-[11px] truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        @{currentUser ? currentUser.username : 'guest'}
                        {userBio ? ` • ${userBio}` : ''}
                      </p>
                    </div>
                  </div>

                  <div className="flex items-center gap-2 shrink-0 pt-1.5">
                    <button
                      type="button"
                      onClick={openEditMediaModal}
                      className={`${btnSecondaryCls} px-2.5 py-1.5 text-xs flex items-center gap-1.5`}
                    >
                      <Edit3 className="w-3.5 h-3.5" />
                      <span>{pickLang(language, { vi: 'Chỉnh sửa', en: 'Edit', ja: '編集', zh: '编辑', ko: '편집' })}</span>
                    </button>
                  </div>
                </div>
              </div>

              {/* Circular Spy Preset Avatars Strip */}
              <div className={`px-4 py-2.5 border-t ${dividerCls} flex flex-col @[460px]:flex-row @[460px]:items-center justify-between gap-2.5`}>
                <div className="min-w-0">
                  <p className={`text-xs font-semibold ${isLight ? 'text-slate-800' : 'text-zinc-200'}`}>
                    {pickLang(language, {
                      vi: 'Avatar đặc nhiệm có sẵn',
                      en: 'Preset Spy Avatars',
                      ja: 'プリセット Spy アバター',
                      zh: '预设特工头像',
                      ko: '기본 스파이 아바타',
                    })}
                  </p>
                  <p className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {pickLang(language, {
                      vi: 'Chọn nhanh 1 chạm hoặc tải ảnh riêng bên trên',
                      en: 'Quick 1-tap select or upload your own above',
                      ja: 'ワンタップで選択、または上で画像をアップロード',
                      zh: '一键快速选择，或在上方上传自定义头像',
                      ko: '원탭으로 빠르게 선택하거나 위에서 직접 업로드',
                    })}
                  </p>
                </div>
                <div className="flex items-center gap-1.5 flex-nowrap shrink-0">
                  {themedPresets.map((preset) => {
                    const isSelected = activePresetId === preset.id || currentUser?.avatar === preset.svg;
                    return (
                      <button
                        key={preset.id}
                        type="button"
                        onClick={() => onUpdateAvatar(preset.svg)}
                        title={preset.name}
                        className={`w-8 h-8 rounded-full overflow-hidden border transition-all cursor-pointer shrink-0 ${
                          isSelected
                            ? isLight
                              ? 'ring-2 ring-slate-900 ring-offset-2 ring-offset-white scale-105 border-slate-900'
                              : 'ring-2 ring-white ring-offset-2 ring-offset-[#111115] scale-105 border-white'
                            : isLight
                            ? 'border-slate-200 hover:scale-105 opacity-95 hover:opacity-100 shadow-xs'
                            : 'border-white/15 hover:scale-105 opacity-85 hover:opacity-100'
                        }`}
                      >
                        <img src={preset.svg} alt={preset.name} className="w-full h-full object-cover" />
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Inline Display Name */}
              {currentUser && onUpdateDisplayName && (
                <div className={`px-4 py-2.5 border-t ${dividerCls} flex flex-col @[460px]:flex-row @[460px]:items-center justify-between gap-2.5`}>
                  <div className="min-w-0">
                    <h3 className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {pickLang(language, { vi: 'Tên hiển thị', en: 'Display Name', ja: '表示名', zh: '显示名称', ko: '표시 이름' })}
                    </h3>
                    <p className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {pickLang(language, {
                        vi: 'Hiển thị trên Spy Jam & Hồ sơ',
                        en: 'Shown across Spy Jam & Profile',
                        ja: 'Spy Jam とプロフィールに表示',
                        zh: '显示在 Spy Jam 和个人资料中',
                        ko: 'Spy Jam 및 프로필에 표시됨',
                      })}
                    </p>
                  </div>
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (displayNameInput.trim()) {
                        onUpdateDisplayName(displayNameInput.trim());
                      }
                    }}
                    className="flex items-center gap-2 w-full @[460px]:w-auto @[460px]:min-w-[230px]"
                  >
                    <input
                      type="text"
                      maxLength={32}
                      value={displayNameInput}
                      onChange={(e) => setDisplayNameInput(e.target.value)}
                      placeholder={pickLang(language, {
                        vi: 'Nhập tên hiển thị...',
                        en: 'Enter display name...',
                        ja: '表示名を入力...',
                        zh: '输入显示名称...',
                        ko: '표시 이름 입력...',
                      })}
                      className={`flex-1 px-3 py-1.5 rounded-lg text-xs border outline-none ${
                        isLight
                          ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                          : 'bg-[#16161c] border-white/[0.08] text-white focus:border-white/25'
                      }`}
                    />
                    <button
                      type="submit"
                      disabled={!displayNameInput.trim() || displayNameInput.trim() === currentUser.display_name}
                      className={`px-3.5 py-1.5 rounded-lg text-xs font-semibold transition-colors cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed shrink-0 ${
                        isLight
                          ? 'bg-slate-900 hover:bg-slate-800 text-white'
                          : 'bg-white hover:bg-zinc-200 text-black'
                      }`}
                    >
                      {getTranslation(language, 'settings.save')}
                    </button>
                  </form>
                </div>
              )}
            </div>

            {/* Theme Mode & Accent Color */}
            <div className={`${cardCls} p-4 space-y-5 @container`}>
              <div>
                <span className={`text-xs font-semibold block mb-2.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  {getTranslation(language, 'profile.themeMode')}
                </span>
                <div className="grid grid-cols-1 @[520px]:grid-cols-2 @[860px]:grid-cols-4 gap-2.5">
                  <button
                    type="button"
                    data-keep-dark="true"
                    onClick={() => onSelectChristmasTheme?.()}
                    className={`p-3 rounded-xl border text-left flex items-center justify-between gap-2.5 transition-colors cursor-pointer bg-[#0a1c15] ${
                      seasonalTheme === 'christmas'
                        ? 'border-emerald-400/70 ring-1 ring-emerald-400/35 shadow-md'
                        : 'border-[#1d3c2e] hover:border-emerald-500/50 shadow-sm'
                    }`}
                  >
                    <div className="flex items-center gap-2.5 min-w-0 flex-1">
                      <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 bg-gradient-to-br from-red-500/25 via-emerald-500/20 to-amber-400/15 border border-emerald-400/30">
                        <TreePine className="w-4 h-4 text-emerald-300" />
                      </div>
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center gap-1.5 min-w-0">
                          <p className="text-xs font-semibold truncate text-white">
                            {pickLang(language, {
                              vi: 'Giáng sinh',
                              en: 'Christmas',
                              ja: 'クリスマス',
                              zh: '圣诞节',
                              ko: '크리스마스',
                            })}
                          </p>
                          <span className="px-1.5 py-0.5 rounded text-[9px] font-bold bg-emerald-500/20 text-emerald-200 border border-emerald-400/30 flex-shrink-0">
                            {pickLang(language, {
                              vi: 'Mặc định',
                              en: 'Default',
                              ja: 'デフォルト',
                              zh: '默认',
                              ko: '기본',
                            })}
                          </span>
                        </div>
                        <p className="text-[11px] truncate text-emerald-200/75">
                          {pickLang(language, {
                            vi: 'Đêm Noel & Tuyết rơi',
                            en: 'Festive Pine & Snow',
                            ja: '聖夜と雪景色',
                            zh: '圣诞夜与飘雪',
                            ko: '크리스마스 밤 & 눈',
                          })}
                        </p>
                      </div>
                    </div>
                    {seasonalTheme === 'christmas' && (
                      <div
                        className="w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0"
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                      >
                        <Check className="w-3 h-3" />
                      </div>
                    )}
                  </button>

                  <button
                    type="button"
                    data-keep-dark="true"
                    onClick={() => (onSelectStandardTheme ? onSelectStandardTheme('dark') : (themeMode === 'light' && onToggleThemeMode()))}
                    className={`p-3 rounded-xl border text-left flex items-center justify-between gap-2.5 transition-colors cursor-pointer bg-[#09090b] ${
                      seasonalTheme !== 'christmas' && !liquidGlass && themeMode === 'dark'
                        ? 'border-white/40 ring-1 ring-white/20'
                        : 'border-[#27272a] hover:border-zinc-500 shadow-sm'
                    }`}
                  >
                    <div className="flex items-center gap-2.5 min-w-0 flex-1">
                      <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 bg-[#161620] border border-white/10">
                        <Moon className="w-4 h-4 text-zinc-200" />
                      </div>
                      <div className="min-w-0 flex-1">
                        <p className="text-xs font-semibold truncate text-white">
                          {getTranslation(language, 'profile.darkStealth')}
                        </p>
                        <p className="text-[11px] truncate text-zinc-400">
                          {getTranslation(language, 'profile.darkStealthDesc')}
                        </p>
                      </div>
                    </div>
                    {seasonalTheme !== 'christmas' && !liquidGlass && themeMode === 'dark' && (
                      <div
                        className="w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0"
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                      >
                        <Check className="w-3 h-3" />
                      </div>
                    )}
                  </button>

                  <button
                    type="button"
                    onClick={() => (onSelectStandardTheme ? onSelectStandardTheme('light') : (themeMode === 'dark' && onToggleThemeMode()))}
                    className={`p-3 rounded-xl border text-left flex items-center justify-between gap-2.5 transition-colors cursor-pointer bg-white ${
                      seasonalTheme !== 'christmas' && !liquidGlass && themeMode === 'light'
                        ? 'border-slate-900 ring-1 ring-slate-900/20'
                        : 'border-slate-300 opacity-85 hover:opacity-100'
                    }`}
                  >
                    <div className="flex items-center gap-2.5 min-w-0 flex-1">
                      <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 bg-amber-50 border border-amber-200">
                        <Sun className="w-4 h-4 text-amber-500" />
                      </div>
                      <div className="min-w-0 flex-1">
                        <p className="text-xs font-semibold truncate text-slate-900">
                          {getTranslation(language, 'profile.lightDossier')}
                        </p>
                        <p className="text-[11px] truncate text-slate-500">
                          {getTranslation(language, 'profile.lightDossierDesc')}
                        </p>
                      </div>
                    </div>
                    {seasonalTheme !== 'christmas' && !liquidGlass && themeMode === 'light' && (
                      <div
                        className="w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0"
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                      >
                        <Check className="w-3 h-3" />
                      </div>
                    )}
                  </button>

                  <button
                    type="button"
                    data-keep-dark="true"
                    onClick={() => onSelectLiquidGlassTheme?.()}
                    className={`p-3 rounded-xl border text-left flex items-center justify-between gap-2.5 transition-all cursor-pointer bg-gradient-to-br from-[#101c2e] via-[#13172b] to-[#0b101b] shadow-[inset_0_1px_0_rgba(255,255,255,0.28)] ${
                      liquidGlass && seasonalTheme !== 'christmas'
                        ? 'border-sky-400/75 ring-1 ring-sky-400/40 shadow-md'
                        : 'border-white/20 hover:border-sky-400/50 shadow-sm'
                    }`}
                  >
                    <div className="flex items-center gap-2.5 min-w-0 flex-1">
                      <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 bg-gradient-to-br from-sky-400/30 via-indigo-400/20 to-white/15 border border-white/30 shadow-[inset_0_1px_0_rgba(255,255,255,0.45)]">
                        <Droplets className="w-4 h-4 text-sky-200" />
                      </div>
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center gap-1.5 min-w-0">
                          <p className="text-xs font-semibold truncate text-white">
                            Liquid Glass
                          </p>
                          <span className="px-1.5 py-0.5 rounded text-[9px] font-bold bg-sky-400/20 text-sky-100 border border-sky-300/35 flex-shrink-0">
                            {pickLang(language, {
                              vi: 'Mới',
                              en: 'New',
                              ja: '新機能',
                              zh: '新模式',
                              ko: '신규',
                            })}
                          </span>
                        </div>
                        <p className="text-[11px] truncate text-sky-100/75">
                          {pickLang(language, {
                            vi: 'Kính lỏng trong suốt & khúc xạ',
                            en: 'Translucent refractive glass',
                            ja: '透明感のあるリキッドガラス',
                            zh: '通透折射液态玻璃',
                            ko: '투명 굴절 리퀴드 글래스',
                          })}
                        </p>
                      </div>
                    </div>
                    {liquidGlass && seasonalTheme !== 'christmas' && (
                      <div
                        className="w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0"
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                      >
                        <Check className="w-3 h-3" />
                      </div>
                    )}
                  </button>
                </div>

                {seasonalTheme === 'christmas' && (
                  <div className={`mt-3 rounded-xl border divide-y overflow-hidden ${
                    isLight
                      ? 'bg-slate-50/80 border-slate-200 divide-slate-200/80'
                      : 'bg-white/[0.025] border-white/[0.08] divide-white/[0.06]'
                  }`}>
                    {/* Row 1: Christmas Tone Segmented Control */}
                    <div className="px-3.5 py-2.5 flex flex-wrap items-center justify-between gap-2.5">
                      <span className={`text-[11px] font-semibold ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                        {pickLang(language, {
                          vi: 'Sắc thái Noel',
                          en: 'Christmas Tone',
                          ja: 'クリスマストーン',
                          zh: '圣诞色调',
                          ko: '크리스마스 톤',
                        })}
                      </span>
                      <div className={`inline-flex items-center p-0.5 rounded-lg border ${
                        isLight ? 'bg-slate-200/60 border-slate-200' : 'bg-black/25 border-white/[0.06]'
                      }`}>
                        <button
                          type="button"
                          onClick={() => onSelectChristmasTheme?.('dark')}
                          className={`px-2.5 py-1 rounded-md text-[11px] font-semibold cursor-pointer transition-all flex items-center gap-1.5 ${
                            themeMode === 'dark'
                              ? 'bg-emerald-600 text-white shadow-sm'
                              : isLight
                              ? 'text-slate-600 hover:text-slate-900'
                              : 'text-zinc-400 hover:text-white'
                          }`}
                        >
                          <Moon className="w-3 h-3" />
                          <span>
                            {pickLang(language, {
                              vi: 'Đêm Noel (Tối)',
                              en: 'Silent Night (Dark)',
                              ja: 'サイレントナイト（ダーク）',
                              zh: '圣诞夜（深色）',
                              ko: '사일런트 나이트 (다크)',
                            })}
                          </span>
                        </button>
                        <button
                          type="button"
                          onClick={() => onSelectChristmasTheme?.('light')}
                          className={`px-2.5 py-1 rounded-md text-[11px] font-semibold cursor-pointer transition-all flex items-center gap-1.5 ${
                            themeMode === 'light'
                              ? 'bg-slate-900 text-white shadow-sm'
                              : isLight
                              ? 'text-slate-600 hover:text-slate-900'
                              : 'text-zinc-400 hover:text-white'
                          }`}
                        >
                          <Snowflake className="w-3 h-3" />
                          <span>
                            {pickLang(language, {
                              vi: 'Tuyết Trắng (Sáng)',
                              en: 'Winter Frost (Light)',
                              ja: 'ウィンターフロスト（ライト）',
                              zh: '冬日霜雪（浅色）',
                              ko: '윈터 프로스트 (라이트)',
                            })}
                          </span>
                        </button>
                      </div>
                    </div>

                    {/* Row 2: Snowfall & Melt Effects Grouped Together */}
                    {(onToggleChristmasSnow || onToggleChristmasSnowMelt) && (
                      <div className="px-3.5 py-2.5 flex flex-wrap items-center justify-between gap-2.5">
                        <span className={`text-[11px] font-semibold ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                          {pickLang(language, {
                            vi: 'Hiệu ứng mùa đông',
                            en: 'Snow Effects',
                            ja: '雪エフェクト',
                            zh: '冬日雪景特效',
                            ko: '겨울 눈 효과',
                          })}
                        </span>
                        <div className="flex flex-wrap items-center gap-2">
                          {onToggleChristmasSnow && (
                            <button
                              type="button"
                              onClick={onToggleChristmasSnow}
                              className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border cursor-pointer transition-colors flex items-center gap-1.5 ${
                                christmasSnowEnabled
                                  ? isLight
                                    ? 'bg-emerald-100 border-emerald-300 text-emerald-900'
                                    : 'bg-emerald-500/15 border-emerald-400/35 text-emerald-200'
                                  : isLight
                                  ? 'bg-white border-slate-200 text-slate-500 hover:text-slate-800'
                                  : 'bg-white/[0.04] border-white/10 text-zinc-400 hover:text-white'
                              }`}
                            >
                              <Snowflake className="w-3.5 h-3.5" />
                              <span>
                                {christmasSnowEnabled
                                  ? pickLang(language, {
                                      vi: 'Hiệu ứng tuyết: Bật',
                                      en: 'Snowfall: On',
                                      ja: '降雪エフェクト：オン',
                                      zh: '飘雪特效：开启',
                                      ko: '눈 효과: 켜짐',
                                    })
                                  : pickLang(language, {
                                      vi: 'Hiệu ứng tuyết: Tắt',
                                      en: 'Snowfall: Off',
                                      ja: '降雪エフェクト：オフ',
                                      zh: '飘雪特效：关闭',
                                      ko: '눈 효과: 꺼짐',
                                    })}
                              </span>
                            </button>
                          )}

                          {onToggleChristmasSnowMelt && (
                            <button
                              type="button"
                              disabled={!christmasSnowEnabled}
                              onClick={onToggleChristmasSnowMelt}
                              className={`px-2.5 py-1 rounded-lg text-[11px] font-semibold border transition-colors flex items-center gap-1.5 ${
                                !christmasSnowEnabled
                                  ? isLight
                                    ? 'bg-white/60 border-slate-200 text-slate-400 opacity-50 cursor-not-allowed'
                                    : 'bg-white/[0.02] border-white/5 text-zinc-500 opacity-50 cursor-not-allowed'
                                  : christmasSnowMeltEnabled
                                  ? isLight
                                    ? 'bg-emerald-100 border-emerald-300 text-emerald-900 cursor-pointer'
                                    : 'bg-emerald-500/15 border-emerald-400/35 text-emerald-200 cursor-pointer'
                                  : isLight
                                  ? 'bg-white border-slate-200 text-slate-500 hover:text-slate-800 cursor-pointer'
                                  : 'bg-white/[0.04] border-white/10 text-zinc-400 hover:text-white cursor-pointer'
                              }`}
                            >
                              <Sparkles className="w-3.5 h-3.5" />
                              <span>
                                {christmasSnowMeltEnabled
                                  ? pickLang(language, {
                                      vi: 'Tan tuyết: Bật',
                                      en: 'Snow Melt: On',
                                      ja: '雪解け：オン',
                                      zh: '融雪效果：开启',
                                      ko: '눈 녹기: 켜짐',
                                    })
                                  : pickLang(language, {
                                      vi: 'Tan tuyết: Tắt',
                                      en: 'Snow Melt: Off',
                                      ja: '雪解け：オフ',
                                      zh: '融雪效果：关闭',
                                      ko: '눈 녹기: 꺼짐',
                                    })}
                              </span>
                            </button>
                          )}
                        </div>
                      </div>
                    )}
                  </div>
                )}

                {liquidGlass && seasonalTheme !== 'christmas' && (
                  <div className={`mt-3 rounded-xl border divide-y overflow-hidden ${
                    isLight
                      ? 'bg-slate-50/80 border-slate-200 divide-slate-200/80'
                      : 'bg-white/[0.025] border-white/[0.08] divide-white/[0.06]'
                  }`}>
                    <div className="px-3.5 py-2.5 flex flex-wrap items-center justify-between gap-2.5">
                      <span className={`text-[11px] font-semibold ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                        {pickLang(language, {
                          vi: 'Sắc thái kính',
                          en: 'Glass Tone',
                          ja: 'ガラストーン',
                          zh: '玻璃色调',
                          ko: '글래스 톤',
                        })}
                      </span>
                      <div className={`inline-flex items-center p-0.5 rounded-lg border ${
                        isLight ? 'bg-slate-200/60 border-slate-200' : 'bg-black/25 border-white/[0.06]'
                      }`}>
                        <button
                          type="button"
                          onClick={() => onSelectLiquidGlassTheme?.('dark')}
                          className={`px-2.5 py-1 rounded-md text-[11px] font-semibold cursor-pointer transition-all flex items-center gap-1.5 ${
                            themeMode === 'dark'
                              ? 'bg-sky-500 text-white shadow-sm'
                              : isLight
                              ? 'text-slate-600 hover:text-slate-900'
                              : 'text-zinc-400 hover:text-white'
                          }`}
                        >
                          <Moon className="w-3 h-3" />
                          <span>
                            {pickLang(language, {
                              vi: 'Kính tối (Tối)',
                              en: 'Obsidian Glass (Dark)',
                              ja: 'オブシディアン（ダーク）',
                              zh: '暗夜琉璃（深色）',
                              ko: '옵시디언 글래스 (다크)',
                            })}
                          </span>
                        </button>
                        <button
                          type="button"
                          onClick={() => onSelectLiquidGlassTheme?.('light')}
                          className={`px-2.5 py-1 rounded-md text-[11px] font-semibold cursor-pointer transition-all flex items-center gap-1.5 ${
                            themeMode === 'light'
                              ? 'bg-slate-900 text-white shadow-sm'
                              : isLight
                              ? 'text-slate-600 hover:text-slate-900'
                              : 'text-zinc-400 hover:text-white'
                          }`}
                        >
                          <Sun className="w-3 h-3" />
                          <span>
                            {pickLang(language, {
                              vi: 'Kính băng (Sáng)',
                              en: 'Crystal Frost (Light)',
                              ja: 'クリスタルフロスト（ライト）',
                              zh: '冰晶霜玻璃（浅色）',
                              ko: '크리스탈 프로스트 (라이트)',
                            })}
                          </span>
                        </button>
                      </div>
                    </div>
                  </div>
                )}
              </div>

              <div className={`pt-4 border-t ${dividerCls}`}>
                <span className={`text-xs font-semibold block mb-2.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  {getTranslation(language, 'profile.accentColor')}
                </span>
                <div className="grid grid-cols-1 @[320px]:grid-cols-2 @[580px]:grid-cols-4 gap-2.5">
                  {THEME_PALETTE.map((theme) => {
                    const isSelected = rawAccentColor.toUpperCase() === theme.hex.toUpperCase();
                    return (
                      <button
                        key={theme.hex}
                        type="button"
                        onClick={() => onUpdateAccentColor(theme.hex)}
                        className={`p-2.5 rounded-xl border text-left flex items-center gap-2.5 transition-colors cursor-pointer min-w-0 ${
                          isSelected
                            ? isLight
                              ? 'bg-slate-100 border-slate-900'
                              : 'bg-white/[0.08] border-white/35'
                            : isLight
                            ? 'bg-slate-50 border-slate-200 hover:bg-slate-100'
                            : 'bg-white/[0.02] border-white/[0.06] hover:bg-white/[0.05]'
                        }`}
                      >
                        <div
                          className={`w-6 h-6 rounded-md flex items-center justify-center flex-shrink-0 border ${
                            isLight ? 'border-black/15' : 'border-white/10'
                          }`}
                          style={{ backgroundColor: theme.hex }}
                        >
                          {isSelected && (
                            <Check className={`w-3.5 h-3.5 ${theme.hex === '#FFFFFF' || theme.hex === '#FFE600' ? 'text-black' : 'text-white'}`} />
                          )}
                        </div>
                        <div className="min-w-0">
                          <p className={`text-xs font-semibold truncate ${isLight ? 'text-slate-900' : 'text-white'}`}>
                            {theme.name}
                          </p>
                          <p className={`text-[10px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                            {getTranslation(language, `palette.${theme.key}`) || theme.desc}
                          </p>
                        </div>
                      </button>
                    );
                  })}
                </div>

                <div className={`mt-3 flex items-center gap-3 p-3 ${subCardCls}`}>
                  <input
                    type="color"
                    value={rawAccentColor}
                    onChange={(e) => onUpdateAccentColor(e.target.value)}
                    className="w-7 h-7 rounded cursor-pointer bg-transparent border-0 outline-none shrink-0"
                    title={getTranslation(language, 'profile.customHex')}
                  />
                  <div className="flex-1 min-w-0">
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'profile.customHex')}
                    </p>
                    <p className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'profile.customHexDesc')}
                    </p>
                  </div>
                  <span className={`text-xs font-mono font-medium px-2.5 py-1 rounded-md border ${
                    isLight ? 'bg-white border-slate-200 text-slate-800' : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                  }`}>
                    {rawAccentColor.toUpperCase()}
                  </span>
                </div>
              </div>
            </div>
          </section>

          {/* ─── SECTION 2: ACCOUNT ─── */}
          <section
            ref={(el) => {
              sectionRefs.current.account = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>{getTranslation(language, 'settings.accountTitle')}</h2>
              <p className={subtextCls}>{getTranslation(language, 'settings.accountDescription')}</p>
            </div>

            <div className={`${cardCls} divide-y ${dividerCls}`}>
              <div className="p-4 flex items-center justify-between gap-4">
                <div className="min-w-0">
                  <p className={`text-[11px] font-medium ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {getTranslation(language, 'settings.username')}
                  </p>
                  <p className={`text-sm font-semibold mt-0.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                    @{currentUser ? currentUser.username : 'khach'}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() =>
                    setFeatureNotice({
                      tone: 'coming_soon',
                      title: pickLang(language, {
                        vi: 'Đổi tên đăng nhập chưa khả dụng',
                        en: 'Username Editing Unavailable',
                        ja: 'ユーザー名変更は未対応です',
                        zh: '暂不支持修改用户名',
                        ko: '사용자 이름 변경 미지원',
                      }),
                      message: getTranslation(language, 'settings.usernameManaged'),
                    })
                  }
                  className={btnSecondaryCls}
                >
                  {getTranslation(language, 'settings.edit')}
                </button>
              </div>

              <div className="p-4 flex items-center justify-between gap-4">
                <div className="min-w-0">
                  <p className={`text-[11px] font-medium ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {getTranslation(language, 'settings.displayName')}
                  </p>
                  <p className={`text-sm font-semibold mt-0.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                    {currentUser ? currentUser.display_name : getTranslation(language, 'settings.guestNotSignedIn')}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => scrollToSection('profile_appearance')}
                  className={btnSecondaryCls}
                >
                  {getTranslation(language, 'settings.edit')}
                </button>
              </div>

              <div className="p-4 flex items-center justify-between gap-4">
                <div className="flex-1 min-w-0">
                  <p className={`text-[11px] font-medium ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {getTranslation(language, 'settings.bio')}
                  </p>
                  {isEditingBio ? (
                    <div className="mt-1.5 flex items-center gap-2">
                      <input
                        type="text"
                        maxLength={160}
                        value={userBio}
                        onChange={e => setUserBio(e.target.value)}
                        className={`flex-1 px-3 py-1.5 rounded-lg text-xs border outline-none ${
                          isLight
                            ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                            : 'bg-[#16161c] border-white/[0.08] text-white focus:border-white/25'
                        }`}
                      />
                      <button
                        type="button"
                        onClick={() => {
                          try {
                            localStorage.setItem('spytify_user_bio', userBio.trim());
                            if (currentUser?.id) {
                              localStorage.setItem(`spytify_user_bio_${currentUser.id}`, userBio.trim());
                            }
                          } catch {}
                          onUpdateBio(userBio.trim());
                          setIsEditingBio(false);
                        }}
                        style={{
                          backgroundColor: accentColor,
                          color: getContrastTextColor(accentColor),
                        }}
                        className="px-3 py-1.5 rounded-lg text-xs font-semibold cursor-pointer transition-opacity hover:opacity-90"
                      >
                        {getTranslation(language, 'settings.save')}
                      </button>
                    </div>
                  ) : (
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                      {userBio || getTranslation(language, 'settings.bioNotSet')}
                    </p>
                  )}
                </div>
                {!isEditingBio && (
                  <button
                    type="button"
                    onClick={() => setIsEditingBio(true)}
                    className={btnSecondaryCls}
                  >
                    {getTranslation(language, 'settings.edit')}
                  </button>
                )}
              </div>

              <div className="p-4 flex items-center justify-between gap-4">
                <div className="min-w-0">
                  <p className={`text-[11px] font-medium ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {getTranslation(language, 'settings.email')}
                  </p>
                  <p className={`text-sm font-medium mt-0.5 truncate ${isLight ? 'text-slate-900' : 'text-white'}`}>
                    {currentUser?.email ? currentUser.email : getTranslation(language, 'settings.emailNotLinked')}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() =>
                    setFeatureNotice({
                      tone: 'coming_soon',
                      title: pickLang(language, {
                        vi: 'Đổi email chưa khả dụng',
                        en: 'Email Editing Unavailable',
                        ja: 'メールアドレス変更は未対応です',
                        zh: '暂不支持修改邮箱',
                        ko: '이메일 변경 미지원',
                      }),
                      message: getTranslation(language, 'settings.emailSyncedCloud'),
                    })
                  }
                  className={btnSecondaryCls}
                >
                  {getTranslation(language, 'settings.edit')}
                </button>
              </div>

              <div className="p-4 flex items-center justify-between gap-4">
                <div className="min-w-0">
                  <p className={`text-[11px] font-medium ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {getTranslation(language, 'settings.phone')}
                  </p>
                  <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                    {getTranslation(language, 'settings.phoneNotAdded')}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() =>
                    setFeatureNotice({
                      tone: 'coming_soon',
                      title: pickLang(language, {
                        vi: 'Số điện thoại bảo mật',
                        en: 'Security Phone Number',
                        ja: 'セキュリティ電話番号',
                        zh: '安全手机号',
                        ko: '보안 전화번호',
                      }),
                      message: getTranslation(language, 'settings.phoneComingSoon'),
                    })
                  }
                  className={btnSecondaryCls}
                >
                  {getTranslation(language, 'settings.add')}
                </button>
              </div>
            </div>

            {/* Password & Security */}
            <div className="space-y-2.5 pt-1">
              <h3 className={`text-xs font-semibold uppercase tracking-wider ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                {getTranslation(language, 'settings.passwordSecurity')}
              </h3>
              <div className={`${cardCls} divide-y ${dividerCls}`}>
                <div className="p-4 flex items-center justify-between gap-3">
                  <div className="min-w-0">
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {pickLang(language, {
                        vi: 'Tài khoản Google bảo vệ & khôi phục',
                        en: 'Linked Google Recovery Account',
                        ja: '連携済み Google リカバリーアカウント',
                        zh: '已绑定的 Google 恢复账号',
                        ko: '연결된 Google 복구 계정',
                      })}
                    </p>
                    <p className={`text-xs truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {currentUser?.email
                        ? currentUser.email
                        : pickLang(language, {
                            vi: 'Chưa liên kết Google (hãy đăng nhập Google để gắn)',
                            en: 'Not linked (sign in with Google to connect)',
                            ja: '未連携（Google でログインして接続してください）',
                            zh: '未绑定（请使用 Google 登录以关联）',
                            ko: '연결되지 않음 (Google 로그인으로 연결)',
                          })}
                    </p>
                  </div>
                  {currentUser?.email ? (
                    <span className="text-[11px] px-2.5 py-1 rounded-full bg-emerald-500/10 border border-emerald-500/25 text-emerald-400 font-medium shrink-0 flex items-center gap-1">
                      <CheckCircle2 className="w-3 h-3" />
                      <span>{pickLang(language, { vi: 'Đã gắn Google', en: 'Google Linked', ja: 'Google 連携済み', zh: '已绑定 Google', ko: 'Google 연결됨' })}</span>
                    </span>
                  ) : (
                    <span className="text-[11px] px-2.5 py-1 rounded-full bg-amber-500/10 border border-amber-500/25 text-amber-300 font-medium shrink-0">
                      {pickLang(language, { vi: 'Chưa liên kết', en: 'Not linked', ja: '未連携', zh: '未绑定', ko: '미연결' })}
                    </span>
                  )}
                </div>

                <div className="p-4 space-y-2.5">
                  <div className="flex items-center justify-between gap-3 flex-wrap">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {getTranslation(language, 'settings.password')}
                      </p>
                      <p className={`text-xs font-mono mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        ••••••••••••
                      </p>
                    </div>
                    <div className="flex items-center gap-2 shrink-0 flex-wrap">
                      {currentUser && (
                        <button
                          type="button"
                          disabled={logoutAllLoading}
                          onClick={handleLogoutAllDevices}
                          className={`${btnSecondaryCls} flex items-center gap-1.5 disabled:opacity-50`}
                        >
                          <LogOut className="w-3.5 h-3.5" />
                          <span>
                            {logoutAllLoading
                              ? pickLang(language, { vi: 'Đang thu hồi...', en: 'Revoking...', ja: '取消中...', zh: '处理中...', ko: '처리 중...' })
                              : pickLang(language, { vi: 'Đăng xuất mọi thiết bị khác', en: 'Log out other devices', ja: '他の端末をログアウト', zh: '注销其他设备', ko: '다른 기기 로그아웃' })}
                          </span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={handleOpenChangePasswordModal}
                        className={btnSecondaryCls}
                      >
                        {pickLang(language, { vi: 'Đổi mật khẩu', en: 'Change Password', ja: 'パスワード変更', zh: '修改密码', ko: '비밀번호 변경' })}
                      </button>
                    </div>
                  </div>
                  {logoutAllMsg && (
                    <p className={`text-[11px] ${logoutAllMsg.ok ? 'text-emerald-400' : 'text-rose-400'}`}>
                      {logoutAllMsg.text}
                    </p>
                  )}
                </div>

                <div className="p-4 space-y-3">
                  <div className="flex items-center justify-between gap-2">
                    <div className="min-w-0">
                      <div className="flex items-center gap-2 flex-wrap">
                        <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                          {getTranslation(language, 'settings.twoFactor')}
                        </p>
                        <span className={`text-[10px] px-2 py-0.5 rounded font-medium border ${
                          isLight ? 'bg-slate-100 border-slate-200 text-slate-600' : 'bg-white/[0.05] border-white/[0.08] text-zinc-300'
                        }`}>
                          Google Authenticator
                        </span>
                      </div>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {pickLang(language, {
                          vi: 'Bảo mật tài khoản bằng mã xác thực 6 số (RFC 6238 TOTP)',
                          en: 'Protect your account with 6-digit verification codes (RFC 6238 TOTP)',
                          ja: '6桁の確認コード (RFC 6238 TOTP) でアカウントを保護します',
                          zh: '使用 6 位动态验证码（RFC 6238 TOTP）保护您的账号安全',
                          ko: '6자리 인증 코드(RFC 6238 TOTP)로 계정을 보호합니다',
                        })}
                      </p>
                    </div>
                    <div className="flex items-center gap-2 flex-shrink-0">
                      {twoFactorEnabled ? (
                        <>
                          <span className="text-xs text-emerald-400 font-medium flex items-center gap-1">
                            <CheckCircle2 className="w-3.5 h-3.5" />
                            {getTranslation(language, 'settings.activated')}
                          </span>
                          <button
                            type="button"
                            onClick={() => setShowDisable2FaConfirmModal(true)}
                            className="px-2.5 py-1.5 rounded-lg bg-red-500/10 hover:bg-red-500/20 text-red-400 text-xs font-medium transition-colors cursor-pointer border border-red-500/20"
                          >
                            {pickLang(language, { vi: 'Tắt 2FA', en: 'Disable 2FA', ja: '2FA を無効化', zh: '关闭 2FA', ko: '2FA 비활성화' })}
                          </button>
                        </>
                      ) : (
                        <button
                          type="button"
                          onClick={handleOpen2FaSetup}
                          className="px-3.5 py-1.5 rounded-lg text-xs font-semibold transition-opacity cursor-pointer hover:opacity-90 flex items-center gap-1.5"
                          style={{
                            backgroundColor: accentColor,
                            color: getContrastTextColor(accentColor),
                          }}
                        >
                          <ShieldCheck className="w-3.5 h-3.5" />
                          <span>{pickLang(language, { vi: 'Kích hoạt 2FA', en: 'Enable 2FA', ja: '2FA を有効化', zh: '启用 2FA', ko: '2FA 활성화' })}</span>
                        </button>
                      )}
                    </div>
                  </div>

                  {twoFactorEnabled && (
                    <div className={`pt-3 border-t ${dividerCls} space-y-2`}>
                      <span className={`text-[11px] font-medium block ${isLight ? 'text-slate-600' : 'text-zinc-300'}`}>
                        {pickLang(language, {
                          vi: 'Áp dụng xác thực 2FA khi:',
                          en: 'Require 2FA verification on:',
                          ja: '2FA 認証を要求するタイミング:',
                          zh: '要求 2FA 验证的场景：',
                          ko: '2FA 인증 요구 시점:',
                        })}
                      </span>
                      <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                        {([
                          {
                            id: 'both' as const,
                            title: pickLang(language, { vi: 'Cả hai (Khuyên dùng)', en: 'Both (Recommended)', ja: '両方（推奨）', zh: '两者均需（推荐）', ko: '모두 (권장)' }),
                            desc: pickLang(language, { vi: 'Đăng nhập & Đặt lại mật khẩu', en: 'Sign in & Password reset', ja: 'ログインとパスワードリセット', zh: '登录和重置密码', ko: '로그인 및 비밀번호 재설정' }),
                          },
                          {
                            id: 'login' as const,
                            title: pickLang(language, { vi: 'Chỉ khi đăng nhập', en: 'Sign in only', ja: 'ログイン時のみ', zh: '仅登录时', ko: '로그인 시에만' }),
                            desc: pickLang(language, { vi: 'Reset pass dùng mã Email', en: 'Use Email code for reset', ja: 'リセット時はメールコードを使用', zh: '重置密码使用邮箱验证码', ko: '재설정 시 이메일 코드 사용' }),
                          },
                          {
                            id: 'reset_password' as const,
                            title: pickLang(language, { vi: 'Chỉ khi đặt lại mật khẩu', en: 'Password reset only', ja: 'パスワードリセット時のみ', zh: '仅重置密码时', ko: '비밀번호 재설정 시에만' }),
                            desc: pickLang(language, { vi: 'Đăng nhập bằng pass thường', en: 'Sign in with password only', ja: '通常はパスワードのみでログイン', zh: '平时仅使用密码登录', ko: '일반 로그인 시 비밀번호만 사용' }),
                          },
                        ]).map(item => {
                          const isSelected = twoFactorScope === item.id;
                          return (
                            <button
                              key={item.id}
                              type="button"
                              onClick={() => handleUpdate2FaScope(item.id)}
                              className={`p-3 rounded-lg border text-left transition-colors cursor-pointer flex flex-col justify-between ${
                                isSelected
                                  ? isLight
                                    ? 'bg-slate-100 border-slate-400 text-slate-900'
                                    : 'bg-white/[0.08] border-white/25 text-white'
                                  : isLight
                                  ? 'bg-slate-50 border-slate-200 text-slate-600 hover:bg-slate-100'
                                  : 'bg-white/[0.02] border-white/[0.06] text-zinc-400 hover:text-zinc-200 hover:bg-white/[0.05]'
                              }`}
                            >
                              <div className="flex items-center justify-between gap-1 mb-1">
                                <span className="text-xs font-semibold">{item.title}</span>
                                {isSelected && <CheckCircle2 className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />}
                              </div>
                              <p className={`text-[11px] leading-tight ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                                {item.desc}
                              </p>
                            </button>
                          );
                        })}
                      </div>
                    </div>
                  )}
                </div>

                <div className="p-4 flex items-center justify-between gap-4">
                  <div>
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'settings.signedInDevices')}
                    </p>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'settings.signedInDeviceCount')}
                    </p>
                  </div>
                  <span className={`text-xs font-medium flex items-center gap-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                    <span className="w-2 h-2 rounded-full" style={{ backgroundColor: accentColor }} />
                    {getTranslation(language, 'settings.currentDevice')}
                  </span>
                </div>
              </div>
            </div>
          </section>

          {/* ─── SECTION 3: ACCOUNT STATUS ─── */}
          <section
            ref={(el) => {
              sectionRefs.current.account_status = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>{getTranslation(language, 'settings.navAccountStatus')}</h2>
              <p className={subtextCls}>{getTranslation(language, 'settings.statusDescription')}</p>
            </div>

            <div className={`${subCardCls} p-3.5 text-xs flex items-start gap-3 ${isLight ? 'text-slate-600' : 'text-zinc-300'}`}>
              <Info className="w-4 h-4 flex-shrink-0 mt-0.5" style={{ color: accentColor }} />
              <p className="leading-relaxed">{getTranslation(language, 'settings.ageNotice')}</p>
            </div>

            <div className={`${cardCls} divide-y ${dividerCls}`}>
              <div className="p-4 flex items-center justify-between gap-4">
                <div className="flex items-center gap-3 min-w-0">
                  <div className={`w-8 h-8 rounded-full flex items-center justify-center shrink-0 ${
                    isLight ? 'bg-slate-100 text-slate-600' : 'bg-white/[0.06] text-zinc-300'
                  }`}>
                    <UserIcon className="w-4 h-4" />
                  </div>
                  <div>
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'settings.ageGroup')}
                    </p>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'settings.ageDescription')}
                    </p>
                  </div>
                </div>
                <span className={`text-xs font-medium shrink-0 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                  {getTranslation(language, 'settings.adult')}
                </span>
              </div>

              <div className="p-4 flex items-center justify-between gap-4">
                <div className="flex items-center gap-3 min-w-0">
                  <div className="w-8 h-8 rounded-full bg-emerald-500/15 text-emerald-400 flex items-center justify-center shrink-0">
                    <CheckCircle2 className="w-4 h-4" />
                  </div>
                  <div>
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'settings.accountStatus')}
                    </p>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'settings.accountStatusDescription')}
                    </p>
                  </div>
                </div>
                <span className="text-xs font-medium text-emerald-400 shrink-0">
                  {getTranslation(language, 'settings.healthy')}
                </span>
              </div>

              <div className="p-4 flex items-center justify-between gap-4">
                <div className="flex items-center gap-3 min-w-0">
                  <div className={`w-8 h-8 rounded-full flex items-center justify-center shrink-0 ${
                    isLight ? 'bg-slate-100 text-slate-700' : 'bg-white/[0.06] text-zinc-300'
                  }`}>
                    <Database className="w-4 h-4" />
                  </div>
                  <div>
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'settings.sqliteTitle')}
                    </p>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'settings.sqliteDescription')}
                    </p>
                  </div>
                </div>
                <span className="text-xs font-medium shrink-0" style={{ color: accentColor }}>
                  {getTranslation(language, 'settings.active')}
                </span>
              </div>
            </div>

            {/* Account Management: Pause & Delete Account */}
            {currentUser && (
              <div className="space-y-2.5 pt-2">
                <h3 className={`text-xs font-semibold uppercase tracking-wider ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {pickLang(language, { vi: 'Quản lý tài khoản', en: 'Account Management', ja: 'アカウント管理', zh: '账号管理', ko: '계정 관리' })}
                </h3>
                <div className={`${cardCls} divide-y ${dividerCls}`}>
                  <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {pickLang(language, { vi: 'Tạm dừng tài khoản', en: 'Pause Account', ja: 'アカウントを一時停止', zh: '停用账号', ko: '계정 일시중지' })}
                      </p>
                      <p className={`text-xs mt-0.5 leading-relaxed ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {pickLang(language, {
                          vi: 'Tạm ẩn và đăng xuất tài khoản khỏi thiết bị này. Toàn bộ album, lịch sử và máy chủ được giữ nguyên; đăng nhập lại bất cứ lúc nào để mở lại.',
                          en: 'Temporarily pause and sign out on this device. Your albums, history, and servers stay intact; sign back in anytime to reactivate.',
                          ja: 'このデバイスから一時的にサインアウトします。アルバム、履歴、サーバーはすべて保持され、いつでも再ログインして再開できます。',
                          zh: '在此设备上临时停用并退出登录。您的专辑、历史记录和服务器都将保留，随时重新登录即可恢复。',
                          ko: '이 기기에서 일시적으로 로그아웃합니다. 앨범, 기록 및 서버는 그대로 유지되며 언제든 다시 로그인해 복구할 수 있습니다.',
                        })}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => openAccountActionModal('pause')}
                      className={`${btnSecondaryCls} shrink-0 self-start sm:self-center`}
                    >
                      {pickLang(language, { vi: 'Tạm dừng', en: 'Pause', ja: '一時停止', zh: '停用', ko: '일시중지' })}
                    </button>
                  </div>

                  <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-rose-700' : 'text-rose-400'}`}>
                        {pickLang(language, { vi: 'Xóa tài khoản vĩnh viễn', en: 'Delete Account', ja: 'アカウントを完全に削除', zh: '永久删除账号', ko: '계정 영구 삭제' })}
                      </p>
                      <p className={`text-xs mt-0.5 leading-relaxed ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {pickLang(language, {
                          vi: 'Xóa vĩnh viễn hồ sơ, album, danh sách yêu thích, lịch sử nghe và dữ liệu đồng bộ. Không thể hoàn tác.',
                          en: 'Permanently delete your profile, albums, favorites, listening history, and synced cloud data. This cannot be undone.',
                          ja: 'プロフィール、アルバム、お気に入り、再生履歴、同期データを完全に削除します。この操作は取り消せません。',
                          zh: '永久删除您的个人资料、专辑、收藏、收听历史和云同步数据。此操作不可撤销。',
                          ko: '프로필, 앨범, 즐겨찾기, 청취 기록 및 클라우드 동기화 데이터를 영구적으로 삭제합니다. 되돌릴 수 없습니다.',
                        })}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => openAccountActionModal('delete')}
                      className={`px-3 py-1.5 rounded-lg text-xs font-medium border transition-colors cursor-pointer shrink-0 self-start sm:self-center inline-flex items-center gap-1.5 ${
                        isLight
                          ? 'bg-rose-50 hover:bg-rose-100 border-rose-200 text-rose-700'
                          : 'bg-rose-500/10 hover:bg-rose-500/20 border-rose-500/25 text-rose-400'
                      }`}
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                      <span>{pickLang(language, { vi: 'Xóa tài khoản', en: 'Delete Account', ja: 'アカウント削除', zh: '删除账号', ko: '계정 삭제' })}</span>
                    </button>
                  </div>
                </div>
              </div>
            )}
          </section>

          {/* ─── SECTION 4: PLAYBACK & MUSIC AUDIO (NO SPY JAM VOICE/VIDEO) ─── */}
          <section
            ref={(el) => {
              sectionRefs.current.playback = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>
                {pickLang(language, { vi: 'Phát nhạc & Âm thanh', en: 'Playback & Audio', ja: '再生とオーディオ', zh: '播放与音频', ko: '재생 및 오디오' })}
              </h2>
              <p className={subtextCls}>
                {pickLang(language, {
                  vi: 'Điều chỉnh âm lượng phát nhạc chính, chuyển bài mượt (Crossfade) và phát nền.',
                  en: 'Configure master music volume, smooth crossfade transitions, and background playback.',
                  ja: 'マスター音量、クロスフェード、バックグラウンド再生を設定します。',
                  zh: '调节主音量、无缝淡入淡出过渡及后台播放设置。',
                  ko: '마스터 음량, 크로스페이드 전환 및 백그라운드 재생을 설정합니다.',
                })}
              </p>
            </div>

            <div className={`${cardCls} divide-y ${dividerCls}`}>
              {/* Master Music Volume Slider */}
              {onVolumeChange !== undefined && (
                <div className="p-4 space-y-2.5">
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <Volume2 className="w-4 h-4 text-zinc-400" />
                      <span className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {pickLang(language, {
                          vi: 'Âm lượng phát nhạc chính (Master)',
                          en: 'Master Playback Volume',
                          ja: 'マスター再生音量',
                          zh: '主播放音量',
                          ko: '마스터 재생 음량',
                        })}
                      </span>
                    </div>
                    <div className="flex items-center gap-1.5">
                      <span className={`text-xs font-mono tabular-nums font-semibold px-2 py-0.5 rounded border ${
                        isLight ? 'bg-slate-50 border-slate-200 text-slate-800' : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                      }`}>
                        {Math.round((volume ?? 0.8) * 100)}%
                      </span>
                      <button
                        type="button"
                        onClick={() => onVolumeChange(0.8)}
                        title={getTranslation(language, 'settings.resetVolume')}
                        className={`p-1 rounded-md border transition-colors cursor-pointer ${
                          isLight ? 'bg-white hover:bg-slate-100 border-slate-200 text-slate-600' : 'bg-white/[0.04] hover:bg-white/[0.09] border-white/[0.08] text-zinc-400 hover:text-white'
                        }`}
                      >
                        <RotateCcw className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  </div>
                  <input
                    type="range"
                    min="0"
                    max="1"
                    step="0.005"
                    value={volume ?? 0.8}
                    onChange={(e) => onVolumeChange(parseFloat(e.target.value))}
                    style={{ accentColor }}
                    className={`w-full h-1.5 rounded-lg appearance-none cursor-pointer ${isLight ? 'bg-slate-200' : 'bg-white/10'}`}
                  />
                  <p className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                    {pickLang(language, {
                      vi: '0% – 100% · Đồng bộ trực tiếp với thanh phát nhạc',
                      en: '0% – 100% · Synced directly with PlayerBar',
                      ja: '0% – 100% · 再生バーとリアルタイム同期',
                      zh: '0% – 100% · 与播放栏实时同步',
                      ko: '0% – 100% · 플레이어 바와 실시간 동기화',
                    })}
                  </p>
                </div>
              )}

              {/* Spotify-style Crossfade Songs */}
              <div className="p-4 space-y-3">
                <div className="flex items-start justify-between gap-3">
                  <div>
                    <div className="flex items-center gap-2">
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {getTranslation(language, 'settings.crossfade')}
                      </p>
                      <span className={`text-[11px] font-mono tabular-nums px-2 py-0.5 rounded border ${
                        isLight ? 'bg-slate-100 border-slate-200 text-slate-800' : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                      }`}>
                        {currentCrossfade > 0 ? `${currentCrossfade}s` : getTranslation(language, 'settings.crossfadeOff')}
                      </span>
                    </div>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'settings.crossfadeDesc')}
                    </p>
                  </div>
                </div>

                <div className={`grid grid-cols-5 gap-1 p-1 rounded-lg border ${
                  isLight ? 'bg-slate-100 border-slate-200' : 'bg-white/[0.04] border-white/[0.06]'
                }`}>
                  {[
                    { sec: 0, label: getTranslation(language, 'settings.crossfadeOff') },
                    { sec: 3, label: '3s' },
                    { sec: 5, label: '5s' },
                    { sec: 8, label: '8s' },
                    { sec: 12, label: '12s' },
                  ].map(opt => (
                    <button
                      key={opt.sec}
                      type="button"
                      onClick={() => handleUpdateCrossfade(opt.sec)}
                      className={`py-1.5 rounded-md text-xs font-medium tabular-nums transition-colors cursor-pointer ${
                        currentCrossfade === opt.sec
                          ? isLight
                            ? 'bg-slate-900 text-white shadow-xs'
                            : 'bg-white text-black shadow-xs'
                          : isLight
                          ? 'text-slate-600 hover:text-slate-900'
                          : 'text-zinc-400 hover:text-zinc-200'
                      }`}
                    >
                      {opt.label}
                    </button>
                  ))}
                </div>

                <div className="flex items-center gap-3 pt-1">
                  <span className="text-[11px] font-mono tabular-nums text-zinc-500 w-8">0s</span>
                  <input
                    type="range"
                    min="0"
                    max="12"
                    step="1"
                    value={currentCrossfade}
                    onChange={(e) => handleUpdateCrossfade(parseInt(e.target.value, 10))}
                    style={{ accentColor }}
                    className={`flex-1 h-1.5 rounded-lg appearance-none cursor-pointer ${isLight ? 'bg-slate-200' : 'bg-white/10'}`}
                  />
                  <span className="text-[11px] font-mono tabular-nums text-zinc-500 w-8 text-right">12s</span>
                </div>
              </div>

              {/* Background Play Toggle (when available) */}
              {onToggleBackgroundPlay && (
                <div className="p-4 flex items-center justify-between gap-4">
                  <div className="min-w-0">
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {pickLang(language, {
                        vi: 'Phát nhạc nền khi tắt màn hình',
                        en: 'Background Audio Playback',
                        ja: 'バックグラウンド音声再生',
                        zh: '锁屏后台播放音频',
                        ko: '백그라운드 오디오 재생',
                      })}
                    </p>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {isBackgroundPlayEnabled
                        ? pickLang(language, {
                            vi: 'Giữ nhạc phát & tự chuyển bài khi thu gọn hoặc khóa màn hình',
                            en: 'Keep music playing when minimized or locked',
                            ja: '最小化や画面ロック中も音楽を継続・自動再生',
                            zh: '最小化或锁屏时保持播放并自动切歌',
                            ko: '최소화 또는 화면 잠금 중에도 음악 재생 및 다음 곡 자동 전환',
                          })
                        : pickLang(language, {
                            vi: 'Trình duyệt có thể tạm dừng nhạc khi khóa màn hình',
                            en: 'Browser may pause playback when locked',
                            ja: '画面ロック時にブラウザが再生を一時停止する場合があります',
                            zh: '锁屏时浏览器可能会暂停播放',
                            ko: '화면 잠금 시 브라우저가 재생을 일시중지할 수 있습니다',
                          })}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={onToggleBackgroundPlay}
                    className={`relative inline-flex h-6 w-11 items-center rounded-full transition-colors cursor-pointer shrink-0 ${
                      isBackgroundPlayEnabled ? 'bg-emerald-500' : 'bg-zinc-700'
                    }`}
                  >
                    <span
                      className={`inline-block h-4 w-4 transform rounded-full bg-white transition-transform ${
                        isBackgroundPlayEnabled ? 'translate-x-6' : 'translate-x-1'
                      }`}
                    />
                  </button>
                </div>
              )}
            </div>
          </section>

          {/* ─── SECTION 5: DOWNLOADS & STORAGE ─── */}
          {!isStandaloneWebMode && (
            <section
              ref={(el) => {
                sectionRefs.current.download_storage = el;
              }}
              className="space-y-4 scroll-mt-6"
            >
              <div>
                <h2 className={headingCls}>{getTranslation(language, 'settings.navDownloads')}</h2>
                <p className={subtextCls}>{getTranslation(language, 'settings.downloadsDescription')}</p>
              </div>

              <div className={`${cardCls} p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3`}>
                <div className="flex items-center gap-3 min-w-0">
                  <div
                    className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0"
                    style={{ backgroundColor: `${accentColor}18`, color: accentColor }}
                  >
                    <FolderDown className="w-4 h-4" />
                  </div>
                  <div className="min-w-0">
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'download.folderSetting')}
                    </p>
                    <p className={`text-xs font-mono truncate mt-0.5 ${isLight ? 'text-slate-600' : 'text-zinc-300'}`} title={downloadFolder}>
                      {downloadFolder || 'C:\\Users\\...\\Music\\Spytify'}
                    </p>
                    <p className={`text-[11px] mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                      {getTranslation(language, 'download.folderSettingDesc')}
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-2 flex-shrink-0 self-start sm:self-auto">
                  {onChangeDownloadFolder && (
                    <button
                      type="button"
                      onClick={onChangeDownloadFolder}
                      className={`${btnSecondaryCls} flex items-center gap-1.5`}
                    >
                      <Folder className="w-3.5 h-3.5 text-zinc-400" />
                      <span>{getTranslation(language, 'download.changeFolder')}</span>
                    </button>
                  )}
                  {onOpenDownloadFolder && (
                    <button
                      type="button"
                      onClick={onOpenDownloadFolder}
                      className="px-3 py-1.5 rounded-lg text-xs font-medium transition-opacity hover:opacity-90 cursor-pointer flex items-center gap-1.5"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                    >
                      <FolderOpen className="w-3.5 h-3.5" />
                      <span>{getTranslation(language, 'download.openFolder')}</span>
                    </button>
                  )}
                </div>
              </div>

              {renderClearCacheSection('card')}
            </section>
          )}

          {/* ─── SECTION 6: CLOUD SYNC & BACKUP ─── */}
          <section
            ref={(el) => {
              sectionRefs.current.cloud_sync = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>{getTranslation(language, 'settings.navCloud')}</h2>
              <p className={subtextCls}>{getTranslation(language, 'settings.cloudDescription')}</p>
            </div>

            <div className={`${cardCls} p-4 space-y-4`}>
              <div className="flex items-center justify-between gap-2">
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <Cloud className="w-4 h-4 text-zinc-400 shrink-0" />
                    <span className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'settings.cloudSyncLabel')}
                    </span>
                  </div>
                  <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {getTranslation(language, 'settings.cloudSyncDescription')}
                  </p>
                </div>
                <span className={`text-[11px] px-2.5 py-0.5 rounded-full font-medium border shrink-0 ${
                  isSupabaseConfigured()
                    ? 'bg-emerald-500/10 border-emerald-500/25 text-emerald-400'
                    : isLight
                    ? 'bg-slate-100 text-slate-500 border-slate-200'
                    : 'bg-white/[0.04] text-zinc-400 border-white/[0.08]'
                }`}>
                  {isSupabaseConfigured()
                    ? getTranslation(language, 'settings.cloudReady')
                    : getTranslation(language, 'settings.cloudDisconnected')}
                </span>
              </div>

              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  onClick={handleTriggerCloudSync}
                  disabled={isCloudSyncing}
                  className="h-9 px-4 rounded-lg font-semibold text-xs flex items-center gap-2 cursor-pointer transition-opacity hover:opacity-90 disabled:opacity-50"
                  style={{
                    backgroundColor: accentColor,
                    color: getContrastTextColor(accentColor),
                  }}
                >
                  <CloudLightning className={`w-3.5 h-3.5 ${isCloudSyncing ? 'animate-spin' : ''}`} />
                  <span>
                    {isCloudSyncing
                      ? getTranslation(language, 'settings.syncing')
                      : getTranslation(language, 'settings.syncNow')}
                  </span>
                </button>

                <button
                  type="button"
                  onClick={() => setShowSupabaseSettings(p => !p)}
                  className={`h-9 ${btnSecondaryCls} flex items-center gap-1.5`}
                >
                  <Key className="w-3.5 h-3.5 text-zinc-400" />
                  <span>{getTranslation(language, 'settings.customSupabase')}</span>
                  {showSupabaseSettings ? <ChevronUp className="w-3.5 h-3.5" /> : <ChevronDown className="w-3.5 h-3.5" />}
                </button>
              </div>

              {cloudStatusMsg && (
                <div className="p-2.5 rounded-lg bg-emerald-500/10 border border-emerald-500/25 text-emerald-400 text-xs">
                  {cloudStatusMsg}
                </div>
              )}

              {showSupabaseSettings && (
                <div className={`p-3.5 ${subCardCls} space-y-3`}>
                  <div className={`flex items-center justify-between border-b pb-2 ${dividerCls}`}>
                    <span className={`text-xs font-semibold flex items-center gap-1.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      <Zap className="w-3.5 h-3.5" style={{ color: accentColor }} />
                      {getTranslation(language, 'settings.selfHostedSupabase')}
                    </span>
                    <button
                      type="button"
                      onClick={handleCopySql}
                      className={`px-2.5 py-1 rounded-md border text-[11px] font-medium flex items-center gap-1 cursor-pointer transition-colors ${
                        isLight ? 'bg-white border-slate-200 text-slate-700 hover:bg-slate-100' : 'bg-white/[0.05] hover:bg-white/[0.1] border-white/[0.08] text-zinc-300'
                      }`}
                    >
                      {copiedSql ? <CheckCheck className="w-3 h-3 text-emerald-400" /> : <Copy className="w-3 h-3" />}
                      <span>
                        {copiedSql
                          ? getTranslation(language, 'settings.copiedSql')
                          : getTranslation(language, 'settings.copySql')}
                      </span>
                    </button>
                  </div>

                  <form onSubmit={handleSaveSupabase} className="space-y-3">
                    <div>
                      <label className={`text-[11px] font-medium block mb-1 ${isLight ? 'text-slate-600' : 'text-zinc-400'}`}>
                        Supabase Project URL
                      </label>
                      <input
                        type="text"
                        placeholder={
                          supabaseConfig.isCustom
                            ? 'https://your-project.supabase.co'
                            : getTranslation(language, 'settings.defaultProjectPlaceholder')
                        }
                        value={supabaseConfig.url}
                        onChange={(e) => setSupabaseConfig(prev => ({ ...prev, url: e.target.value }))}
                        className={`w-full py-2 px-3 rounded-lg border text-xs outline-none font-mono ${
                          isLight
                            ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                            : 'bg-[#0b0b0f] border-white/[0.08] text-white focus:border-white/25'
                        }`}
                      />
                    </div>

                    <div>
                      <label className={`text-[11px] font-medium block mb-1 ${isLight ? 'text-slate-600' : 'text-zinc-400'}`}>
                        Supabase Anon Public API Key
                      </label>
                      <input
                        type="password"
                        placeholder={
                          supabaseConfig.isCustom
                            ? 'sb_publishable_...'
                            : getTranslation(language, 'settings.defaultKeyPlaceholder')
                        }
                        value={supabaseConfig.anonKey}
                        onChange={(e) => setSupabaseConfig(prev => ({ ...prev, anonKey: e.target.value }))}
                        className={`w-full py-2 px-3 rounded-lg border text-xs outline-none font-mono ${
                          isLight
                            ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                            : 'bg-[#0b0b0f] border-white/[0.08] text-white focus:border-white/25'
                        }`}
                      />
                    </div>

                    <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
                      <button
                        type="button"
                        onClick={handleTestConnection}
                        disabled={isTestingConnection}
                        className={`${btnSecondaryCls} flex items-center gap-1.5 disabled:opacity-50`}
                      >
                        <RefreshCw className={`w-3 h-3 ${isTestingConnection ? 'animate-spin' : ''}`} />
                        <span>
                          {isTestingConnection
                            ? getTranslation(language, 'settings.testing')
                            : getTranslation(language, 'settings.testConnection')}
                        </span>
                      </button>

                      <button
                        type="submit"
                        className={`py-1.5 px-4 rounded-lg font-semibold text-xs transition-colors cursor-pointer ${
                          isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-black'
                        }`}
                      >
                        {getTranslation(language, 'settings.saveConfig')}
                      </button>
                    </div>
                  </form>
                </div>
              )}
            </div>

            {/* Cross-Device Backup */}
            <div className={`${cardCls} p-4 space-y-3`}>
              <div>
                <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  {getTranslation(language, 'profile.backupTitle')}
                </p>
                <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {getTranslation(language, 'profile.backupDesc')}
                </p>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <button
                  type="button"
                  onClick={handleExportBackup}
                  className={`p-3 ${subCardCls} hover:border-white/20 flex items-center gap-3 transition-colors cursor-pointer`}
                >
                  <div
                    className="w-8 h-8 rounded-lg flex items-center justify-center flex-shrink-0"
                    style={{ backgroundColor: `${accentColor}18`, color: accentColor }}
                  >
                    <Download className="w-4 h-4" />
                  </div>
                  <div className="text-left min-w-0">
                    <p className={`text-xs font-semibold truncate ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'profile.exportBackup')}
                    </p>
                    <p className={`text-[11px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'settings.exportBackupHint')}
                    </p>
                  </div>
                </button>

                <button
                  type="button"
                  onClick={handleNativeImportBackup}
                  className={`p-3 ${subCardCls} hover:border-white/20 flex items-center gap-3 transition-colors cursor-pointer`}
                >
                  <div
                    className="w-8 h-8 rounded-lg flex items-center justify-center flex-shrink-0"
                    style={{ backgroundColor: `${accentColor}18`, color: accentColor }}
                  >
                    <HardDriveDownload className="w-4 h-4" />
                  </div>
                  <div className="text-left min-w-0">
                    <p className={`text-xs font-semibold truncate ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'profile.importBackup')}
                    </p>
                    <p className={`text-[11px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {getTranslation(language, 'settings.importBackupHint')}
                    </p>
                  </div>
                </button>
              </div>
            </div>
          </section>

          {/* ─── SECTION 7: SYSTEM & UPDATES ─── */}
          <section
            ref={(el) => {
              sectionRefs.current.system = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>{getTranslation(language, 'settings.navSystem')}</h2>
              <p className={subtextCls}>{getTranslation(language, 'settings.systemDescription')}</p>
            </div>

            <div className={`${cardCls} divide-y ${dividerCls}`}>
              {isWebShim ? (
                <div className="p-4 flex items-center justify-between gap-3">
                  <div className="flex items-center gap-3 min-w-0">
                    <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 bg-emerald-500/15 text-emerald-400">
                      <CloudLightning className="w-4 h-4" />
                    </div>
                    <div>
                      <div className="flex items-center gap-2 flex-wrap">
                        <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                          {pickLang(language, {
                            vi: 'Phiên bản Web PWA',
                            en: 'Web PWA Version',
                            ja: 'Web PWA バージョン',
                            zh: 'Web PWA 版本',
                            ko: '웹 PWA 버전',
                          })}
                        </p>
                        <span className="text-[11px] px-2 py-0.5 rounded bg-emerald-500/10 text-emerald-400 border border-emerald-500/25">
                          {pickLang(language, {
                            vi: 'Tự động đồng bộ GitHub',
                            en: 'Auto-synced',
                            ja: '自動同期',
                            zh: '自动同步',
                            ko: '자동 동기화',
                          })}
                        </span>
                      </div>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {pickLang(language, {
                          vi: 'Bản Web luôn cập nhật trực tiếp từ GitHub Cloud.',
                          en: 'Web app updates automatically from GitHub Cloud.',
                          ja: 'Web 版は GitHub Cloud から直接自動更新されます。',
                          zh: 'Web 版直接从 GitHub Cloud 自动更新。',
                          ko: '웹 버전은 GitHub Cloud에서 직접 자동 업데이트됩니다.',
                        })}
                      </p>
                    </div>
                  </div>
                </div>
              ) : (
                <>
                  {/* Launch on Windows startup */}
                  <div className="p-4 flex items-center justify-between gap-4">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {getTranslation(language, 'settings.launchWithWindows')}
                      </p>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {launchOnStartup
                          ? getTranslation(language, 'settings.launchEnabled')
                          : getTranslation(language, 'settings.launchDisabled')}
                      </p>
                      {launchStartupMsg && (
                        <p className="text-[11px] text-emerald-400 mt-1">{launchStartupMsg}</p>
                      )}
                    </div>
                    <button
                      type="button"
                      disabled={isTogglingStartup}
                      onClick={() => handleToggleLaunchOnStartup(!launchOnStartup)}
                      className={`relative inline-flex h-6 w-11 items-center rounded-full transition-colors cursor-pointer disabled:opacity-50 shrink-0 ${
                        launchOnStartup ? 'bg-emerald-500' : 'bg-zinc-700'
                      }`}
                    >
                      <span
                        className={`inline-block h-4 w-4 transform rounded-full bg-white transition-transform ${
                          launchOnStartup ? 'translate-x-6' : 'translate-x-1'
                        }`}
                      />
                    </button>
                  </div>

                  {/* Close to tray */}
                  <div className="p-4 flex items-center justify-between gap-4">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {getTranslation(language, 'settings.trayTitle')}
                      </p>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {closeToTray
                          ? getTranslation(language, 'settings.trayEnabled')
                          : getTranslation(language, 'settings.trayDisabled')}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => handleToggleCloseToTray(!closeToTray)}
                      className={`relative inline-flex h-6 w-11 items-center rounded-full transition-colors cursor-pointer shrink-0 ${
                        closeToTray ? 'bg-emerald-500' : 'bg-zinc-700'
                      }`}
                    >
                      <span
                        className={`inline-block h-4 w-4 transform rounded-full bg-white transition-transform ${
                          closeToTray ? 'translate-x-6' : 'translate-x-1'
                        }`}
                      />
                    </button>
                  </div>

                  {/* Discord Rich Presence (Desktop IPC) */}
                  <div className="p-4 space-y-2.5">
                    <div className="flex items-center justify-between gap-4">
                      <div className="min-w-0">
                        <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                          Discord Rich Presence
                        </p>
                        <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                          {pickLang(language, {
                            vi: 'Hiển thị bài hát đang phát trên hồ sơ Discord Desktop của bạn.',
                            en: 'Show your currently playing track on your Discord Desktop profile.',
                            ja: '再生中の曲を Discord デスクトップのプロフィールに表示します。',
                            zh: '在你的 Discord 桌面端个人资料中显示当前播放曲目。',
                            ko: 'Discord 데스크톱 프로필에 현재 재생 중인 곡을 표시합니다.',
                          })}
                        </p>
                      </div>
                      <button
                        type="button"
                        onClick={() => handleToggleDiscordRpc(!discordRpcEnabled)}
                        className={`relative inline-flex h-6 w-11 items-center rounded-full transition-colors cursor-pointer shrink-0 ${
                          discordRpcEnabled ? 'bg-emerald-500' : 'bg-zinc-700'
                        }`}
                      >
                        <span
                          className={`inline-block h-4 w-4 transform rounded-full bg-white transition-transform ${
                            discordRpcEnabled ? 'translate-x-6' : 'translate-x-1'
                          }`}
                        />
                      </button>
                    </div>
                    {discordRpcEnabled && (
                      <div className={`flex items-center justify-between gap-2 px-2.5 py-2 rounded-lg border text-[11px] ${
                        isLight ? 'bg-slate-50 border-slate-200 text-slate-700' : 'bg-black/25 border-white/10 text-zinc-300'
                      }`}>
                        <div className="flex items-center gap-2 min-w-0">
                          <span
                            className={`w-2 h-2 rounded-full shrink-0 ${
                              discordRpcStatus.state === 'connected'
                                ? 'bg-emerald-400'
                                : discordRpcStatus.state === 'error'
                                ? 'bg-rose-400'
                                : 'bg-zinc-500'
                            }`}
                          />
                          <span className="truncate">
                            {discordRpcStatus.state === 'connected'
                              ? pickLang(language, {
                                  vi: 'Đã kết nối Discord Desktop',
                                  en: 'Connected to Discord Desktop',
                                  ja: 'Discord デスクトップに接続済み',
                                  zh: '已连接到 Discord 桌面端',
                                  ko: 'Discord 데스크톱에 연결됨',
                                })
                              : discordRpcStatus.state === 'error'
                              ? pickLang(language, {
                                  vi: 'Không kết nối được Discord Desktop',
                                  en: 'Discord Desktop unavailable',
                                  ja: 'Discord デスクトップ未接続',
                                  zh: '未连接到 Discord 桌面端',
                                  ko: 'Discord 데스크톱 연결 실패',
                                })
                              : discordRpcStatus.state === 'web'
                              ? pickLang(language, {
                                  vi: 'Chỉ hỗ trợ trên ứng dụng Spytify Desktop',
                                  en: 'Only available in Spytify Desktop app',
                                  ja: 'Spytify デスクトップ版のみ対応',
                                  zh: '仅支持 Spytify 桌面端应用',
                                  ko: 'Spytify 데스크톱 앱에서만 지원됩니다',
                                })
                              : pickLang(language, {
                                  vi: 'Đang chờ phát nhạc để hiển thị trên Discord',
                                  en: 'Waiting for playback to display on Discord',
                                  ja: '再生開始後に Discord に表示されます',
                                  zh: '等待播放音乐后显示在 Discord 中',
                                  ko: '음악을 재생하면 Discord에 표시됩니다',
                                })}
                          </span>
                        </div>
                        <button
                          type="button"
                          disabled={isTestingDiscordRpc}
                          onClick={async () => {
                            setIsTestingDiscordRpc(true);
                            try {
                              await testDiscordRpcConnection();
                            } finally {
                              setIsTestingDiscordRpc(false);
                            }
                          }}
                          className={`px-2 py-1 rounded text-[11px] font-medium shrink-0 cursor-pointer disabled:opacity-50 ${
                            isLight
                              ? 'bg-white border border-slate-200 text-slate-700 hover:bg-slate-100'
                              : 'bg-white/10 text-zinc-200 hover:bg-white/15'
                          }`}
                        >
                          {isTestingDiscordRpc
                            ? '...'
                            : pickLang(language, {
                                vi: 'Kiểm tra',
                                en: 'Test',
                                ja: 'テスト',
                                zh: '测试',
                                ko: '테스트',
                              })}
                        </button>
                      </div>
                    )}
                  </div>

                  {/* 3-Tier Performance Mode Selector */}
                  <div className="p-4 space-y-2.5">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {pickLang(language, {
                          vi: 'Hiệu năng ứng dụng',
                          en: 'App Performance Mode',
                          ja: 'アプリパフォーマンス',
                          zh: '应用性能模式',
                          ko: '앱 성능 모드',
                        })}
                      </p>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {pickLang(language, {
                          vi: 'Chọn mức độ mượt giao diện, tiết kiệm RAM và tắt kính mờ phù hợp với máy.',
                          en: 'Balance UI smoothness, RAM usage, and glass blur effects for your device.',
                          ja: '描画の滑らかさ・RAM節約・すりガラス効果のバランスを選択します。',
                          zh: '根据设备性能平衡界面流畅度、内存占用与毛玻璃效果。',
                          ko: '기기에 맞게 화면 부드러움, RAM 절약 및 블러 효과를 선택하세요.',
                        })}
                      </p>
                    </div>
                    <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                      {(
                        [
                          {
                            id: 'high' as PerformanceMode,
                            title: pickLang(language, {
                              vi: 'Cao',
                              en: 'High',
                              ja: '高',
                              zh: '高',
                              ko: '높음',
                            }),
                            desc: pickLang(language, {
                              vi: `Mượt tối đa ${PERFORMANCE_TIER_FPS.high}fps, giữ đầy đủ hiệu ứng & kính mờ.`,
                              en: `Max smoothness ${PERFORMANCE_TIER_FPS.high}fps, full animations and glass blur kept.`,
                              ja: `最大${PERFORMANCE_TIER_FPS.high}fpsの滑らかさ、すりガラス・効果すべて有効。`,
                              zh: `最高 ${PERFORMANCE_TIER_FPS.high}fps 流畅度，保留完整毛玻璃与动画。`,
                              ko: `최대 ${PERFORMANCE_TIER_FPS.high}fps 부드러움과 모든 블러 효과 유지.`,
                            }),
                          },
                          {
                            id: 'medium' as PerformanceMode,
                            title: pickLang(language, {
                              vi: 'Trung bình',
                              en: 'Medium',
                              ja: '標準',
                              zh: '中',
                              ko: '중간',
                            }),
                            desc: pickLang(language, {
                              vi: `Cân bằng ${PERFORMANCE_TIER_FPS.medium}fps, mượt mà và tiết kiệm tài nguyên.`,
                              en: `Balanced ${PERFORMANCE_TIER_FPS.medium}fps, smooth with lower resource usage.`,
                              ja: `バランス${PERFORMANCE_TIER_FPS.medium}fps、滑らかさと省リソースを両立。`,
                              zh: `均衡 ${PERFORMANCE_TIER_FPS.medium}fps，兼顾流畅与资源占用。`,
                              ko: `균형 ${PERFORMANCE_TIER_FPS.medium}fps, 부드러움과 자원 절약.`,
                            }),
                          },
                          {
                            id: 'low' as PerformanceMode,
                            title: pickLang(language, {
                              vi: 'Thấp',
                              en: 'Low (Super Eco)',
                              ja: '低 (スーパーエコ)',
                              zh: '低 (超级节能)',
                              ko: '낮음 (슈퍼 에코)',
                            }),
                            desc: pickLang(language, {
                              vi: `Tiết kiệm ${PERFORMANCE_TIER_FPS.low}fps, giảm hiệu ứng nền, tắt kính mờ & bật Windows EcoQoS.`,
                              en: `Eco ${PERFORMANCE_TIER_FPS.low}fps, reduced ambient effects, no glass blur & Windows EcoQoS.`,
                              ja: `エコ${PERFORMANCE_TIER_FPS.low}fps、背景エフェクト軽減・ぼかし無効・Windows EcoQoS有効。`,
                              zh: `节能 ${PERFORMANCE_TIER_FPS.low}fps，减少背景动效、关闭毛玻璃并启用 Windows EcoQoS。`,
                              ko: `절약 ${PERFORMANCE_TIER_FPS.low}fps, 배경 효과 최소화, 블러 끄기 및 Windows EcoQoS.`,
                            }),
                          },
                        ]
                      ).map(opt => {
                        const isSelected = perfMode === opt.id;
                        return (
                          <button
                            key={opt.id}
                            type="button"
                            onClick={() => handleSelectPerformanceMode(opt.id)}
                            className={`text-left rounded-lg border px-3 py-2.5 transition-colors cursor-pointer ${
                              isSelected
                                ? 'border-emerald-500/80 bg-emerald-500/12'
                                : isLight
                                  ? 'border-slate-200 bg-white/70 hover:border-slate-300'
                                  : 'border-white/10 bg-white/[0.03] hover:border-white/20'
                            }`}
                          >
                            <div className="flex items-center justify-between gap-2">
                              <span className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                                {opt.title}
                              </span>
                              <span
                                className={`h-2.5 w-2.5 rounded-full shrink-0 ${
                                  isSelected
                                    ? 'bg-emerald-500 ring-2 ring-emerald-500/30'
                                    : isLight
                                      ? 'bg-slate-300'
                                      : 'bg-zinc-600'
                                }`}
                              />
                            </div>
                            <p className={`text-[11px] leading-snug mt-1 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                              {opt.desc}
                            </p>
                          </button>
                        );
                      })}
                    </div>
                  </div>

      {/* Hardware acceleration (GPU) toggle */}
      <div className={`px-4 py-2.5 space-y-1 border-t ${isLight ? 'border-slate-200' : 'border-white/[0.06]'}`}>
        <div className="flex items-center justify-between gap-2">
          <div className="min-w-0">
            <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
              {pickLang(language, {
                vi: 'Tăng tốc phần cứng (GPU)',
                en: 'Hardware acceleration (GPU)',
                ja: 'ハードウェア アクセラレーション (GPU)',
                zh: '硬件加速 (GPU)',
                ko: '하드웨어 가속 (GPU)',
              })}
            </p>
            <div className="flex items-center gap-2 min-w-0">
              <p className={`text-[11px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`} title={gpuInfo.renderer || ''}>
                {gpuInfo.renderer ? shortGpuName(gpuInfo) : gpuAccelEnabled ? 'GPU' : 'CPU'}
              </p>
              <button
                type="button"
                onClick={() => setGpuDetailsOpen(prev => !prev)}
                className={`shrink-0 text-[11px] font-medium leading-none cursor-pointer ${isLight ? 'text-slate-500 hover:text-slate-800' : 'text-zinc-400 hover:text-white'}`}
              >
                {gpuDetailsOpen
                  ? pickLang(language, { vi: 'Thu gọn ▴', en: 'Hide ▴', ja: '閉じる ▴', zh: '收起 ▴', ko: '닫기 ▴' })
                  : pickLang(language, { vi: 'Chi tiết ▾', en: 'Details ▾', ja: '詳細 ▾', zh: '详情 ▾', ko: '세부정보 ▾' })}
              </button>
            </div>
          </div>
          <button
            type="button"
            role="switch"
            aria-checked={gpuAccelEnabled}
            onClick={handleToggleGpuAcceleration}
            className={`relative h-6 w-11 rounded-full transition-colors cursor-pointer shrink-0 ${gpuAccelEnabled ? 'bg-emerald-500' : isLight ? 'bg-slate-300' : 'bg-zinc-600'}`}
            title={gpuAccelEnabled ? 'GPU on' : 'GPU off'}
          >
            <span
              className={`absolute top-0.5 h-5 w-5 rounded-full bg-white shadow transition-all ${gpuAccelEnabled ? 'left-[22px]' : 'left-0.5'}`}
            />
          </button>
        </div>

        {gpuRestartNeeded && (
          <div className={`flex items-center justify-between gap-2 rounded-lg border px-2.5 py-1.5 text-[11px] ${isLight ? 'border-amber-200 bg-amber-50 text-amber-700' : 'border-amber-400/30 bg-amber-500/10 text-amber-300'}`}>
            <span>{pickLang(language, { vi: 'Cần khởi động lại để áp dụng.', en: 'Restart required to apply.', ja: '適用には再起動が必要です。', zh: '需要重启才能生效。', ko: '적용하려면 재시작이 필요합니다.' })}</span>
            <button
              type="button"
              onClick={() => { void invoke('restart_app').catch(() => {}); }}
              className={`px-2 py-0.5 rounded border font-semibold cursor-pointer whitespace-nowrap ${isLight ? 'border-amber-300 hover:bg-amber-100' : 'border-amber-400/40 hover:bg-amber-500/15'}`}
            >
              {pickLang(language, { vi: 'Khởi động lại', en: 'Restart', ja: '再起動', zh: '重启', ko: '다시 시작' })}
            </button>
          </div>
        )}


        {gpuDetailsOpen && (
          <ul className={`text-[11px] leading-relaxed space-y-1 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
            <li>• {pickLang(language, { vi: 'Bật GPU scheduling trong Windows → Settings → Display → Graphics.', en: 'Enable GPU scheduling in Windows → Settings → Display → Graphics.', ja: 'Windows の設定 → ディスプレイ → グラフィックス で GPU スケジューリングを有効にします。', zh: '在 Windows 设置 → 显示 → 图形 中启用 GPU 调度。', ko: 'Windows 설정 → 디스플레이 → 그래픽에서 GPU 스케줄링을 켜세요.' })}</li>
            <li>• {pickLang(language, { vi: 'MV 1080p mà GPU “Video Decode” = 0% thì đang decode mềm (VP9/AV1) — thử 720p.', en: 'If GPU “Video Decode” stays 0% on 1080p MV, it is software decoding (VP9/AV1) — try 720p.', ja: '1080p MV で GPU の「ビデオ デコード」が 0% のままならソフトウェア デコードです — 720p をお試しください。', zh: '1080p MV 时 GPU“视频解码”为 0% 说明是软解码（VP9/AV1）——可尝试 720p。', ko: '1080p MV에서 GPU "비디오 디코드"가 0%라면 소프트웨어 디코딩입니다 — 720p를 사용해 보세요.' })}</li>
            <li>• {pickLang(language, { vi: 'RDP/VM không có GPU → tắt tăng tốc để tránh lỗi hiển thị.', en: 'RDP/VM has no GPU → disable acceleration to avoid rendering glitches.', ja: 'RDP/VM には GPU がないため、表示不具合を避けるには無効にしてください。', zh: 'RDP/VM 无 GPU → 关闭加速以避免显示异常。', ko: 'RDP/VM에는 GPU가 없으므로 표시 문제를 피하려면 끄세요.' })}</li>
          </ul>
        )}
      </div>

{/* Version updater */}
                  <div className="p-4 space-y-3">
                    <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                      <div className="min-w-0">
                        <div className="flex items-center gap-2">
                          <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                            {getTranslation(language, 'settings.updateApp')}
                          </p>
                          <span className={`text-[11px] font-mono px-2 py-0.5 rounded border ${
                            isLight ? 'bg-slate-100 border-slate-200 text-slate-700' : 'bg-white/[0.05] border-white/[0.08] text-zinc-300'
                          }`}>
                            v{CURRENT_VERSION}
                          </span>
                        </div>
                        <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                          {getTranslation(language, 'settings.updateDescription')}
                        </p>
                        {updateStatusMsg && (
                          <p className={`text-xs mt-1 ${isLight ? 'text-emerald-700' : 'text-emerald-400'}`}>{updateStatusMsg}</p>
                        )}
                      </div>
                      <div className="flex flex-wrap items-center gap-2 self-start sm:self-auto shrink-0">
                        <button
                          type="button"
                          onClick={handleManualCheckUpdate}
                          disabled={isCheckingUpdate || isPreparingRepair}
                          className={`${btnSecondaryCls} flex items-center gap-1.5 disabled:opacity-50 whitespace-nowrap`}
                        >
                          <RefreshCw className={`w-3.5 h-3.5 ${isCheckingUpdate ? 'animate-spin' : ''}`} />
                          <span>
                            {isCheckingUpdate
                              ? getTranslation(language, 'settings.checking')
                              : getTranslation(language, 'settings.checkUpdate')}
                          </span>
                        </button>
                        <button
                          type="button"
                          onClick={handleRepairReinstallApp}
                          disabled={isCheckingUpdate || isPreparingRepair}
                          title={pickLang(language, {
                            vi: 'Tải lại và cài đè bản dựng mới nhất để áp dụng bản vá hoặc khắc phục lỗi ứng dụng (giữ nguyên toàn bộ dữ liệu)',
                            en: 'Force re-download and reinstall the latest build to apply patches or fix app issues (keeps all your data)',
                            ja: '最新ビルドを強制的に再ダウンロードして再インストールし、パッチ適用や不具合を修復します（データは保持されます）',
                            zh: '强制重新下载并覆盖安装最新版本，以应用补丁或修复应用异常（保留所有数据）',
                            ko: '최신 빌드를 강제로 다시 다운로드하여 재설치하고 패치 적용 또는 앱 오류를 복구합니다(모든 데이터 유지)',
                          })}
                          className={`${btnSecondaryCls} flex items-center gap-1.5 disabled:opacity-50 whitespace-nowrap`}
                        >
                          <Wrench className={`w-3.5 h-3.5 ${isPreparingRepair ? 'animate-pulse' : ''}`} />
                          <span>
                            {isPreparingRepair
                              ? getTranslation(language, 'settings.preparingRepair')
                              : getTranslation(language, 'settings.repairApp')}
                          </span>
                        </button>
                      </div>
                    </div>

                    <div className={`pt-2.5 border-t ${dividerCls} flex items-center justify-between gap-4`}>
                      <div className="min-w-0">
                        <p className={`text-xs font-medium ${isLight ? 'text-slate-800' : 'text-zinc-200'}`}>
                          {pickLang(language, {
                            vi: 'Thông báo cập nhật mỗi khi khởi động ứng dụng',
                            en: 'Notify about updates on every app startup',
                            ja: 'アプリ起動時に毎回アップデートを通知',
                            zh: '每次启动应用时通知更新',
                            ko: '앱을 시작할 때마다 업데이트 알림',
                          })}
                        </p>
                        <p className={`text-[11px] mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                          {notifyUpdateOnStartup
                            ? pickLang(language, {
                                vi: 'Mở app sẽ tự kiểm tra và hiện popup nếu có bản mới (vẫn cho phép Bỏ qua nếu chưa muốn cập nhật).',
                                en: 'Checks on launch and shows an optional update prompt when available (you can skip anytime).',
                                ja: '起動時に更新を確認し、新バージョンがあれば通知します（いつでもスキップ可能）。',
                                zh: '每次启动时自动检查新版本并提示，可随时选择跳过本次更新。',
                                ko: '실행할 때마다 새 버전을 확인해 알리며 원하면 건너뛸 수 있습니다.',
                              })
                            : pickLang(language, {
                                vi: 'Đã tắt nhắc khi khởi động (bạn vẫn có thể bấm Kiểm tra cập nhật thủ công bất cứ lúc nào).',
                                en: 'Startup reminders are off (you can still check manually anytime).',
                                ja: '起動時の自動通知はオフです（いつでも手動で更新を確認できます）。',
                                zh: '已关闭启动时更新提醒（仍可随时手动检查更新）。',
                                ko: '시작 시 자동 알림이 꺼져 있습니다 (언제든 수동으로 확인 가능).',
                              })}
                        </p>
                      </div>
                      <button
                        type="button"
                        role="switch"
                        aria-checked={notifyUpdateOnStartup}
                        onClick={() => {
                          const next = !notifyUpdateOnStartup;
                          setNotifyUpdateOnStartup(next);
                          setStartupUpdateNotifyEnabled(next);
                        }}
                        className={`relative inline-flex h-6 w-11 items-center rounded-full transition-colors cursor-pointer shrink-0 ${
                          notifyUpdateOnStartup ? 'bg-emerald-500' : 'bg-zinc-700'
                        }`}
                      >
                        <span
                          className={`inline-block h-4 w-4 transform rounded-full bg-white transition-transform ${
                            notifyUpdateOnStartup ? 'translate-x-6' : 'translate-x-1'
                          }`}
                        />
                      </button>
                    </div>
                  </div>
                </>
              )}

              {/* Interactive Onboarding & App User Guide */}
              {onStartOnboarding && (
                <div className="p-4 space-y-3">
                  <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                    <div className="min-w-0">
                      <div className="flex items-center gap-2">
                        <Compass className="w-4 h-4 shrink-0" style={{ color: accentColor }} />
                        <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                          {pickLang(language, {
                            vi: 'Hướng dẫn sử dụng tương tác',
                            en: 'Interactive App Guide',
                            ja: 'インタラクティブ操作ガイド',
                            zh: '交互式使用指南',
                            ko: '대화형 앱 사용 가이드',
                          })}
                        </p>
                      </div>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {pickLang(language, {
                          vi: 'Xem hướng dẫn từng bước cách dùng Bảng bài hát (TrackTable), tìm kiếm đa nguồn, Album và Hàng chờ.',
                          en: 'Walk through TrackTable filtering/sorting, multi-source search, Vinyl Albums, and Queue controls.',
                          ja: 'トラック一覧の検索・並び替え、マルチソース検索、アルバム、キュー操作をステップ形式で案内します。',
                          zh: '逐步了解曲目列表筛选排序、多源搜索、黑胶专辑及播放队列操作。',
                          ko: '트랙 목록 필터/정렬, 다중 소스 검색, 앨범 및 재생목록 사용법을 단계별로 안내합니다.',
                        })}
                      </p>
                    </div>
                    <div className="flex items-center gap-2 self-start sm:self-auto shrink-0 flex-wrap">
                      {onStartSpyJamOnboarding && (
                        <button
                          type="button"
                          onClick={onStartSpyJamOnboarding}
                          className={`${btnSecondaryCls} flex items-center gap-1.5`}
                        >
                          <Headphones className="w-3.5 h-3.5" style={{ color: accentColor }} />
                          <span>
                            {pickLang(language, {
                              vi: 'Hướng dẫn Spy Jam',
                              en: 'Spy Jam Guide',
                              ja: 'Spy Jam ガイド',
                              zh: 'Spy Jam 指南',
                              ko: 'Spy Jam 가이드',
                            })}
                          </span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={onStartOnboarding}
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                        className="px-3.5 py-1.5 rounded-lg text-xs font-semibold flex items-center gap-1.5 cursor-pointer hover:opacity-90 transition-opacity shadow-sm"
                      >
                        <Compass className="w-3.5 h-3.5" />
                        <span>
                          {pickLang(language, {
                            vi: 'Mở hướng dẫn',
                            en: 'Start Guide',
                            ja: 'ガイドを開始',
                            zh: '开始引导',
                            ko: '가이드 시작',
                          })}
                        </span>
                      </button>
                    </div>
                  </div>

                  {onToggleShowOnboardingOnStartup && (
                    <div className="pt-2.5 border-t border-white/[0.06] flex items-center justify-between gap-4">
                      <div>
                        <p className={`text-xs font-medium ${isLight ? 'text-slate-800' : 'text-zinc-200'}`}>
                          {pickLang(language, {
                            vi: 'Hiện hướng dẫn sau cập nhật',
                            en: 'Show guide after updates',
                            ja: 'アップデート後にガイドを表示',
                            zh: '更新后显示使用引导',
                            ko: '업데이트 후 가이드 표시',
                          })}
                        </p>
                        <p className={`text-[11px] mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                          {pickLang(language, {
                            vi: 'Tự động hiện hướng dẫn tương tác sau mỗi bản cập nhật mới (có thể bấm Bỏ qua bất cứ lúc nào)',
                            en: 'Automatically show interactive guide after each app update (can be skipped anytime)',
                            ja: 'アップデートのたびに操作ガイドを自動表示します（いつでもスキップ可能）',
                            zh: '每次版本更新后自动显示使用引导（可随时跳过）',
                            ko: '업데이트 후 대화형 가이드를 자동으로 표시합니다 (언제든 건너뛰기 가능)',
                          })}
                        </p>
                      </div>
                      <button
                        type="button"
                        onClick={() => onToggleShowOnboardingOnStartup(!showOnboardingOnStartup)}
                        className={`relative inline-flex h-6 w-11 items-center rounded-full transition-colors cursor-pointer shrink-0 ${
                          showOnboardingOnStartup ? 'bg-emerald-500' : 'bg-zinc-700'
                        }`}
                      >
                        <span
                          className={`inline-block h-4 w-4 transform rounded-full bg-white transition-transform ${
                            showOnboardingOnStartup ? 'translate-x-6' : 'translate-x-1'
                          }`}
                        />
                      </button>
                    </div>
                  )}
                </div>
              )}

              {/* Clear Cache row for standalone web mode */}
              {isStandaloneWebMode && renderClearCacheSection('row')}

              {/* Spytify Website Card */}
              <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div className="min-w-0">
                  <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                    {getTranslation(language, 'website.title')}
                  </p>
                  <div className="flex items-center gap-2 mt-0.5">
                    <span className={`text-xs font-mono truncate max-w-[280px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {siteUrl}
                    </span>
                    {siteUrl !== DEFAULT_WEBSITE_URL && (
                      <button
                        type="button"
                        onClick={() => {
                          setWebsiteUrl(DEFAULT_WEBSITE_URL);
                          setSiteUrl(DEFAULT_WEBSITE_URL);
                          setTempSiteUrl(DEFAULT_WEBSITE_URL);
                        }}
                        className="text-[11px] text-zinc-500 hover:text-zinc-300 underline cursor-pointer"
                      >
                        {pickLang(language, {
                          vi: 'Đặt lại mặc định',
                          en: 'Reset to default',
                          ja: 'デフォルトに戻す',
                          zh: '恢复默认',
                          ko: '기본값으로 재설정',
                        })}
                      </button>
                    )}
                  </div>
                </div>

                <button
                  type="button"
                  onClick={() => openWebsite(siteUrl)}
                  className={`${btnSecondaryCls} flex items-center gap-1.5 self-start sm:self-auto shrink-0`}
                >
                  <ExternalLink className="w-3.5 h-3.5" />
                  <span>{getTranslation(language, 'website.btnOpen')}</span>
                </button>
              </div>
            </div>
          </section>

          {/* ─── SECTION 8: LANGUAGE ─── */}
          <section
            ref={(el) => {
              sectionRefs.current.language = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>{getTranslation(language, 'settings.navLanguage')}</h2>
              <p className={subtextCls}>{getTranslation(language, 'settings.languageDescription')}</p>
            </div>

            <div className={`${cardCls} p-4`}>
              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2.5">
                {SUPPORTED_LANGUAGES.map((item) => {
                  const isSelected = language === item.code;
                  return (
                    <button
                      key={item.code}
                      type="button"
                      onClick={() => onUpdateLanguage && onUpdateLanguage(item.code)}
                      className={`p-3 rounded-lg border text-left flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                        isSelected
                          ? isLight
                            ? 'bg-slate-100 border-slate-900'
                            : 'bg-white/[0.08] border-white/30'
                          : isLight
                          ? 'bg-slate-50 border-slate-200 hover:bg-slate-100'
                          : 'bg-white/[0.02] border-white/[0.06] hover:bg-white/[0.05]'
                      }`}
                    >
                      <div className="min-w-0">
                        <p className={`text-xs font-semibold truncate ${
                          isSelected ? (isLight ? 'text-slate-900' : 'text-white') : (isLight ? 'text-slate-700' : 'text-zinc-300')
                        }`}>
                          {item.nativeName}
                        </p>
                        <p className={`text-[11px] truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                          {item.country} · {item.tag}
                        </p>
                      </div>
                      {isSelected && (
                        <Check className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
                      )}
                    </button>
                  );
                })}
              </div>
            </div>
          </section>

          {/* ─── SECTION 9: HISTORY & STATISTICS ─── */}
          {!isStandaloneWebMode && (
            <section
              ref={(el) => {
                sectionRefs.current.activity_history = el;
              }}
              className="space-y-4 scroll-mt-6"
            >
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <h2 className={headingCls}>{getTranslation(language, 'settings.navHistory')}</h2>
                  <p className={subtextCls}>{getTranslation(language, 'settings.historyDescription')}</p>
                </div>
                <button
                  type="button"
                  onClick={handleOpenRecap}
                  className="px-3.5 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer transition-opacity hover:opacity-90 shrink-0 shadow-sm"
                  style={{
                    backgroundColor: accentColor,
                    color: getContrastTextColor(accentColor),
                  }}
                >
                  <Sparkles className="w-3.5 h-3.5" />
                  <span>
                    {pickLang(language, {
                      vi: 'Spytify Recap',
                      en: 'Spytify Recap',
                      ja: 'Spytify リキャップ',
                      zh: 'Spytify 年度回顾',
                      ko: 'Spytify 리캡',
                    })}
                  </span>
                </button>
              </div>

              {currentUser && (
                <div className="@container">
                <div className="grid grid-cols-1 @[480px]:grid-cols-3 gap-3">
                  <div className={`${cardCls} p-4 flex items-center gap-3`}>
                    <div
                      className="w-9 h-9 rounded-lg flex items-center justify-center shrink-0"
                      style={{ backgroundColor: `${accentColor}18`, color: accentColor }}
                    >
                      <Headphones className="w-4 h-4" />
                    </div>
                    <div>
                      <p className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {getTranslation(language, 'settings.totalPlays')}
                      </p>
                      <p className={`text-base font-bold tabular-nums mt-0.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {stats.total_played}
                      </p>
                    </div>
                  </div>

                  <div className={`${cardCls} p-4 flex items-center gap-3`}>
                    <div
                      className="w-9 h-9 rounded-lg flex items-center justify-center shrink-0"
                      style={{ backgroundColor: `${accentColor}18`, color: accentColor }}
                    >
                      <Heart className="w-4 h-4" />
                    </div>
                    <div>
                      <p className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {getTranslation(language, 'settings.favoritesCount')}
                      </p>
                      <p className={`text-base font-bold tabular-nums mt-0.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {stats.favorite_count}
                      </p>
                    </div>
                  </div>

                  <div className={`${cardCls} p-4 flex items-center gap-3`}>
                    <div
                      className="w-9 h-9 rounded-lg flex items-center justify-center shrink-0"
                      style={{ backgroundColor: `${accentColor}18`, color: accentColor }}
                    >
                      <Disc className="w-4 h-4" />
                    </div>
                    <div className="min-w-0">
                      <p className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {getTranslation(language, 'settings.topArtist')}
                      </p>
                      <p className={`text-sm font-semibold mt-0.5 truncate ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {stats.top_artist || getTranslation(language, 'settings.unknown')}
                      </p>
                    </div>
                  </div>
                </div>
                </div>
              )}

              <div className={`${cardCls} overflow-hidden`}>
                <div className={`px-4 py-3 border-b ${dividerCls} flex items-center justify-between`}>
                  <h3 className={`text-xs font-semibold flex items-center gap-2 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                    <Clock className="w-3.5 h-3.5 text-zinc-400" />
                    <span>{getTranslation(language, 'settings.recentTracks')}</span>
                  </h3>
                  <span className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                    {getTranslation(language, 'settings.replayHint')}
                  </span>
                </div>

                {history.length === 0 ? (
                  <div className={`text-center py-8 text-xs ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                    {getTranslation(language, 'settings.noHistory')}
                  </div>
                ) : (
                  <div className="p-1.5 space-y-0.5 max-h-[380px] overflow-y-auto no-scrollbar">
                    {history
                      .filter((h, index, self) =>
                        index === self.findIndex(t =>
                          (t.track_id && t.track_id === h.track_id) ||
                          (t.track_title && t.track_title.trim().toLowerCase() === h.track_title.trim().toLowerCase())
                        )
                      )
                      .slice(0, 30)
                      .map((h, i) => {
                        let trackObj: any = null;
                        if (h.track_json) {
                          try { trackObj = typeof h.track_json === 'string' ? JSON.parse(h.track_json) : h.track_json; } catch {}
                        }
                        const coverArt = trackObj?.cover_art || (h as any).cover_art;
                        let pathOrUrl = trackObj?.path_or_url || h.path_or_url || h.track_id;
                        if (h.source === 'youtube' && pathOrUrl.startsWith('yt_')) {
                          pathOrUrl = pathOrUrl.replace('yt_', '');
                        }

                        return (
                          <div
                            key={i}
                            onClick={() => {
                              if (trackObj) {
                                onPlayTrack(trackObj);
                                return;
                              }
                              onPlayTrack({
                                id: h.track_id,
                                title: h.track_title,
                                artist: h.artist,
                                album: 'History Track',
                                duration_secs: h.duration_secs,
                                path_or_url: pathOrUrl,
                                cover_art: coverArt,
                                source: (h.source as any) || 'youtube',
                              });
                            }}
                            className={`flex items-center justify-between px-3 py-2 rounded-lg cursor-pointer group transition-colors ${
                              isLight ? 'hover:bg-slate-100' : 'hover:bg-white/[0.05]'
                            }`}
                          >
                            <div className="flex items-center gap-3 min-w-0 flex-1">
                              {coverArt ? (
                                <img
                                  src={coverArt}
                                  alt={h.track_title}
                                  className="w-9 h-9 rounded-md object-cover flex-shrink-0 border border-white/10"
                                />
                              ) : (
                                <div className="w-9 h-9 rounded-md bg-zinc-900 flex items-center justify-center text-zinc-500 flex-shrink-0 border border-white/10">
                                  <Music className="w-4 h-4" style={{ color: accentColor }} />
                                </div>
                              )}
                              <div className="min-w-0 flex-1">
                                <p className={`text-[13px] font-medium truncate ${isLight ? 'text-slate-900' : 'text-zinc-100 group-hover:text-white'}`}>
                                  {h.track_title}
                                </p>
                                <p className={`text-[11px] truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                                  {h.artist} · <span className="uppercase text-[10px]">{h.source}</span>
                                </p>
                              </div>
                            </div>
                            <span className={`text-[11px] font-mono tabular-nums flex-shrink-0 ml-2 ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                              {h.listened_at ? new Date(h.listened_at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : ''}
                            </span>
                          </div>
                        );
                      })}
                  </div>
                )}
              </div>
            </section>
          )}

          {/* ─── SECTION 10: ABOUT & CONTACT ─── */}
          <section
            ref={el => {
              sectionRefs.current.about_contact = el;
            }}
            className="space-y-4 scroll-mt-6"
          >
            <div>
              <h2 className={headingCls}>
                {getTranslation(language, 'settings.navAboutContact')}
              </h2>
              <p className={subtextCls}>
                {pickLang(language, {
                  vi: 'Thông tin phiên bản Spytify, kênh liên hệ trực tiếp với nhà phát triển và báo lỗi.',
                  en: 'Spytify release details, direct developer support channels, and bug reporting.',
                  ja: 'Spytify のバージョン情報、開発者への直接連絡、および不具合報告窓口です。',
                  zh: 'Spytify 版本信息、开发者直连渠道及问题反馈入口。',
                  ko: 'Spytify 버전 정보, 개발자 직접 문의 및 버그 신고 채널입니다.',
                })}
              </p>
            </div>

            <div className={`${cardCls} divide-y ${dividerCls}`}>
              {/* App Identity & Diagnostics */}
              <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div className="flex items-center gap-3 min-w-0">
                  <SpytifyBrandLogo
                    accentColor={accentColor}
                    themeMode={themeMode}
                    className="w-10 h-10 rounded-xl shrink-0"
                  />
                  <div className="min-w-0">
                    <div className="flex items-center gap-2 flex-wrap">
                      <p className={`text-sm font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        Spytify
                      </p>
                      <span
                        className={`text-[11px] font-mono px-2 py-0.5 rounded border ${
                          isLight
                            ? 'bg-slate-100 border-slate-200 text-slate-700'
                            : 'bg-white/[0.05] border-white/[0.08] text-zinc-300'
                        }`}
                      >
                        v{CURRENT_VERSION}
                      </span>
                    </div>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {pickLang(language, {
                        vi: 'Trình phát nhạc đa nguồn & phòng nghe Spy Jam mã nguồn mở bởi AnhDangTuTien.',
                        en: 'Open-source multi-source music player & Spy Jam rooms by AnhDangTuTien.',
                        ja: 'AnhDangTuTien 開発のオープンソース多ソース音楽プレーヤー＆Spy Jam。',
                        zh: '由 AnhDangTuTien 开发的开源多源音乐播放器与 Spy Jam 房间。',
                        ko: 'AnhDangTuTien이 만든 오픈소스 멀티 소스 음악 플레이어 및 Spy Jam.',
                      })}
                    </p>
                  </div>
                </div>

                <button
                  type="button"
                  onClick={() =>
                    handleCopyContactItem(
                      'diagnostics',
                      `Spytify v${CURRENT_VERSION} | ${typeof navigator !== 'undefined' ? navigator.platform : 'Desktop'} | ${language}`
                    )
                  }
                  className={`${btnSecondaryCls} flex items-center gap-1.5 self-start sm:self-auto shrink-0 whitespace-nowrap`}
                >
                  {copiedContactItem === 'diagnostics' ? (
                    <>
                      <CheckCheck className="w-3.5 h-3.5 text-emerald-400" />
                      <span>
                        {pickLang(language, {
                          vi: 'Đã chép chẩn đoán',
                          en: 'Diagnostics copied',
                          ja: '診断情報をコピー済み',
                          zh: '已复制诊断信息',
                          ko: '진단 정보 복사됨',
                        })}
                      </span>
                    </>
                  ) : (
                    <>
                      <Copy className="w-3.5 h-3.5" />
                      <span>
                        {pickLang(language, {
                          vi: 'Chép thông tin máy',
                          en: 'Copy Diagnostics',
                          ja: '診断情報をコピー',
                          zh: '复制诊断信息',
                          ko: '진단 정보 복사',
                        })}
                      </span>
                    </>
                  )}
                </button>
              </div>

              {/* Contact & Support Channels */}
              <div className="p-4 space-y-3">
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                  {/* Support Email Card */}
                  <div className={`${subCardCls} p-3.5 space-y-2.5`}>
                    <div className="flex items-center justify-between gap-2">
                      <span
                        className={`text-xs font-semibold flex items-center gap-1.5 ${
                          isLight ? 'text-slate-900' : 'text-white'
                        }`}
                      >
                        <Mail className="w-3.5 h-3.5" style={{ color: accentColor }} />
                        <span>
                          {pickLang(language, {
                            vi: 'Email hỗ trợ',
                            en: 'Support Email',
                            ja: 'サポートメール',
                            zh: '支持邮箱',
                            ko: '지원 이메일',
                          })}
                        </span>
                      </span>
                      <span className={`text-[10px] font-mono ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                        Spytify Administration
                      </span>
                    </div>

                    <a
                      href={`mailto:${DEVELOPER_SUPPORT_EMAIL}`}
                      title={DEVELOPER_SUPPORT_EMAIL}
                      className={`block text-sm sm:text-[15px] font-bold font-mono tracking-tight truncate transition-colors ${
                        isLight ? 'text-slate-900 hover:text-slate-700' : 'text-white hover:text-zinc-300'
                      }`}
                    >
                      {DEVELOPER_SUPPORT_EMAIL}
                    </a>

                    <div className="flex flex-wrap items-center gap-2">
                      <button
                        type="button"
                        onClick={handleOpenBugTicketModal}
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                        className="px-3 py-1.5 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer transition-opacity hover:opacity-90"
                      >
                        <Send className="w-3.5 h-3.5" />
                        <span>
                          {pickLang(language, {
                            vi: 'Gửi Ticket',
                            en: 'Send Ticket',
                            ja: 'チケット送信',
                            zh: '提交工单',
                            ko: '티켓 보내기',
                          })}
                        </span>
                      </button>
                      <button
                        type="button"
                        onClick={() => handleCopyContactItem('email', DEVELOPER_SUPPORT_EMAIL)}
                        className={`${btnSecondaryCls} flex items-center gap-1.5`}
                      >
                        {copiedContactItem === 'email' ? (
                          <>
                            <CheckCheck className="w-3.5 h-3.5 text-emerald-400" />
                            <span>
                              {pickLang(language, {
                                vi: 'Đã sao chép',
                                en: 'Copied',
                                ja: 'コピー済み',
                                zh: '已复制',
                                ko: '복사됨',
                              })}
                            </span>
                          </>
                        ) : (
                          <>
                            <Copy className="w-3.5 h-3.5" />
                            <span>
                              {pickLang(language, {
                                vi: 'Sao chép Email',
                                en: 'Copy Email',
                                ja: 'メールをコピー',
                                zh: '复制邮箱',
                                ko: '이메일 복사',
                              })}
                            </span>
                          </>
                        )}
                      </button>
                    </div>
                  </div>

                  {/* GitHub Repository Card */}
                  <div className={`${subCardCls} p-3.5 space-y-2.5`}>
                    <div className="flex items-center justify-between gap-2">
                      <span
                        className={`text-xs font-semibold flex items-center gap-1.5 ${
                          isLight ? 'text-slate-900' : 'text-white'
                        }`}
                      >
                        <Globe className="w-3.5 h-3.5" style={{ color: accentColor }} />
                        <span>
                          {pickLang(language, {
                            vi: 'Mã nguồn GitHub',
                            en: 'GitHub Repository',
                            ja: 'GitHub リポジトリ',
                            zh: 'GitHub 开源仓库',
                            ko: 'GitHub 저장소',
                          })}
                        </span>
                      </span>
                    </div>

                    <p className={`text-xs font-mono truncate ${isLight ? 'text-slate-600' : 'text-zinc-400'}`}>
                      anhdangtutien/Spytify
                    </p>

                    <div className="flex flex-wrap items-center gap-2">
                      <button
                        type="button"
                        onClick={() => handleOpenContactUrl(DEVELOPER_GITHUB_URL)}
                        className={`${btnSecondaryCls} flex items-center gap-1.5`}
                      >
                        <ExternalLink className="w-3.5 h-3.5" />
                        <span>GitHub</span>
                      </button>
                    </div>
                  </div>
                </div>

                {/* Bottom Website & Terms Row */}
                <div className={`flex flex-wrap items-center justify-between gap-2 pt-1 text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                  <div className="flex flex-wrap items-center gap-3">
                    <button
                      type="button"
                      onClick={() => openWebsite()}
                      className={`inline-flex items-center gap-1 underline underline-offset-2 cursor-pointer transition-colors ${
                        isLight ? 'hover:text-slate-800' : 'hover:text-zinc-200'
                      }`}
                    >
                      <span>
                        {pickLang(language, {
                          vi: 'Trang chủ Spytify',
                          en: 'Spytify Website',
                          ja: 'Spytify 公式サイト',
                          zh: 'Spytify 官网',
                          ko: 'Spytify 웹사이트',
                        })}
                      </span>
                      <ArrowUpRight className="w-3 h-3" />
                    </button>
                    <button
                      type="button"
                      onClick={() => handleOpenContactUrl(DEVELOPER_TERMS_URL)}
                      className={`inline-flex items-center gap-1 underline underline-offset-2 cursor-pointer transition-colors ${
                        isLight ? 'hover:text-slate-800' : 'hover:text-zinc-200'
                      }`}
                    >
                      <span>
                        {pickLang(language, {
                          vi: 'Điều khoản & Bảo mật',
                          en: 'Terms & Privacy',
                          ja: '利用規約とプライバシー',
                          zh: '条款与隐私',
                          ko: '이용약관 및 개인정보',
                        })}
                      </span>
                      <ArrowUpRight className="w-3 h-3" />
                    </button>
                  </div>
                  <span className="font-mono">by AnhDangTuTien</span>
                </div>
              </div>
            </div>
          </section>
        </div>
      </div>

      {/* Google Authenticator (2FA) Setup Modal */}
      {show2FaModal && currentUser && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md animate-in fade-in duration-150">
          <div className={`w-full max-w-md border rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] space-y-4 max-h-[92vh] overflow-y-auto no-scrollbar ${
            isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e12] border-white/[0.08] text-white'
          }`}>
            <div className={`flex items-center justify-between border-b pb-3.5 ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <div className="flex items-center gap-3">
                <div
                  className={`w-9 h-9 rounded-xl flex items-center justify-center border shrink-0 ${
                    isLight ? 'bg-slate-100 border-slate-200 text-slate-700' : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                  }`}
                >
                  <ShieldCheck className="w-4 h-4" />
                </div>
                <div>
                  <h3 className="text-[15px] font-semibold">
                    {pickLang(language, {
                      vi: 'Thiết lập Google Authenticator (2FA)',
                      en: 'Set Up Google Authenticator (2FA)',
                      ja: 'Google 認証システム (2FA) を設定',
                      zh: '设置 Google Authenticator (2FA)',
                      ko: 'Google Authenticator (2FA) 설정',
                    })}
                  </h3>
                  <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {pickLang(language, {
                      vi: 'Bảo vệ tài khoản',
                      en: 'Protect account',
                      ja: 'アカウント保護',
                      zh: '保护账号',
                      ko: '계정 보호',
                    })}{' '}
                    @{currentUser.username}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setShow2FaModal(false)}
                className={`w-8 h-8 rounded-lg flex items-center justify-center transition-colors cursor-pointer ${
                  isLight ? 'text-slate-400 hover:text-slate-900 hover:bg-slate-100' : 'text-zinc-500 hover:text-white hover:bg-white/[0.06]'
                }`}
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className={`space-y-3 text-xs ${isLight ? 'text-slate-600' : 'text-zinc-300'}`}>
              <div className={`p-3 rounded-xl border space-y-1 ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.025] border-white/[0.07]'
              }`}>
                <p className={`font-semibold flex items-center gap-2 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  <span className={`w-4 h-4 rounded-full text-[10px] font-semibold flex items-center justify-center ${
                    isLight ? 'bg-slate-900 text-white' : 'bg-white text-[#09090b]'
                  }`}>
                    1
                  </span>
                  <span>
                    {pickLang(language, {
                      vi: 'Tải app Authenticator',
                      en: 'Install Authenticator App',
                      ja: '認証アプリをインストール',
                      zh: '安装身份验证器应用',
                      ko: '인증 앱 설치',
                    })}
                  </span>
                </p>
                <p className={`text-[11px] pl-6 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {pickLang(language, {
                    vi: 'Tải Google Authenticator hoặc Microsoft Authenticator từ App Store / Google Play về điện thoại.',
                    en: 'Download Google Authenticator or Microsoft Authenticator from the App Store / Google Play.',
                    ja: 'App Store または Google Play から Google Authenticator / Microsoft Authenticator をダウンロードしてください。',
                    zh: '从 App Store 或 Google Play 下载 Google Authenticator 或 Microsoft Authenticator。',
                    ko: 'App Store 또는 Google Play에서 Google Authenticator 또는 Microsoft Authenticator를 다운로드하세요.',
                  })}
                </p>
              </div>

              <div className={`p-3 rounded-xl border space-y-2.5 ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.025] border-white/[0.07]'
              }`}>
                <p className={`font-semibold flex items-center gap-2 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  <span className={`w-4 h-4 rounded-full text-[10px] font-semibold flex items-center justify-center ${
                    isLight ? 'bg-slate-900 text-white' : 'bg-white text-[#09090b]'
                  }`}>
                    2
                  </span>
                  <span>
                    {pickLang(language, {
                      vi: 'Quét mã QR hoặc nhập khóa thủ công',
                      en: 'Scan QR code or enter key manually',
                      ja: 'QR コードをスキャン、またはキーを手動入力',
                      zh: '扫描二维码或手动输入密钥',
                      ko: 'QR 코드 스캔 또는 수동으로 키 입력',
                    })}
                  </span>
                </p>

                {/* QR Code */}
                <div className="flex justify-center py-1.5">
                  <div className="p-2.5 rounded-xl bg-white border border-slate-200 flex items-center justify-center">
                    <img
                      src={getQrCodeImageUrl(getOtpAuthUrl(currentUser.username, secret2Fa, 'Spytify'), 180)}
                      alt="2FA QR Code"
                      className="w-[152px] h-[152px] object-contain"
                    />
                  </div>
                </div>

                <div className="space-y-1">
                  <span className={`text-[11px] block ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {pickLang(language, {
                      vi: 'Khóa bí mật (Secret Key) để nhập thủ công:',
                      en: 'Secret Key for manual entry:',
                      ja: '手動入力用のシークレットキー:',
                      zh: '用于手动输入的密钥 (Secret Key)：',
                      ko: '수동 입력용 시크릿 키:',
                    })}
                  </span>
                  <div className="flex items-center gap-1.5">
                    <input
                      type="text"
                      readOnly
                      value={secret2Fa}
                      className={`flex-1 py-1.5 px-2.5 rounded-lg border text-xs font-mono tracking-wider select-all outline-none ${
                        isLight
                          ? 'bg-white border-slate-300 text-slate-900'
                          : 'bg-[#09090c] border-white/[0.08] text-zinc-200'
                      }`}
                    />
                    <button
                      type="button"
                      onClick={handleCopySecret}
                      className={`px-2.5 py-1.5 rounded-lg border text-[11px] font-medium flex items-center gap-1 cursor-pointer transition-colors ${
                        isLight
                          ? 'bg-white hover:bg-slate-100 border-slate-300 text-slate-800'
                          : 'bg-white/[0.06] hover:bg-white/[0.11] border-white/[0.08] text-white'
                      }`}
                    >
                      {copiedSecret ? <CheckCheck className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                      <span>
                        {copiedSecret
                          ? pickLang(language, { vi: 'Đã sao chép', en: 'Copied', ja: 'コピー済み', zh: '已复制', ko: '복사됨' })
                          : pickLang(language, { vi: 'Sao chép', en: 'Copy', ja: 'コピー', zh: '复制', ko: '복사' })}
                      </span>
                    </button>
                  </div>
                </div>
              </div>

              {/* Step 3: Enter 6 digit code */}
              <form onSubmit={handleConfirm2FaSetup} className="space-y-3">
                <div className={`p-3 rounded-xl border space-y-2 ${
                  isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.025] border-white/[0.07]'
                }`}>
                  <label className={`font-semibold flex items-center gap-2 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                    <span className={`w-4 h-4 rounded-full text-[10px] font-semibold flex items-center justify-center ${
                      isLight ? 'bg-slate-900 text-white' : 'bg-white text-[#09090b]'
                    }`}>
                      3
                    </span>
                    <span>
                      {pickLang(language, {
                        vi: 'Nhập mã 6 chữ số từ app để xác nhận',
                        en: 'Enter 6-digit code from the app to verify',
                        ja: 'アプリの6桁コードを入力して確認',
                        zh: '输入应用中的 6 位验证码以确认',
                        ko: '앱의 6자리 코드를 입력하여 확인',
                      })}
                    </span>
                  </label>
                  <input
                    type="text"
                    inputMode="numeric"
                    maxLength={6}
                    placeholder="000000"
                    value={code2FaInput}
                    onChange={(e) => setCode2FaInput(e.target.value.replace(/\D/g, '').slice(0, 6))}
                    className={`w-full py-2 px-3 text-center text-lg font-mono tracking-[0.3em] font-bold rounded-xl border outline-none transition-colors ${
                      isLight
                        ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                        : 'bg-[#09090c] border-white/[0.1] text-white focus:border-white/35'
                    }`}
                    autoFocus
                  />
                </div>

                {twoFactorError && (
                  <p className="text-xs text-red-400 flex items-center gap-1.5">
                    <AlertCircle className="w-3.5 h-3.5 flex-shrink-0" />
                    <span>{twoFactorError}</span>
                  </p>
                )}

                <div className={`flex items-center justify-end gap-2 pt-2 border-t ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
                  <button
                    type="button"
                    onClick={() => setShow2FaModal(false)}
                    className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
                      isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                    }`}
                  >
                    {getTranslation(language, 'common.cancel')}
                  </button>
                  <button
                    type="submit"
                    disabled={code2FaInput.length !== 6 || twoFactorLoading}
                    className={`px-5 py-2 rounded-xl text-xs font-semibold disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer ${
                      isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                    }`}
                  >
                    {twoFactorLoading
                      ? pickLang(language, {
                          vi: 'Đang kiểm tra...',
                          en: 'Verifying...',
                          ja: '確認中...',
                          zh: '验证中...',
                          ko: '확인 중...',
                        })
                      : pickLang(language, {
                          vi: 'Xác nhận & Kích hoạt',
                          en: 'Verify & Enable',
                          ja: '確認して有効化',
                          zh: '验证并启用',
                          ko: '확인 및 활성화',
                        })}
                  </button>
                </div>
              </form>
            </div>
          </div>
        </div>
      )}

      {/* 2. Modal xác nhận hủy 2FA */}
      {showDisable2FaConfirmModal && currentUser && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md animate-in fade-in duration-150">
          <div className={`w-full max-w-sm border rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] space-y-4 ${
            isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e12] border-white/[0.08] text-white'
          }`}>
            <div className="flex items-center gap-3">
              <div className="w-10 h-10 rounded-xl bg-red-500/10 border border-red-500/20 flex items-center justify-center flex-shrink-0">
                <AlertTriangle className="w-5 h-5 text-red-400" />
              </div>
              <div>
                <h3 className="text-[15px] font-semibold">
                  {pickLang(language, {
                    vi: 'Tắt xác thực 2 lớp (2FA)?',
                    en: 'Disable Two-Factor Auth (2FA)?',
                    ja: '2段階認証 (2FA) を無効にしますか？',
                    zh: '关闭两步验证 (2FA)？',
                    ko: '2단계 인증(2FA)을 비활성화할까요?',
                  })}
                </h3>
                <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {pickLang(language, { vi: 'Tài khoản', en: 'Account', ja: 'アカウント', zh: '账号', ko: '계정' })} @{currentUser.username}
                </p>
              </div>
            </div>

            <p className={`text-xs leading-relaxed p-3 rounded-xl border ${
              isLight ? 'bg-slate-50 border-slate-200 text-slate-600' : 'bg-white/[0.025] border-white/[0.07] text-zinc-300'
            }`}>
              {pickLang(language, {
                vi: 'Khi tắt xác thực 2 lớp, tài khoản của bạn sẽ không còn được bảo vệ bởi mã từ ứng dụng Google Authenticator. Bất kỳ ai có mật khẩu đều có thể đăng nhập hoặc đặt lại mật khẩu trực tiếp.',
                en: 'Disabling 2FA removes verification codes from Google Authenticator. Anyone with your password will be able to sign in or reset your password directly.',
                ja: '2FA を無効にすると、Google Authenticator の確認コードによる保護が解除され、パスワードのみでログインやリセットが可能になります。',
                zh: '关闭两步验证后，您的账号将不再受 Google Authenticator 验证码保护，任何拥有您密码的人都可以直接登录或重置密码。',
                ko: '2FA를 비활성화하면 Google Authenticator 인증 코드 보호가 해제되어 비밀번호만으로 로그인하거나 비밀번호를 재설정할 수 있습니다.',
              })}
            </p>

            <div className={`flex items-center justify-end gap-2 pt-2 border-t ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <button
                type="button"
                onClick={() => setShowDisable2FaConfirmModal(false)}
                className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
                  isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                }`}
              >
                {pickLang(language, { vi: 'Giữ lại 2FA', en: 'Keep 2FA', ja: '2FA を維持', zh: '保留 2FA', ko: '2FA 유지' })}
              </button>
              <button
                type="button"
                onClick={handleConfirmDisable2Fa}
                className="px-4 py-2 rounded-xl text-xs font-semibold text-white bg-red-600 hover:bg-red-500 transition-colors cursor-pointer"
              >
                {pickLang(language, { vi: 'Xác nhận tắt 2FA', en: 'Disable 2FA', ja: '2FA を無効化', zh: '确认关闭 2FA', ko: '2FA 비활성화 확인' })}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 3. Modal Đổi / Reset Mật Khẩu trực tiếp */}
      {showChangePasswordModal && currentUser && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md animate-in fade-in duration-150">
          <div className={`w-full max-w-md border rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] space-y-4 ${
            isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e12] border-white/[0.08] text-white'
          }`}>
            <div className={`flex items-center justify-between border-b pb-3.5 ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <div className="flex items-center gap-3">
                <div
                  className={`w-9 h-9 rounded-xl flex items-center justify-center border shrink-0 ${
                    isLight ? 'bg-slate-100 border-slate-200 text-slate-700' : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                  }`}
                >
                  <KeyRound className="w-4 h-4" />
                </div>
                <div>
                  <h3 className="text-[15px] font-semibold">
                    {pickLang(language, {
                      vi: 'Đổi mật khẩu tài khoản',
                      en: 'Change Account Password',
                      ja: 'アカウントパスワードを変更',
                      zh: '修改账号密码',
                      ko: '계정 비밀번호 변경',
                    })}
                  </h3>
                  <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    @{currentUser.username}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setShowChangePasswordModal(false)}
                className={`w-8 h-8 rounded-lg flex items-center justify-center transition-colors cursor-pointer ${
                  isLight ? 'text-slate-400 hover:text-slate-900 hover:bg-slate-100' : 'text-zinc-500 hover:text-white hover:bg-white/[0.06]'
                }`}
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {changePasswordError && (
              <div className="p-2.5 rounded-xl bg-red-500/10 border border-red-500/25 text-red-400 text-xs flex items-center gap-1.5">
                <AlertCircle className="w-3.5 h-3.5 flex-shrink-0" />
                <span>{changePasswordError}</span>
              </div>
            )}

            {changePasswordSuccess && (
              <div className="p-2.5 rounded-xl bg-emerald-500/10 border border-emerald-500/25 text-emerald-400 text-xs flex items-center gap-1.5">
                <CheckCircle2 className="w-3.5 h-3.5 flex-shrink-0" />
                <span>{changePasswordSuccess}</span>
              </div>
            )}

            <form onSubmit={handleSaveNewPassword} className="space-y-3.5">
              {/* Chọn phương thức xác minh: Google đã liên kết / Mật khẩu hiện tại / Google Authenticator */}
              {(twoFactorEnabled || hasLinkedGoogle) && (
                <div className="space-y-1.5">
                  <label className={`text-xs font-medium block ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                    {pickLang(language, {
                      vi: 'Phương thức xác minh danh tính',
                      en: 'Identity Verification Method',
                      ja: '本人確認方法',
                      zh: '身份验证方式',
                      ko: '본인 인증 방식',
                    })}
                  </label>
                  <div className={`grid gap-2 ${twoFactorEnabled && hasLinkedGoogle ? 'grid-cols-3' : 'grid-cols-2'}`}>
                    {!requires2FaForReset && (
                      <button
                        type="button"
                        onClick={() => setChangePasswordVerifyMode('password')}
                        className={`p-2 rounded-xl text-left border text-[11px] flex items-center gap-1.5 cursor-pointer transition-colors ${
                          changePasswordVerifyMode === 'password'
                            ? (isLight ? 'bg-slate-900 border-slate-900 text-white font-semibold' : 'bg-white/[0.11] border-white/25 text-white font-semibold')
                            : (isLight ? 'bg-slate-50 border-slate-200 text-slate-600 hover:text-slate-900' : 'bg-white/[0.025] border-white/[0.08] text-zinc-400 hover:text-white')
                        }`}
                      >
                        <Lock className="w-3.5 h-3.5 shrink-0" />
                        <span className="truncate">
                          {pickLang(language, {
                            vi: 'Mật khẩu cũ',
                            en: 'Current Password',
                            ja: '現在のパスワード',
                            zh: '当前密码',
                            ko: '현재 비밀번호',
                          })}
                        </span>
                      </button>
                    )}
                    {hasLinkedGoogle && !requires2FaForReset && (
                      <button
                        type="button"
                        onClick={() => setChangePasswordVerifyMode('email_otp')}
                        className={`p-2 rounded-xl text-left border text-[11px] flex items-center gap-1.5 cursor-pointer transition-colors ${
                          changePasswordVerifyMode === 'email_otp'
                            ? (isLight ? 'bg-slate-900 border-slate-900 text-white font-semibold' : 'bg-white/[0.11] border-white/25 text-white font-semibold')
                            : (isLight ? 'bg-slate-50 border-slate-200 text-slate-600 hover:text-slate-900' : 'bg-white/[0.025] border-white/[0.08] text-zinc-400 hover:text-white')
                        }`}
                      >
                        <Mail className="w-3.5 h-3.5 shrink-0" />
                        <span className="truncate">
                          {pickLang(language, {
                            vi: 'Email OTP',
                            en: 'Email OTP',
                            ja: 'メール OTP',
                            zh: '邮箱验证码',
                            ko: '이메일 OTP',
                          })}
                        </span>
                      </button>
                    )}
                    {twoFactorEnabled && (
                      <button
                        type="button"
                        onClick={() => setChangePasswordVerifyMode('authenticator')}
                        className={`p-2 rounded-xl text-left border text-[11px] flex items-center gap-1.5 cursor-pointer transition-colors ${
                          changePasswordVerifyMode === 'authenticator'
                            ? (isLight ? 'bg-slate-900 border-slate-900 text-white font-semibold' : 'bg-white/[0.11] border-white/25 text-white font-semibold')
                            : (isLight ? 'bg-slate-50 border-slate-200 text-slate-600 hover:text-slate-900' : 'bg-white/[0.025] border-white/[0.08] text-zinc-400 hover:text-white')
                        }`}
                      >
                        <ShieldCheck className="w-3.5 h-3.5 shrink-0" />
                        <span className="truncate">2FA Authenticator</span>
                      </button>
                    )}
                  </div>
                </div>
              )}

              {/* Input xác minh */}
              {requires2FaForReset || changePasswordVerifyMode === 'authenticator' ? (
                <div>
                  <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                    {pickLang(language, {
                      vi: 'Mã xác thực Google Authenticator (6 chữ số)',
                      en: 'Google Authenticator Code (6 digits)',
                      ja: 'Google 認証コード（6桁）',
                      zh: 'Google Authenticator 验证码（6 位）',
                      ko: 'Google Authenticator 인증 코드 (6자리)',
                    })}
                  </label>
                  <input
                    type="text"
                    inputMode="numeric"
                    maxLength={6}
                    required
                    placeholder="000000"
                    value={changePasswordTotpInput}
                    onChange={(e) => setChangePasswordTotpInput(e.target.value.replace(/\D/g, '').slice(0, 6))}
                    className={`w-full py-2 px-3 font-mono tracking-widest text-center font-bold text-base rounded-xl border outline-none transition-colors ${
                      isLight
                        ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                        : 'bg-[#09090c] border-white/[0.1] text-white focus:border-white/35'
                    }`}
                  />
                </div>
              ) : changePasswordVerifyMode === 'email_otp' && hasLinkedGoogle ? (
                <div className="space-y-2.5">
                  <div
                    className={`p-3 rounded-xl border text-xs flex items-center justify-between gap-2 ${
                      isLight
                        ? 'bg-slate-50 border-slate-200 text-slate-700'
                        : 'bg-white/[0.03] border-white/[0.08] text-zinc-300'
                    }`}
                  >
                    <div className="min-w-0">
                      <div className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {pickLang(language, {
                          vi: 'Gửi mã xác minh tới Email',
                          en: 'Send verification code to Email',
                          ja: '確認コードをメールに送信',
                          zh: '发送验证码至邮箱',
                          ko: '이메일로 인증 코드 보내기',
                        })}
                      </div>
                      <div className="font-semibold truncate">{currentUser?.email || ''}</div>
                    </div>
                    <button
                      type="button"
                      disabled={changePasswordOtpSending || changePasswordOtpCooldown > 0}
                      onClick={handleSendChangePasswordOtp}
                      className={`shrink-0 px-3 py-1.5 rounded-lg text-[11px] font-semibold transition-colors cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed ${
                        isLight
                          ? 'bg-slate-900 text-white hover:bg-slate-800'
                          : 'bg-white text-black hover:bg-zinc-200'
                      }`}
                    >
                      {changePasswordOtpSending
                        ? pickLang(language, { vi: 'Đang gửi...', en: 'Sending...', ja: '送信中...', zh: '发送中...', ko: '전송 중...' })
                        : changePasswordOtpCooldown > 0
                        ? pickLang(language, {
                            vi: `Gửi lại (${changePasswordOtpCooldown}s)`,
                            en: `Resend (${changePasswordOtpCooldown}s)`,
                            ja: `再送信 (${changePasswordOtpCooldown}秒)`,
                            zh: `重发 (${changePasswordOtpCooldown}s)`,
                            ko: `재전송 (${changePasswordOtpCooldown}초)`,
                          })
                        : changePasswordOtpSent
                        ? pickLang(language, { vi: 'Gửi lại OTP', en: 'Resend OTP', ja: 'OTPを再送', zh: '重新发送', ko: 'OTP 재전송' })
                        : pickLang(language, { vi: 'Gửi mã OTP', en: 'Send OTP', ja: 'OTPを送信', zh: '发送验证码', ko: 'OTP 보내기' })}
                    </button>
                  </div>
                  <div>
                    <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                      {pickLang(language, {
                        vi: 'Mã OTP từ Email',
                        en: 'Email OTP Code',
                        ja: 'メール OTP コード',
                        zh: '邮箱验证码',
                        ko: '이메일 OTP 코드',
                      })}
                    </label>
                    <input
                      type="text"
                      inputMode="numeric"
                      maxLength={8}
                      required
                      placeholder="000000"
                      value={changePasswordOtpInput}
                      onChange={(e) => setChangePasswordOtpInput(e.target.value.replace(/\D/g, '').slice(0, 8))}
                      className={`w-full py-2 px-3 font-mono tracking-widest text-center font-bold text-base rounded-xl border outline-none transition-colors ${
                        isLight
                          ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                          : 'bg-[#09090c] border-white/[0.1] text-white focus:border-white/35'
                      }`}
                    />
                  </div>
                </div>
              ) : (
                <div>
                  <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                    {pickLang(language, {
                      vi: 'Mật khẩu hiện tại',
                      en: 'Current Password',
                      ja: '現在のパスワード',
                      zh: '当前密码',
                      ko: '현재 비밀번호',
                    })}
                  </label>
                  <input
                    type="password"
                    required
                    value={currentPasswordInput}
                    onChange={(e) => setCurrentPasswordInput(e.target.value)}
                    placeholder="••••••••••••"
                    className={`w-full px-3.5 py-2.5 text-xs rounded-xl border outline-none transition-colors ${
                      isLight
                        ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                        : 'bg-[#09090c] border-white/[0.08] text-white focus:border-white/30'
                    }`}
                  />
                </div>
              )}

              {/* Mật khẩu mới */}
              <div>
                <div className="flex items-center justify-between mb-1.5">
                  <label className={`block text-xs font-medium ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                    {pickLang(language, {
                      vi: 'Mật khẩu mới (8+ ký tự, gồm chữ và số)',
                      en: 'New Password (8+ chars, letters & numbers)',
                      ja: '新しいパスワード（8文字以上・英数字）',
                      zh: '新密码（至少 8 位，需包含字母和数字）',
                      ko: '새 비밀번호 (영문·숫자 포함 8자 이상)',
                    })}
                  </label>
                  <button
                    type="button"
                    onClick={() => setShowNewPasswordPlain(p => !p)}
                    className={`text-[11px] font-medium flex items-center gap-1 cursor-pointer transition-colors ${
                      isLight ? 'text-slate-600 hover:text-slate-900' : 'text-zinc-400 hover:text-white'
                    }`}
                  >
                    {showNewPasswordPlain ? <EyeOff className="w-3 h-3" /> : <Eye className="w-3 h-3" />}
                    <span>
                      {showNewPasswordPlain
                        ? pickLang(language, { vi: 'Ẩn', en: 'Hide', ja: '非表示', zh: '隐藏', ko: '숨기기' })
                        : pickLang(language, { vi: 'Hiện mật khẩu', en: 'Show password', ja: 'パスワードを表示', zh: '显示密码', ko: '비밀번호 표시' })}
                    </span>
                  </button>
                </div>
                <input
                  type={showNewPasswordPlain ? 'text' : 'password'}
                  required
                  minLength={8}
                  maxLength={64}
                  value={newPasswordInput}
                  onChange={(e) => setNewPasswordInput(e.target.value)}
                  placeholder={pickLang(language, {
                    vi: 'Nhập mật khẩu mới...',
                    en: 'Enter new password...',
                    ja: '新しいパスワードを入力...',
                    zh: '输入新密码...',
                    ko: '새 비밀번호 입력...',
                  })}
                  className={`w-full px-3.5 py-2.5 text-xs rounded-xl border outline-none transition-colors ${
                    isLight
                      ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                      : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
                  }`}
                />
                <PasswordStrengthMeter password={newPasswordInput} language={language} />
              </div>

              {/* Xác nhận mật khẩu mới */}
              <div>
                <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                  {pickLang(language, {
                    vi: 'Nhập lại mật khẩu mới',
                    en: 'Confirm New Password',
                    ja: '新しいパスワードを再入力',
                    zh: '再次输入新密码',
                    ko: '새 비밀번호 확인',
                  })}
                </label>
                <input
                  type={showNewPasswordPlain ? 'text' : 'password'}
                  required
                  minLength={8}
                  maxLength={64}
                  value={confirmNewPasswordInput}
                  onChange={(e) => setConfirmNewPasswordInput(e.target.value)}
                  placeholder={pickLang(language, {
                    vi: 'Xác nhận mật khẩu mới...',
                    en: 'Confirm new password...',
                    ja: '新しいパスワードを確認...',
                    zh: '确认新密码...',
                    ko: '새 비밀번호 다시 입력...',
                  })}
                  className={`w-full px-3.5 py-2.5 text-xs rounded-xl border outline-none transition-colors ${
                    isLight
                      ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                      : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
                  }`}
                />
              </div>

              <div className={`flex items-center justify-end gap-2 pt-2 border-t ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
                <button
                  type="button"
                  onClick={() => setShowChangePasswordModal(false)}
                  className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
                    isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                  }`}
                >
                  {getTranslation(language, 'common.cancel')}
                </button>
                <button
                  type="submit"
                  disabled={changePasswordLoading || !evaluatePasswordStrength(newPasswordInput, language).isValid || !confirmNewPasswordInput}
                  className={`px-5 py-2 rounded-xl text-xs font-semibold disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer ${
                    isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                  }`}
                >
                  {changePasswordLoading
                    ? pickLang(language, {
                        vi: 'Đang cập nhật...',
                        en: 'Updating...',
                        ja: '更新中...',
                        zh: '正在更新...',
                        ko: '업데이트 중...',
                      })
                    : pickLang(language, {
                        vi: 'Cập nhật mật khẩu',
                        en: 'Update Password',
                        ja: 'パスワードを更新',
                        zh: '更新密码',
                        ko: '비밀번호 업데이트',
                      })}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      <ImageCropModal
        isOpen={Boolean(pendingAvatarCrop)}
        imageSrc={pendingAvatarCrop?.src || null}
        imageFile={pendingAvatarCrop?.file || null}
        kind="avatar"
        language={language}
        accentColor={accentColor}
        onCancel={closePendingAvatarCrop}
        onApply={(croppedDataUrl) => {
          onUpdateAvatar(croppedDataUrl);
          closePendingAvatarCrop();
        }}
      />

      <ImageCropModal
        isOpen={Boolean(pendingBannerCrop)}
        imageSrc={pendingBannerCrop?.src || null}
        imageFile={pendingBannerCrop?.file || null}
        kind="banner"
        language={language}
        accentColor={accentColor}
        onCancel={closePendingBannerCrop}
        onApply={(croppedDataUrl, localFullResDataUrl) => {
          onUpdateBanner?.(croppedDataUrl, undefined, localFullResDataUrl);
          closePendingBannerCrop();
        }}
      />

      {showEditMediaModal && currentUser && (
        <div
          className="fixed inset-0 z-[150] flex items-center justify-center bg-black/75 backdrop-blur-sm p-4"
          onClick={closeEditMediaModal}
        >
          <div
            className={`w-full max-w-[440px] rounded-2xl border p-5 sm:p-6 shadow-2xl space-y-4 ${
              isLight
                ? 'bg-[#f4f2ec] border-black/[0.08] text-[#1c1917]'
                : 'bg-[#111114] border-white/[0.1] text-white'
            }`}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-start justify-between gap-3">
              <div className="flex items-center gap-2.5">
                <div
                  className={`w-9 h-9 rounded-xl flex items-center justify-center border shrink-0 ${
                    isLight
                      ? 'bg-black/[0.04] border-black/[0.08] text-[#1c1917]'
                      : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                  }`}
                >
                  <Edit3 className="w-4 h-4" />
                </div>
                <div>
                  <h3 className="text-sm font-semibold">
                    {pickLang(language, {
                      vi: 'Chỉnh sửa ảnh hồ sơ',
                      en: 'Edit Profile Media',
                      ja: 'プロフィール画像を編集',
                      zh: '编辑个人资料图片',
                      ko: '프로필 이미지 편집',
                    })}
                  </h3>
                  <p className={`text-xs ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                    {pickLang(language, {
                      vi: 'Cắt hoặc xóa ảnh đại diện & ảnh bìa',
                      en: 'Crop or remove your avatar & banner',
                      ja: 'アバターとバナーの切り抜き・削除',
                      zh: '裁剪或移除头像和横幅',
                      ko: '아바타 및 배너 자르기 또는 삭제',
                    })}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={closeEditMediaModal}
                aria-label="Close"
                className={`w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer transition-colors ${
                  isLight ? 'text-stone-500 hover:bg-black/[0.05]' : 'text-zinc-400 hover:bg-white/[0.06] hover:text-white'
                }`}
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {/* Avatar Crop & Delete Section */}
            <div
              className={`rounded-xl border p-3.5 space-y-3 ${
                isLight
                  ? 'bg-black/[0.03] border-black/[0.08]'
                  : 'bg-white/[0.03] border-white/[0.08]'
              }`}
            >
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-3 min-w-0">
                  <div
                    className={`w-12 h-12 rounded-full overflow-hidden shrink-0 ring-2 flex items-center justify-center text-white font-bold text-lg ${
                      isLight ? 'ring-white' : 'ring-white/15'
                    }`}
                    style={{
                      background: resolvedUserAvatar
                        ? '#111115'
                        : `linear-gradient(135deg, ${accentColor} 0%, #111115 100%)`,
                    }}
                  >
                    {resolvedUserAvatar ? (
                      <img src={resolvedUserAvatar} alt="Avatar" className="w-full h-full object-cover" />
                    ) : (
                      <span>{currentUser.display_name.charAt(0).toUpperCase()}</span>
                    )}
                  </div>
                  <div className="min-w-0">
                    <p className="text-xs font-semibold">
                      {pickLang(language, { vi: 'Ảnh đại diện', en: 'Avatar', ja: 'アバター', zh: '头像', ko: '아바타' })}
                    </p>
                    <p className={`text-[11px] truncate ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                      {pickLang(language, {
                        vi: 'Di chuột vào ảnh đại diện để tải ảnh mới',
                        en: 'Hover avatar to upload a new photo',
                        ja: 'アバターにカーソルを合わせて変更',
                        zh: '悬停头像即可上传新图片',
                        ko: '아바타에 마우스를 올려 새 사진 업로드',
                      })}
                    </p>
                  </div>
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  disabled={!currentUser.avatar || currentUser.avatar.startsWith('data:image/svg+xml')}
                  onClick={() => {
                    const src = currentUser.avatar || '';
                    if (!src) return;
                    closeEditMediaModal();
                    setPendingAvatarCrop({ src, isObjectUrl: false });
                  }}
                  className={`${btnSecondaryCls} flex items-center gap-1.5 disabled:opacity-45 disabled:cursor-not-allowed`}
                >
                  <Crop className="w-3.5 h-3.5" />
                  <span>{pickLang(language, { vi: 'Cắt ảnh', en: 'Crop', ja: '切り抜き', zh: '裁剪', ko: '자르기' })}</span>
                </button>

                <button
                  type="button"
                  onClick={() => setShowAvatarDeleteChoices((prev) => !prev)}
                  className={`px-3 py-1.5 rounded-lg text-xs font-medium border flex items-center gap-1.5 cursor-pointer transition-colors ${
                    isLight
                      ? 'bg-rose-50 hover:bg-rose-100 border-rose-200 text-rose-700'
                      : 'bg-rose-500/10 hover:bg-rose-500/20 border-rose-500/25 text-rose-400'
                  }`}
                >
                  <Trash2 className="w-3.5 h-3.5" />
                  <span>{pickLang(language, { vi: 'Xóa', en: 'Remove', ja: '削除', zh: '删除', ko: '삭제' })}</span>
                </button>
              </div>

              {showAvatarDeleteChoices && (
                <div className={`pt-2.5 border-t space-y-2 ${dividerCls}`}>
                  <p className={`text-[11px] font-medium ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                    {pickLang(language, {
                      vi: 'Chọn ảnh đại diện thay thế:',
                      en: 'Choose replacement avatar:',
                      ja: '削除後のアバターを選択:',
                      zh: '选择替代头像:',
                      ko: '대체 아바타 선택:',
                    })}
                  </p>
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        handleClearAvatar();
                        closeEditMediaModal();
                      }}
                      className={`${btnSecondaryCls} flex items-center gap-2 justify-start text-left`}
                    >
                      <span
                        className="w-5 h-5 rounded-full shrink-0 flex items-center justify-center text-[10px] font-bold text-white"
                        style={{ backgroundColor: accentColor }}
                      >
                        {currentUser.display_name.charAt(0).toUpperCase()}
                      </span>
                      <span className="truncate">
                        {pickLang(language, {
                          vi: 'Avatar chữ mặc định',
                          en: 'Letter Avatar',
                          ja: '文字アバター',
                          zh: '默认文字头像',
                          ko: '기본 글자 아바타',
                        })}
                      </span>
                    </button>

                    <button
                      type="button"
                      disabled={isSyncingGoogleAvatar}
                      onClick={async () => {
                        await handleSyncGoogleAvatar();
                        closeEditMediaModal();
                      }}
                      className={`${btnSecondaryCls} flex items-center gap-2 justify-start text-left disabled:opacity-60`}
                    >
                      <RefreshCw className={`w-3.5 h-3.5 shrink-0 ${isSyncingGoogleAvatar ? 'animate-spin' : ''}`} />
                      <span className="truncate">
                        {isSyncingGoogleAvatar
                          ? pickLang(language, { vi: 'Đang lấy...', en: 'Fetching...', ja: '取得中...', zh: '获取中...', ko: '가져오는 중...' })
                          : pickLang(language, {
                              vi: 'Dùng ảnh Google',
                              en: 'Use Google Photo',
                              ja: 'Google写真を使う',
                              zh: '使用 Google 头像',
                              ko: 'Google 사진 사용',
                            })}
                      </span>
                    </button>
                  </div>
                </div>
              )}
            </div>

            {/* Banner Crop & Delete Section */}
            <div
              className={`rounded-xl border p-3.5 space-y-3 ${
                isLight
                  ? 'bg-black/[0.03] border-black/[0.08]'
                  : 'bg-white/[0.03] border-white/[0.08]'
              }`}
            >
              <div className="flex items-center justify-between gap-2">
                <div>
                  <p className="text-xs font-semibold">
                    {pickLang(language, { vi: 'Ảnh bìa (3:1)', en: 'Banner (3:1)', ja: 'バナー (3:1)', zh: '横幅 (3:1)', ko: '배너 (3:1)' })}
                  </p>
                  <p className={`text-[11px] ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                    {profileBanner
                      ? pickLang(language, {
                          vi: 'Cắt lại vùng hiển thị hoặc gỡ ảnh bìa',
                          en: 'Adjust crop area or remove banner image',
                          ja: '表示範囲の調整またはバナーの削除',
                          zh: '调整裁剪区域或移除横幅图片',
                          ko: '표시 영역 자르기 또는 배너 삭제',
                        })
                      : pickLang(language, {
                          vi: 'Chưa có ảnh bìa — di chuột vào ảnh bìa để tải lên',
                          en: 'No banner yet — hover the banner to upload one',
                          ja: 'バナー未設定 — バナーにカーソルを合わせてアップロード',
                          zh: '暂无横幅 — 悬停横幅即可上传',
                          ko: '배너 없음 — 배너에 마우스를 올려 업로드',
                        })}
                  </p>
                </div>
              </div>

              {profileBanner && (
                <div className="w-full aspect-[3/1] rounded-lg overflow-hidden border border-black/10 bg-[#0c0d12]">
                  <img src={profileBanner} alt="Banner preview" className="w-full h-full object-cover" />
                </div>
              )}

              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  disabled={!profileBanner}
                  onClick={() => {
                    if (!profileBanner) return;
                    closeEditMediaModal();
                    setPendingBannerCrop({ src: profileBanner, isObjectUrl: false });
                  }}
                  className={`${btnSecondaryCls} flex items-center gap-1.5 disabled:opacity-45 disabled:cursor-not-allowed`}
                >
                  <Crop className="w-3.5 h-3.5" />
                  <span>{pickLang(language, { vi: 'Cắt ảnh bìa', en: 'Crop Banner', ja: 'バナーを切り抜き', zh: '裁剪横幅', ko: '배너 자르기' })}</span>
                </button>

                {profileBanner && (
                  <button
                    type="button"
                    onClick={() => {
                      handleClearBanner();
                      closeEditMediaModal();
                    }}
                    className={`px-3 py-1.5 rounded-lg text-xs font-medium border flex items-center gap-1.5 cursor-pointer transition-colors ${
                      isLight
                        ? 'bg-rose-50 hover:bg-rose-100 border-rose-200 text-rose-700'
                        : 'bg-rose-500/10 hover:bg-rose-500/20 border-rose-500/25 text-rose-400'
                    }`}
                  >
                    <Trash2 className="w-3.5 h-3.5" />
                    <span>{pickLang(language, { vi: 'Xóa ảnh bìa', en: 'Remove Banner', ja: 'バナーを削除', zh: '删除横幅', ko: '배너 삭제' })}</span>
                  </button>
                )}
              </div>
            </div>
          </div>
        </div>
      )}

      {showClearCacheModal && (
        <div
          className="fixed inset-0 z-[150] flex items-center justify-center bg-black/75 backdrop-blur-sm p-4"
          onClick={() => {
            if (!isClearingCache) setShowClearCacheModal(false);
          }}
        >
          <div
            className={`w-full max-w-[400px] rounded-2xl border p-5 sm:p-6 shadow-2xl space-y-4 ${
              isLight
                ? 'bg-[#f4f2ec] border-black/[0.08] text-[#1c1917]'
                : 'bg-[#111114] border-white/[0.1] text-white'
            }`}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-start justify-between gap-3">
              <div className="flex items-center gap-2.5">
                <div
                  className={`w-9 h-9 rounded-xl flex items-center justify-center border shrink-0 ${
                    isLight
                      ? 'bg-black/[0.04] border-black/[0.08] text-[#1c1917]'
                      : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                  }`}
                >
                  <Trash2 className="w-4 h-4" />
                </div>
                <div>
                  <h3 className="text-sm font-semibold">
                    {pickLang(language, {
                      vi: 'Xác nhận dọn cache',
                      en: 'Confirm Clear Cache',
                      ja: 'キャッシュ削除の確認',
                      zh: '确认清理缓存',
                      ko: '캐시 지우기 확인',
                    })}
                  </h3>
                  <p className={`text-xs ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                    {pickLang(language, {
                      vi: 'Giải phóng bộ nhớ đệm tạm thời',
                      en: 'Free temporary app cache',
                      ja: '一時アプリキャッシュを解放',
                      zh: '释放临时应用缓存空间',
                      ko: '임시 앱 캐시 공간 확보',
                    })}
                  </p>
                </div>
              </div>
              <button
                type="button"
                disabled={isClearingCache}
                onClick={() => setShowClearCacheModal(false)}
                aria-label="Close"
                className={`w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer transition-colors ${
                  isLight ? 'text-stone-500 hover:bg-black/[0.05]' : 'text-zinc-400 hover:bg-white/[0.06] hover:text-white'
                }`}
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div
              className={`rounded-xl border p-3.5 text-xs leading-relaxed space-y-1.5 ${
                isLight
                  ? 'bg-black/[0.03] border-black/[0.08] text-[#44403c]'
                  : 'bg-white/[0.03] border-white/[0.08] text-zinc-300'
              }`}
            >
              <p>
                {pickLang(language, {
                  vi: 'Hệ thống sẽ xóa dữ liệu đệm tạm thời (cache ảnh đại diện, gợi ý/tìm kiếm và tệp cập nhật cũ).',
                  en: 'This will remove temporary cache entries (avatar cache, search/stream hints, and old update files).',
                  ja: 'アバターキャッシュ、検索・再生ヒント、古い更新ファイルなどの一時キャッシュを削除します。',
                  zh: '系统将删除临时缓存数据（头像缓存、搜索/播放缓存及旧更新文件）。',
                  ko: '아바타 캐시, 검색/스트리밍 힌트, 오래된 업데이트 파일 등 임시 캐시를 삭제합니다.',
                })}
              </p>
              <p className="font-medium">
                {pickLang(language, {
                  vi: 'Không ảnh hưởng đến tài khoản, album, bài hát yêu thích, cài đặt hay nhạc đã tải xuống.',
                  en: 'Your accounts, albums, favorites, settings, and downloaded offline music will NOT be affected.',
                  ja: 'アカウント、アルバム、お気に入り、設定、オフライン保存した音楽には一切影響しません。',
                  zh: '不会影响您的账号、专辑、收藏歌曲、应用设置或已下载的本地音乐。',
                  ko: '계정, 앨범, 즐겨찾기, 설정 및 오프라인 저장 음악에는 영향을 주지 않습니다.',
                })}
              </p>
            </div>

            <div className="flex items-center justify-end gap-2 pt-1">
              <button
                type="button"
                disabled={isClearingCache}
                onClick={() => setShowClearCacheModal(false)}
                className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer transition-colors ${
                  isLight
                    ? 'bg-black/[0.06] hover:bg-black/[0.1] text-[#1c1917]'
                    : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                }`}
              >
                {getTranslation(language, 'common.cancel')}
              </button>
              <button
                type="button"
                disabled={isClearingCache}
                onClick={handleConfirmClearCache}
                className={`px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer transition-colors disabled:opacity-50 ${
                  isLight ? 'bg-[#1c1917] hover:bg-[#292524] text-[#f4f2ec]' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                }`}
              >
                {isClearingCache
                  ? pickLang(language, {
                      vi: 'Đang dọn...',
                      en: 'Clearing...',
                      ja: '削除中...',
                      zh: '正在清理...',
                      ko: '정리 중...',
                    })
                  : pickLang(language, {
                      vi: 'Dọn cache ngay',
                      en: 'Clear Cache',
                      ja: 'キャッシュを削除',
                      zh: '立即清理',
                      ko: '캐시 지우기',
                    })}
              </button>
            </div>
          </div>
        </div>
      )}

      {accountActionModal && currentUser && (
        <div
          className="fixed inset-0 z-[150] flex items-center justify-center bg-black/75 backdrop-blur-sm p-4"
          onClick={() => {
            if (!accountActionLoading) setAccountActionModal(null);
          }}
        >
          <div
            className={`w-full max-w-[400px] rounded-2xl border p-5 sm:p-6 shadow-2xl space-y-4 ${
              isLight
                ? 'bg-[#f4f2ec] border-black/[0.08] text-[#1c1917]'
                : 'bg-[#111114] border-white/[0.1] text-white'
            }`}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-start justify-between gap-3">
              <div className="flex items-center gap-2.5">
                <div
                  className={`w-9 h-9 rounded-xl flex items-center justify-center border shrink-0 ${
                    accountActionModal === 'delete'
                      ? isLight
                        ? 'bg-rose-50 border-rose-200 text-rose-700'
                        : 'bg-rose-500/10 border-rose-500/25 text-rose-400'
                      : isLight
                      ? 'bg-black/[0.04] border-black/[0.08] text-[#1c1917]'
                      : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
                  }`}
                >
                  {accountActionModal === 'delete' ? (
                    <AlertTriangle className="w-4 h-4" />
                  ) : (
                    <LogOut className="w-4 h-4" />
                  )}
                </div>
                <div>
                  <h3 className="text-sm font-semibold">
                    {accountActionModal === 'pause'
                      ? pickLang(language, {
                          vi: 'Tạm dừng tài khoản',
                          en: 'Pause Account',
                          ja: 'アカウントを一時停止',
                          zh: '停用账号',
                          ko: '계정 일시중지',
                        })
                      : pickLang(language, {
                          vi: 'Xóa tài khoản vĩnh viễn',
                          en: 'Delete Account Permanently',
                          ja: 'アカウントを完全に削除',
                          zh: '永久删除账号',
                          ko: '계정 영구 삭제',
                        })}
                  </h3>
                  <p className={`text-xs ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                    @{currentUser.username}
                  </p>
                </div>
              </div>
              <button
                type="button"
                disabled={accountActionLoading}
                onClick={() => setAccountActionModal(null)}
                aria-label="Close"
                className={`w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer transition-colors ${
                  isLight ? 'text-stone-500 hover:bg-black/[0.05]' : 'text-zinc-400 hover:bg-white/[0.06] hover:text-white'
                }`}
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {accountActionModal === 'pause' ? (
              <ul className={`text-xs space-y-1.5 pl-4 list-disc leading-relaxed ${isLight ? 'text-[#44403c]' : 'text-zinc-300'}`}>
                <li>
                  {pickLang(language, {
                    vi: 'Đăng xuất và xóa mật khẩu lưu nhanh khỏi thiết bị này để đảm bảo riêng tư.',
                    en: 'Signs out and clears any quick-login password saved on this device.',
                    ja: 'このデバイスからサインアウトし、保存されたクイックログイン用パスワードを消去します。',
                    zh: '退出登录并清除保存在此设备上的快捷登录密码，保护隐私安全。',
                    ko: '이 기기에서 로그아웃하고 저장된 빠른 로그인 비밀번호를 삭제합니다.',
                  })}
                </li>
                <li>
                  {pickLang(language, {
                    vi: 'Giữ nguyên toàn bộ album, yêu thích và máy chủ; đăng nhập lại bằng Google hoặc mật khẩu để mở lại.',
                    en: 'Keeps all albums, favorites, and servers safe; sign in again with Google or your password to reactivate.',
                    ja: 'アルバム、お気に入り、サーバーはすべて保護され、Google またはパスワードで再ログインすれば復元できます。',
                    zh: '保留所有专辑、收藏和服务器；随时使用 Google 或密码重新登录即可恢复。',
                    ko: '모든 앨범, 즐겨찾기, 서버가 안전하게 유지되며 Google 또는 비밀번호로 다시 로그인해 복구할 수 있습니다.',
                  })}
                </li>
              </ul>
            ) : (
              <div className="space-y-3">
                <p className={`text-xs leading-relaxed ${isLight ? 'text-[#44403c]' : 'text-zinc-300'}`}>
                  {pickLang(language, {
                    vi: 'Hành động này sẽ xóa vĩnh viễn hồ sơ, album, danh sách yêu thích, lịch sử nghe và dữ liệu đồng bộ trên Cloud lẫn thiết bị này.',
                    en: 'This will permanently erase your profile, albums, favorites, listening history, and synced data on both Cloud and this device.',
                    ja: 'プロフィール、アルバム、お気に入り、再生履歴、クラウドおよび本デバイス上の同期データがすべて永久に削除されます。',
                    zh: '此操作将永久清除云端和本设备上的个人资料、专辑、收藏、收听历史及同步数据。',
                    ko: '이 작업은 클라우드와 이 기기에서 프로필, 앨범, 즐겨찾기, 청취 기록 및 동기화 데이터를 영구적으로 삭제합니다.',
                  })}
                </p>
                <div>
                  <label className={`block text-[11px] font-medium mb-1.5 ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                    {pickLang(language, {
                      vi: `Nhập "${currentUser.username}" để xác nhận xóa:`,
                      en: `Type "${currentUser.username}" to confirm deletion:`,
                      ja: `削除を確認するには「${currentUser.username}」と入力してください:`,
                      zh: `输入“${currentUser.username}”以确认删除：`,
                      ko: `삭제를 확인하려면 "${currentUser.username}"을(를) 입력하세요:`,
                    })}
                  </label>
                  <input
                    type="text"
                    autoFocus
                    value={deleteConfirmInput}
                    onChange={(e) => {
                      setDeleteConfirmInput(e.target.value);
                      if (accountActionError) setAccountActionError(null);
                    }}
                    placeholder={currentUser.username}
                    className={`w-full px-3 py-2 rounded-xl text-xs border outline-none transition-colors ${
                      isLight
                        ? 'bg-[#ece9e2] border-black/[0.12] text-[#1c1917] placeholder:text-stone-400 focus:border-stone-600'
                        : 'bg-[#09090c] border-white/[0.1] text-white placeholder:text-zinc-600 focus:border-white/30'
                    }`}
                  />
                </div>
              </div>
            )}

            {accountActionError && (
              <div className="p-2.5 rounded-xl bg-rose-500/10 border border-rose-500/25 text-rose-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 shrink-0 mt-0.5" />
                <span>{accountActionError}</span>
              </div>
            )}

            <form onSubmit={handleConfirmAccountAction} className="flex items-center justify-end gap-2 pt-1">
              <button
                type="button"
                disabled={accountActionLoading}
                onClick={() => setAccountActionModal(null)}
                className={`px-4 py-2 rounded-xl text-xs font-medium cursor-pointer transition-colors ${
                  isLight
                    ? 'bg-black/[0.06] hover:bg-black/[0.1] text-[#1c1917]'
                    : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                }`}
              >
                {getTranslation(language, 'common.cancel')}
              </button>
              {accountActionModal === 'pause' ? (
                <button
                  type="submit"
                  disabled={accountActionLoading}
                  className={`px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer transition-colors disabled:opacity-50 ${
                    isLight ? 'bg-[#1c1917] hover:bg-[#292524] text-[#f4f2ec]' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
                  }`}
                >
                  {accountActionLoading
                    ? pickLang(language, {
                        vi: 'Đang xử lý...',
                        en: 'Pausing...',
                        ja: '処理中...',
                        zh: '正在处理...',
                        ko: '처리 중...',
                      })
                    : pickLang(language, {
                        vi: 'Xác nhận tạm dừng',
                        en: 'Confirm Pause',
                        ja: '一時停止を確認',
                        zh: '确认停用',
                        ko: '일시중지 확인',
                      })}
                </button>
              ) : (
                <button
                  type="submit"
                  disabled={accountActionLoading || !matchesDeleteConfirmation(deleteConfirmInput, currentUser.username)}
                  className="px-4 py-2 rounded-xl text-xs font-semibold bg-rose-600 hover:bg-rose-500 text-white cursor-pointer transition-colors disabled:opacity-40 disabled:cursor-not-allowed"
                >
                  {accountActionLoading
                    ? pickLang(language, {
                        vi: 'Đang xóa...',
                        en: 'Deleting...',
                        ja: '削除中...',
                        zh: '正在删除...',
                        ko: '삭제 중...',
                      })
                    : pickLang(language, {
                        vi: 'Xóa vĩnh viễn',
                        en: 'Delete Permanently',
                        ja: '完全に削除',
                        zh: '永久删除',
                        ko: '영구 삭제',
                      })}
                </button>
              )}
            </form>
          </div>
        </div>
      )}

      {showBugTicketModal && (
        <div
          className="fixed inset-0 z-[120] flex items-center justify-center bg-black/80 backdrop-blur-md p-4 animate-fadeIn"
          onClick={() => !ticketSubmitting && setShowBugTicketModal(false)}
        >
          <div
            className={`w-full max-w-xl rounded-2xl border overflow-hidden shadow-[0_28px_80px_rgba(0,0,0,0.85)] animate-scaleUp flex flex-col max-h-[90vh] ${
              isLight
                ? 'bg-white border-slate-200/90 text-slate-900'
                : 'bg-[#0b0b10]/95 backdrop-blur-2xl border-white/[0.1] text-white'
            }`}
            onClick={(e) => e.stopPropagation()}
            onPaste={handleTicketDescriptionPaste}
          >
            {/* Top accent hairline */}
            <div
              className="h-[2px] w-full shrink-0"
              style={{ background: `linear-gradient(90deg, transparent, ${accentColor}, transparent)` }}
            />

            {/* Header */}
            <div
              className={`px-6 py-4 border-b flex items-start justify-between gap-3 shrink-0 ${
                isLight ? 'border-slate-200 bg-slate-50/70' : 'border-white/[0.08] bg-white/[0.02]'
              }`}
              style={
                !isLight
                  ? { background: `radial-gradient(ellipse at top left, ${accentColor}16, transparent 65%)` }
                  : undefined
              }
            >
              <div className="flex items-start gap-3 min-w-0">
                <div
                  className="w-10 h-10 rounded-xl border flex items-center justify-center shrink-0 mt-0.5"
                  style={{
                    backgroundColor: `${accentColor}1f`,
                    borderColor: `${accentColor}40`,
                    color: accentColor,
                  }}
                >
                  <Mail className="w-4 h-4" />
                </div>
                <div className="min-w-0 space-y-1">
                  <span
                    className="block text-[10px] font-mono uppercase tracking-[0.14em] font-semibold"
                    style={{ color: accentColor }}
                  >
                    SPYTIFY SUPPORT DESK
                  </span>
                  <h3 className="text-base font-bold tracking-tight truncate">
                    {pickLang(language, {
                      vi: 'Trung tâm Hỗ trợ & Báo lỗi',
                      en: 'Support & Bug Report Desk',
                      ja: 'サポート・不具合報告デスク',
                      zh: '支持与问题反馈中心',
                      ko: '지원 및 버그 신고 데스크',
                    })}
                  </h3>
                  <div className="flex flex-wrap items-center gap-1.5 pt-0.5">
                    <span
                      className={`inline-flex items-center gap-1.5 px-2 py-0.5 rounded-full text-[11px] font-mono border ${
                        isLight
                          ? 'bg-slate-100 border-slate-200 text-slate-700'
                          : 'bg-white/[0.04] border-white/[0.08] text-zinc-300'
                      }`}
                    >
                      <span className="w-1.5 h-1.5 rounded-full bg-emerald-400 shrink-0" />
                      <span>{DEVELOPER_SUPPORT_EMAIL}</span>
                    </span>
                    <span className={`text-[11px] font-mono ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                      • v{CURRENT_VERSION}
                    </span>
                  </div>
                </div>
              </div>
              <button
                type="button"
                disabled={ticketSubmitting}
                onClick={() => setShowBugTicketModal(false)}
                className={`w-8 h-8 rounded-xl flex items-center justify-center transition-colors cursor-pointer shrink-0 ${
                  isLight
                    ? 'text-slate-400 hover:text-slate-900 hover:bg-slate-200/70'
                    : 'text-zinc-500 hover:text-white hover:bg-white/[0.08]'
                }`}
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="p-6 overflow-y-auto custom-scrollbar">
              {ticketResult ? (
                <div className="space-y-4">
                  <div className="flex flex-col items-center text-center space-y-2 pt-1">
                    <div className="w-12 h-12 rounded-2xl bg-emerald-500/15 border border-emerald-500/30 text-emerald-400 flex items-center justify-center">
                      <CheckCircle2 className="w-6 h-6" />
                    </div>
                    <h4 className="text-base font-bold tracking-tight">
                      {pickLang(language, {
                        vi: 'Đã tiếp nhận yêu cầu hỗ trợ',
                        en: 'Support Ticket Received',
                        ja: 'サポートチケットを受け付けました',
                        zh: '已收到您的支持工单',
                        ko: '지원 티켓이 접수되었습니다',
                      })}
                    </h4>
                  </div>

                  <div
                    className={`rounded-xl border p-4 space-y-3 text-xs ${
                      isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.03] border-white/[0.08]'
                    }`}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className={isLight ? 'text-slate-500' : 'text-zinc-400'}>
                        {pickLang(language, {
                          vi: 'Mã Ticket',
                          en: 'Ticket ID',
                          ja: 'チケットID',
                          zh: '工单编号',
                          ko: '티켓 ID',
                        })}
                      </span>
                      <div className="flex items-center gap-1.5">
                        <span
                          className={`px-2 py-0.5 rounded-md font-mono font-semibold border ${
                            isLight
                              ? 'bg-white border-slate-200 text-slate-900'
                              : 'bg-black/40 border-white/[0.1] text-white'
                          }`}
                        >
                          {ticketResult.ticketId}
                        </span>
                        <button
                          type="button"
                          onClick={() => handleCopyContactItem('ticket_id', ticketResult.ticketId)}
                          className={`${btnSecondaryCls} px-2 py-1 flex items-center gap-1`}
                        >
                          {copiedContactItem === 'ticket_id' ? (
                            <>
                              <CheckCheck className="w-3.5 h-3.5 text-emerald-400" />
                              <span>
                                {pickLang(language, {
                                  vi: 'Đã chép',
                                  en: 'Copied',
                                  ja: 'コピー済み',
                                  zh: '已复制',
                                  ko: '복사됨',
                                })}
                              </span>
                            </>
                          ) : (
                            <>
                              <Copy className="w-3.5 h-3.5" />
                              <span>
                                {pickLang(language, {
                                  vi: 'Chép',
                                  en: 'Copy',
                                  ja: 'コピー',
                                  zh: '复制',
                                  ko: '복사',
                                })}
                              </span>
                            </>
                          )}
                        </button>
                      </div>
                    </div>

                    <div className="flex items-center justify-between gap-2">
                      <span className={isLight ? 'text-slate-500' : 'text-zinc-400'}>
                        {pickLang(language, {
                          vi: 'Hộp thư tiếp nhận',
                          en: 'Recipient Inbox',
                          ja: '送信先メール',
                          zh: '接收邮箱',
                          ko: '수신 이메일',
                        })}
                      </span>
                      <span className="font-mono font-medium">{ticketResult.supportEmail}</span>
                    </div>

                    <div className="flex items-center justify-between gap-2">
                      <span className={isLight ? 'text-slate-500' : 'text-zinc-400'}>
                        {pickLang(language, {
                          vi: 'Trạng thái',
                          en: 'Delivery Status',
                          ja: '送信ステータス',
                          zh: '发送状态',
                          ko: '전송 상태',
                        })}
                      </span>
                      {ticketResult.emailSent ? (
                        <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-[11px] font-medium bg-emerald-500/15 border border-emerald-500/30 text-emerald-400">
                          <span className="w-1.5 h-1.5 rounded-full bg-emerald-400" />
                          {pickLang(language, {
                            vi: 'Đã chuyển tới email',
                            en: 'Delivered to Email',
                            ja: 'メール送信済み',
                            zh: '已发送至邮箱',
                            ko: '이메일 전송 완료',
                          })}
                        </span>
                      ) : (
                        <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-[11px] font-medium bg-amber-500/15 border border-amber-500/30 text-amber-400">
                          <span className="w-1.5 h-1.5 rounded-full bg-amber-400" />
                          {pickLang(language, {
                            vi: 'Đã lưu trên máy chủ',
                            en: 'Saved on Server',
                            ja: 'サーバーに保存済み',
                            zh: '已保存至服务器',
                            ko: '서버에 저장됨',
                          })}
                        </span>
                      )}
                    </div>

                    <p
                      className={`pt-2 border-t leading-relaxed ${
                        isLight ? 'border-slate-200 text-slate-600' : 'border-white/[0.08] text-zinc-400'
                      }`}
                    >
                      {ticketResult.emailSent
                        ? pickLang(language, {
                            vi: `Hệ thống đã tự động chuyển chi tiết ticket qua email tới ${ticketResult.supportEmail} (Reply-To gắn theo email của bạn).`,
                            en: `Details have been emailed directly to ${ticketResult.supportEmail} with your email as Reply-To.`,
                            ja: `詳細は ${ticketResult.supportEmail} 宛にメール送信されました（返信先にあなたのメールを設定）。`,
                            zh: `工单详情已自动发送邮件至 ${ticketResult.supportEmail}，并已附带您的回复邮箱。`,
                            ko: `세부 내용이 ${ticketResult.supportEmail}로 자동 이메일 전송되었습니다 (회신 주소: 귀하의 이메일).`,
                          })
                        : pickLang(language, {
                            vi: `Ticket đã được lưu trên hệ thống. Bấm nút bên dưới nếu muốn gửi bản sao ngay qua ứng dụng Mail tới ${ticketResult.supportEmail}.`,
                            en: `Ticket saved on the server. Click below if you also want to send via your Mail app to ${ticketResult.supportEmail}.`,
                            ja: `チケットはサーバーに保存されました。メールアプリから ${ticketResult.supportEmail} 宛にコピーを送ることもできます。`,
                            zh: `工单已保存至服务器。您也可以点击下方按钮通过邮件应用将副本发送至 ${ticketResult.supportEmail}。`,
                            ko: `티켓이 서버에 저장되었습니다. 아래 버튼으로 메일 앱에서 ${ticketResult.supportEmail}로 사본을 보낼 수도 있습니다.`,
                          })}
                    </p>
                  </div>

                  <div className="flex items-center justify-end gap-2 pt-1">
                    {!ticketResult.emailSent && (
                      <button
                        type="button"
                        onClick={() => handleOpenContactUrl(buildTicketMailtoUrl())}
                        className={`${btnSecondaryCls} flex items-center gap-1.5`}
                      >
                        <Mail className="w-3.5 h-3.5" />
                        <span>
                          {pickLang(language, {
                            vi: 'Mở ứng dụng Mail',
                            en: 'Open Mail App',
                            ja: 'メールアプリを開く',
                            zh: '打开邮件应用',
                            ko: '메일 앱 열기',
                          })}
                        </span>
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={() => setShowBugTicketModal(false)}
                      style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                      className="px-4 py-2 rounded-xl text-xs font-semibold cursor-pointer transition-opacity hover:opacity-90"
                    >
                      {pickLang(language, { vi: 'Hoàn tất', en: 'Done', ja: '完了', zh: '完成', ko: '완료' })}
                    </button>
                  </div>
                </div>
              ) : (
                <form onSubmit={handleSubmitBugTicket} className="space-y-4">
                  {ticketError && (
                    <div className="p-3 rounded-xl bg-red-500/10 border border-red-500/25 text-red-400 text-xs flex items-start gap-2">
                      <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
                      <span>{ticketError}</span>
                    </div>
                  )}

                  {/* Category Dropdown List */}
                  <div className="space-y-1.5">
                    <label className={`block text-xs font-semibold ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                      {pickLang(language, {
                        vi: 'Phân loại vấn đề',
                        en: 'Issue Category',
                        ja: '問題カテゴリ',
                        zh: '问题分类',
                        ko: '문의 유형',
                      })}
                    </label>
                    {(() => {
                      const ticketCategoryOptions: {
                        value: SupportTicketCategory;
                        Icon: typeof Wrench;
                        label: string;
                        desc: string;
                      }[] = [
                        {
                          value: 'bug',
                          Icon: Wrench,
                          label: pickLang(language, {
                            vi: 'Lỗi phát nhạc / App',
                            en: 'Playback / App Bug',
                            ja: '再生・アプリ不具合',
                            zh: '播放 / 应用错误',
                            ko: '재생 / 앱 오류',
                          }),
                          desc: pickLang(language, {
                            vi: 'Lỗi phát nhạc, tải file hoặc giao diện',
                            en: 'Audio playback, local scan, or UI issue',
                            ja: '再生やスキャン、画面表示の不具合',
                            zh: '音频播放、本地扫描或界面异常',
                            ko: '재생, 로컬 스캔 또는 UI 문제',
                          }),
                        },
                        {
                          value: 'account',
                          Icon: KeyRound,
                          label: pickLang(language, {
                            vi: 'Tài khoản / OTP / 2FA',
                            en: 'Account / OTP / 2FA',
                            ja: 'アカウント / OTP',
                            zh: '账号 / 验证码 / 2FA',
                            ko: '계정 / OTP / 2FA',
                          }),
                          desc: pickLang(language, {
                            vi: 'Đăng nhập, đổi mật khẩu, OTP & 2FA',
                            en: 'Sign-in, password reset, OTP, or 2FA',
                            ja: 'ログイン・パスワード再設定・2FA',
                            zh: '登录、重置密码、验证码或 2FA',
                            ko: '로그인, 비밀번호 변경, OTP 및 2FA',
                          }),
                        },
                        {
                          value: 'security',
                          Icon: Shield,
                          label: pickLang(language, {
                            vi: 'Báo cáo bảo mật',
                            en: 'Security Report',
                            ja: 'セキュリティ報告',
                            zh: '安全问题反馈',
                            ko: '보안 문제 신고',
                          }),
                          desc: pickLang(language, {
                            vi: 'Lỗ hổng bảo mật hoặc quyền riêng tư',
                            en: 'Vulnerability or privacy concern',
                            ja: '脆弱性やプライバシーに関する報告',
                            zh: '安全漏洞或隐私相关反馈',
                            ko: '보안 취약점 또는 개인정보 문제',
                          }),
                        },
                        {
                          value: 'feature',
                          Icon: Sparkles,
                          label: pickLang(language, {
                            vi: 'Đề xuất tính năng',
                            en: 'Feature Request',
                            ja: '機能リクエスト',
                            zh: '功能建议',
                            ko: '기능 제안',
                          }),
                          desc: pickLang(language, {
                            vi: 'Ý tưởng tính năng hoặc cải tiến mới',
                            en: 'New feature ideas or UX improvements',
                            ja: '新機能や改善のアイデア提案',
                            zh: '新功能创意或体验改进建议',
                            ko: '새로운 기능 또는 UX 개선 제안',
                          }),
                        },
                        {
                          value: 'other',
                          Icon: MessageCircle,
                          label: pickLang(language, {
                            vi: 'Liên hệ / Khác',
                            en: 'General / Other',
                            ja: 'その他・お問い合わせ',
                            zh: '联系 / 其他',
                            ko: '일반 문의 / 기타',
                          }),
                          desc: pickLang(language, {
                            vi: 'Câu hỏi chung hoặc hỗ trợ khác',
                            en: 'General question or other inquiry',
                            ja: '一般的なご質問やその他のお問い合わせ',
                            zh: '常规咨询或其他支持事项',
                            ko: '일반 문의 또는 기타 지원 요청',
                          }),
                        },
                      ];
                      const activeCategoryOption =
                        ticketCategoryOptions.find((item) => item.value === ticketCategory) || ticketCategoryOptions[0];
                      const ActiveCategoryIcon = activeCategoryOption.Icon;

                      return (
                        <div ref={ticketCategoryDropdownRef} className="relative">
                          <button
                            type="button"
                            aria-haspopup="listbox"
                            aria-expanded={isTicketCategoryOpen}
                            onClick={() => setIsTicketCategoryOpen((prev) => !prev)}
                            style={isTicketCategoryOpen ? { borderColor: accentColor } : undefined}
                            className={`w-full px-3.5 py-2.5 rounded-xl border text-left text-xs flex items-center justify-between gap-3 transition-colors cursor-pointer ${
                              isLight
                                ? 'bg-slate-50 border-slate-300 text-slate-900 hover:bg-slate-100'
                                : 'bg-[#060609] border-white/[0.1] text-white hover:border-white/25'
                            }`}
                          >
                            <span className="flex items-center gap-2.5 min-w-0">
                              <span
                                className="w-6 h-6 rounded-lg flex items-center justify-center shrink-0"
                                style={{ backgroundColor: `${accentColor}1f`, color: accentColor }}
                              >
                                <ActiveCategoryIcon className="w-3.5 h-3.5" />
                              </span>
                              <span className="font-semibold truncate">{activeCategoryOption.label}</span>
                              <span
                                className={`hidden sm:inline text-[11px] truncate ${
                                  isLight ? 'text-slate-500' : 'text-zinc-500'
                                }`}
                              >
                                • {activeCategoryOption.desc}
                              </span>
                            </span>
                            <ChevronDown
                              className={`w-4 h-4 shrink-0 transition-transform duration-200 ${
                                isTicketCategoryOpen ? 'rotate-180' : ''
                              } ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}
                            />
                          </button>

                          {isTicketCategoryOpen && (
                            <div
                              role="listbox"
                              className={`absolute left-0 right-0 top-full mt-1.5 z-30 rounded-xl border p-1.5 space-y-0.5 shadow-[0_18px_48px_rgba(0,0,0,0.65)] ${
                                isLight
                                  ? 'bg-white border-slate-200 text-slate-900'
                                  : 'bg-[#101016]/98 backdrop-blur-xl border-white/[0.12] text-white'
                              }`}
                            >
                              {ticketCategoryOptions.map(({ value, Icon, label, desc }) => {
                                const isSelected = ticketCategory === value;
                                return (
                                  <button
                                    key={value}
                                    type="button"
                                    role="option"
                                    aria-selected={isSelected}
                                    onClick={() => {
                                      setTicketCategory(value);
                                      setIsTicketCategoryOpen(false);
                                    }}
                                    style={isSelected ? { backgroundColor: `${accentColor}16` } : undefined}
                                    className={`w-full px-2.5 py-2 rounded-lg text-left flex items-center justify-between gap-2.5 transition-colors cursor-pointer ${
                                      isSelected
                                        ? isLight
                                          ? 'text-slate-950'
                                          : 'text-white'
                                        : isLight
                                          ? 'text-slate-700 hover:bg-slate-100'
                                          : 'text-zinc-300 hover:bg-white/[0.06]'
                                    }`}
                                  >
                                    <span className="flex items-center gap-2.5 min-w-0">
                                      <span
                                        className={`w-7 h-7 rounded-lg flex items-center justify-center shrink-0 ${
                                          isSelected
                                            ? ''
                                            : isLight
                                              ? 'bg-slate-100 text-slate-600'
                                              : 'bg-white/[0.05] text-zinc-400'
                                        }`}
                                        style={isSelected ? { backgroundColor: `${accentColor}22`, color: accentColor } : undefined}
                                      >
                                        <Icon className="w-3.5 h-3.5" />
                                      </span>
                                      <span className="min-w-0">
                                        <span className="block text-xs font-semibold truncate">{label}</span>
                                        <span
                                          className={`block text-[11px] truncate ${
                                            isLight ? 'text-slate-500' : 'text-zinc-400'
                                          }`}
                                        >
                                          {desc}
                                        </span>
                                      </span>
                                    </span>
                                    {isSelected && (
                                      <Check className="w-4 h-4 shrink-0" style={{ color: accentColor }} />
                                    )}
                                  </button>
                                );
                              })}
                            </div>
                          )}
                        </div>
                      );
                    })()}
                  </div>

                  {/* Reply-To Email */}
                  <div className="space-y-1.5">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <label className={`text-xs font-semibold ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                        {pickLang(language, {
                          vi: 'Email của bạn',
                          en: 'Your Email',
                          ja: 'メールアドレス',
                          zh: '您的邮箱',
                          ko: '귀하의 이메일',
                        })}
                      </label>
                      {ticketGoogleEmail && ticketEmail.trim().toLowerCase() === ticketGoogleEmail ? (
                        <span
                          className={`inline-flex items-center gap-1.5 px-2 py-0.5 rounded-full text-[11px] font-medium border ${
                            isLight
                              ? 'bg-emerald-50 border-emerald-200 text-emerald-700'
                              : 'bg-emerald-500/10 border-emerald-500/25 text-emerald-300'
                          }`}
                        >
                          <svg className="w-3 h-3 shrink-0" viewBox="0 0 24 24" aria-hidden="true">
                            <path fill="#4285F4" d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-9.17Z" />
                            <path fill="#34A853" d="M12 24c3.3 0 6.08-1.09 8.11-2.96l-3.88-3.05c-1.1.74-2.51 1.18-4.23 1.18-3.25 0-6.01-2.2-6.99-5.16H1.01v3.14C3.05 21.2 7.21 24 12 24Z" />
                            <path fill="#FBBC05" d="M5.01 14.01A7.19 7.19 0 0 1 4.62 12c0-.7.13-1.38.39-2.01V6.85H1.01A11.98 11.98 0 0 0 0 12c0 1.94.46 3.77 1.01 5.15l4-3.14Z" />
                            <path fill="#EA4335" d="M12 4.83c1.8 0 3.41.62 4.68 1.83l3.51-3.51C18.07 1.19 15.3 0 12 0 7.21 0 3.05 2.8 1.01 6.85l4 3.14c.98-2.96 3.74-5.16 6.99-5.16Z" />
                          </svg>
                          <span>
                            {pickLang(language, {
                              vi: 'Đã lấy từ Google',
                              en: 'Synced from Google',
                              ja: 'Googleから自動取得',
                              zh: '已从 Google 同步',
                              ko: 'Google에서 자동 연동',
                            })}
                          </span>
                        </span>
                      ) : ticketGoogleEmail ? (
                        <button
                          type="button"
                          onClick={() => setTicketEmail(ticketGoogleEmail)}
                          className={`inline-flex items-center gap-1.5 px-2 py-0.5 rounded-full text-[11px] font-medium border transition-colors cursor-pointer ${
                            isLight
                              ? 'bg-slate-100 hover:bg-slate-200 border-slate-200 text-slate-700'
                              : 'bg-white/[0.05] hover:bg-white/[0.1] border-white/[0.1] text-zinc-200'
                          }`}
                        >
                          <svg className="w-3 h-3 shrink-0" viewBox="0 0 24 24" aria-hidden="true">
                            <path fill="#4285F4" d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-9.17Z" />
                            <path fill="#34A853" d="M12 24c3.3 0 6.08-1.09 8.11-2.96l-3.88-3.05c-1.1.74-2.51 1.18-4.23 1.18-3.25 0-6.01-2.2-6.99-5.16H1.01v3.14C3.05 21.2 7.21 24 12 24Z" />
                            <path fill="#FBBC05" d="M5.01 14.01A7.19 7.19 0 0 1 4.62 12c0-.7.13-1.38.39-2.01V6.85H1.01A11.98 11.98 0 0 0 0 12c0 1.94.46 3.77 1.01 5.15l4-3.14Z" />
                            <path fill="#EA4335" d="M12 4.83c1.8 0 3.41.62 4.68 1.83l3.51-3.51C18.07 1.19 15.3 0 12 0 7.21 0 3.05 2.8 1.01 6.85l4 3.14c.98-2.96 3.74-5.16 6.99-5.16Z" />
                          </svg>
                          <span>
                            {pickLang(language, {
                              vi: 'Dùng email Google',
                              en: 'Use Google email',
                              ja: 'Googleメールを使う',
                              zh: '使用 Google 邮箱',
                              ko: 'Google 이메일 사용',
                            })}
                          </span>
                        </button>
                      ) : (
                        <button
                          type="button"
                          onClick={() => {
                            setShowBugTicketModal(false);
                            onOpenAuth();
                          }}
                          className={`inline-flex items-center gap-1.5 px-2 py-0.5 rounded-full text-[11px] font-medium border transition-colors cursor-pointer ${
                            isLight
                              ? 'bg-slate-100 hover:bg-slate-200 border-slate-200 text-slate-700'
                              : 'bg-white/[0.05] hover:bg-white/[0.1] border-white/[0.1] text-zinc-300'
                          }`}
                        >
                          <svg className="w-3 h-3 shrink-0" viewBox="0 0 24 24" aria-hidden="true">
                            <path fill="#4285F4" d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-9.17Z" />
                            <path fill="#34A853" d="M12 24c3.3 0 6.08-1.09 8.11-2.96l-3.88-3.05c-1.1.74-2.51 1.18-4.23 1.18-3.25 0-6.01-2.2-6.99-5.16H1.01v3.14C3.05 21.2 7.21 24 12 24Z" />
                            <path fill="#FBBC05" d="M5.01 14.01A7.19 7.19 0 0 1 4.62 12c0-.7.13-1.38.39-2.01V6.85H1.01A11.98 11.98 0 0 0 0 12c0 1.94.46 3.77 1.01 5.15l4-3.14Z" />
                            <path fill="#EA4335" d="M12 4.83c1.8 0 3.41.62 4.68 1.83l3.51-3.51C18.07 1.19 15.3 0 12 0 7.21 0 3.05 2.8 1.01 6.85l4 3.14c.98-2.96 3.74-5.16 6.99-5.16Z" />
                          </svg>
                          <span>
                            {pickLang(language, {
                              vi: 'Đăng nhập Google',
                              en: 'Sign in with Google',
                              ja: 'Googleでログイン',
                              zh: '使用 Google 登录',
                              ko: 'Google로 로그인',
                            })}
                          </span>
                        </button>
                      )}
                    </div>
                    <div className="relative">
                      <Mail
                        className={`w-3.5 h-3.5 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none ${
                          isLight ? 'text-slate-400' : 'text-zinc-500'
                        }`}
                      />
                      <input
                        type="email"
                        required
                        maxLength={160}
                        value={ticketEmail}
                        onChange={(e) => setTicketEmail(e.target.value)}
                        placeholder="you@example.com"
                        className={`w-full pl-9 pr-3 py-2.5 text-xs rounded-xl border outline-none transition-colors ${
                          isLight
                            ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                            : 'bg-[#060609] border-white/[0.1] text-white placeholder:text-zinc-500 focus:border-white/30'
                        }`}
                      />
                    </div>
                  </div>

                  {/* Subject */}
                  <div className="space-y-1.5">
                    <div className="flex items-center justify-between gap-2">
                      <label className={`text-xs font-semibold ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                        {pickLang(language, {
                          vi: 'Tiêu đề ngắn gọn',
                          en: 'Subject',
                          ja: '件名',
                          zh: '问题标题',
                          ko: '제목',
                        })}
                      </label>
                      <span className={`text-[10px] font-mono ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                        {ticketTitle.length}/120
                      </span>
                    </div>
                    <input
                      type="text"
                      required
                      minLength={4}
                      maxLength={120}
                      value={ticketTitle}
                      onChange={(e) => setTicketTitle(e.target.value)}
                      placeholder={pickLang(language, {
                        vi: 'VD: Không đổi được mật khẩu khi nhập OTP...',
                        en: 'e.g. Unable to update password after entering OTP...',
                        ja: '例: OTP入力後にパスワードを更新できない...',
                        zh: '例如：输入验证码后无法修改密码...',
                        ko: '예: OTP 입력 후 비밀번호 변경이 안 됨...',
                      })}
                      className={`w-full px-3.5 py-2.5 text-xs rounded-xl border outline-none transition-colors ${
                        isLight
                          ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                          : 'bg-[#060609] border-white/[0.1] text-white placeholder:text-zinc-500 focus:border-white/30'
                      }`}
                    />
                  </div>

                  {/* Detailed Description */}
                  <div className="space-y-1.5">
                    <div className="flex items-center justify-between gap-2">
                      <label className={`text-xs font-semibold ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                        {pickLang(language, {
                          vi: 'Mô tả chi tiết lỗi & các bước tái hiện',
                          en: 'Detailed Description & Steps to Reproduce',
                          ja: '不具合の詳細と再現手順',
                          zh: '详细描述与复现步骤',
                          ko: '상세 설명 및 재현 방법',
                        })}
                      </label>
                      <span className={`text-[10px] font-mono ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                        {ticketDescription.length}/3000
                      </span>
                    </div>
                    <textarea
                      required
                      minLength={10}
                      maxLength={3000}
                      rows={4}
                      value={ticketDescription}
                      onChange={(e) => setTicketDescription(e.target.value)}
                      onDragOver={(e) => {
                        if (Array.from(e.dataTransfer?.types || []).includes('Files')) {
                          e.preventDefault();
                          setTicketImageDragging(true);
                        }
                      }}
                      onDragLeave={() => setTicketImageDragging(false)}
                      onDrop={(e) => {
                        if (e.dataTransfer?.files && e.dataTransfer.files.length > 0) {
                          e.preventDefault();
                          setTicketImageDragging(false);
                          void handleAddTicketImageFiles(e.dataTransfer.files);
                        }
                      }}
                      placeholder={pickLang(language, {
                        vi: 'Mô tả bạn đã bấm vào đâu, màn hình báo gì... (Hỗ trợ Ctrl+V dán ảnh chụp lỗi trực tiếp)',
                        en: 'Describe what you clicked and what happened... (Supports Ctrl+V to paste screenshots)',
                        ja: 'どの操作で何が起きたかをお知らせください...（Ctrl+Vで画像を直接貼り付け可能）',
                        zh: '请描述您进行了什么操作以及看到的提示...（支持 Ctrl+V 直接粘贴截图）',
                        ko: '어떤 동작을 했고 어떤 오류가 표시되었는지 적어주세요... (Ctrl+V로 스크린샷 바로 붙여넣기 가능)',
                      })}
                      className={`w-full px-3.5 py-2.5 text-xs rounded-xl border outline-none resize-y leading-relaxed transition-colors ${
                        ticketImageDragging
                          ? 'border-emerald-400 ring-2 ring-emerald-500/25 bg-emerald-500/5'
                          : isLight
                          ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                          : 'bg-[#060609] border-white/[0.1] text-white placeholder:text-zinc-500 focus:border-white/30'
                      }`}
                    />
                  </div>

                  {/* Screenshot Upload & Paste Preview */}
                  <div className="space-y-2">
                    <input
                      ref={ticketImageInputRef}
                      type="file"
                      accept="image/png,image/jpeg,image/webp,image/gif"
                      multiple
                      className="hidden"
                      onChange={(e) => {
                        if (e.target.files && e.target.files.length > 0) {
                          void handleAddTicketImageFiles(e.target.files);
                        }
                        e.target.value = '';
                      }}
                    />

                    <div
                      onDragOver={(e) => {
                        if (Array.from(e.dataTransfer?.types || []).includes('Files')) {
                          e.preventDefault();
                          setTicketImageDragging(true);
                        }
                      }}
                      onDragLeave={() => setTicketImageDragging(false)}
                      onDrop={(e) => {
                        if (e.dataTransfer?.files && e.dataTransfer.files.length > 0) {
                          e.preventDefault();
                          setTicketImageDragging(false);
                          void handleAddTicketImageFiles(e.dataTransfer.files);
                        }
                      }}
                      className={`rounded-xl border border-dashed px-3 py-2.5 flex flex-wrap items-center justify-between gap-2 transition-colors ${
                        ticketImageDragging
                          ? 'border-emerald-400 bg-emerald-500/10'
                          : isLight
                          ? 'bg-slate-50/80 border-slate-300'
                          : 'bg-white/[0.02] border-white/[0.12]'
                      }`}
                    >
                      <div className="flex items-center gap-2 min-w-0">
                        <ImageIcon className="w-4 h-4 shrink-0" style={{ color: accentColor }} />
                        <div className="min-w-0">
                          <p className={`text-xs font-medium truncate ${isLight ? 'text-slate-700' : 'text-zinc-200'}`}>
                            {pickLang(language, {
                              vi: 'Ảnh đính kèm minh họa lỗi',
                              en: 'Screenshot attachments',
                              ja: 'スクリーンショット添付',
                              zh: '问题截图附件',
                              ko: '스크린샷 첨부',
                            })}
                          </p>
                          <p className={`text-[10px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                            {pickLang(language, {
                              vi: `Kéo thả, tải lên hoặc nhấn Ctrl+V vào ô mô tả • Tối đa ${MAX_TICKET_IMAGES} ảnh`,
                              en: `Drag & drop, upload, or press Ctrl+V in description • Max ${MAX_TICKET_IMAGES}`,
                              ja: `ドラッグ＆ドロップ、アップロード、または説明欄にCtrl+Vで貼付 • 最大${MAX_TICKET_IMAGES}枚`,
                              zh: `拖拽、上传或在描述框按 Ctrl+V 粘贴 • 最多 ${MAX_TICKET_IMAGES} 张`,
                              ko: `드래그 앤 드롭, 업로드 또는 설명란에 Ctrl+V 붙여넣기 • 최대 ${MAX_TICKET_IMAGES}장`,
                            })}
                          </p>
                        </div>
                      </div>

                      <div className="flex items-center gap-2 shrink-0">
                        <span className={`text-[10px] font-mono ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                          {ticketImages.length}/{MAX_TICKET_IMAGES}
                        </span>
                        <button
                          type="button"
                          disabled={ticketSubmitting || ticketImages.length >= MAX_TICKET_IMAGES}
                          onClick={() => ticketImageInputRef.current?.click()}
                          className={`px-2.5 py-1.5 rounded-lg text-[11px] font-semibold inline-flex items-center gap-1.5 border cursor-pointer transition-colors disabled:opacity-45 disabled:cursor-not-allowed ${
                            isLight
                              ? 'bg-white hover:bg-slate-100 border-slate-300 text-slate-800'
                              : 'bg-white/[0.06] hover:bg-white/[0.11] border-white/[0.12] text-zinc-200'
                          }`}
                        >
                          <Upload className="w-3.5 h-3.5" />
                          <span>
                            {pickLang(language, {
                              vi: 'Tải ảnh lên',
                              en: 'Upload image',
                              ja: '画像をアップロード',
                              zh: '上传图片',
                              ko: '이미지 업로드',
                            })}
                          </span>
                        </button>
                      </div>
                    </div>

                    {ticketImages.length > 0 && (
                      <div className="grid grid-cols-3 gap-2">
                        {ticketImages.map((img) => (
                          <div
                            key={img.id}
                            className={`relative group rounded-xl border overflow-hidden ${
                              isLight ? 'bg-slate-100 border-slate-200' : 'bg-[#08080c] border-white/10'
                            }`}
                          >
                            <img
                              src={img.dataUrl}
                              alt={img.name}
                              className="w-full h-20 object-cover block"
                            />
                            <button
                              type="button"
                              onClick={() =>
                                setTicketImages((prev) => prev.filter((item) => item.id !== img.id))
                              }
                              title={pickLang(language, {
                                vi: 'Xóa ảnh này',
                                en: 'Remove image',
                                ja: '画像を削除',
                                zh: '移除图片',
                                ko: '이미지 삭제',
                              })}
                              className="absolute top-1.5 right-1.5 p-1 rounded-full bg-black/75 hover:bg-black text-white border border-white/15 cursor-pointer transition-opacity"
                            >
                              <X className="w-3 h-3" />
                            </button>
                            <div className="px-2 py-1 flex items-center justify-between gap-1 text-[10px] font-mono truncate border-t border-white/[0.06]">
                              <span className="truncate">{img.name}</span>
                              <span className="shrink-0 opacity-70">
                                {Math.max(1, Math.round(img.sizeBytes / 1024))}KB
                              </span>
                            </div>
                          </div>
                        ))}
                      </div>
                    )}
                  </div>

                  {/* Auto-attached Diagnostics Strip */}
                  <div
                    className={`rounded-xl border px-3 py-2 flex flex-wrap items-center justify-between gap-2 text-[11px] ${
                      isLight
                        ? 'bg-slate-50 border-slate-200 text-slate-500'
                        : 'bg-white/[0.02] border-white/[0.07] text-zinc-400'
                    }`}
                  >
                    <span className="inline-flex items-center gap-1.5">
                      <Info className="w-3.5 h-3.5 shrink-0" style={{ color: accentColor }} />
                      <span>
                        {pickLang(language, {
                          vi: 'Tự động đính kèm thông tin chẩn đoán',
                          en: 'Auto-attached system diagnostics',
                          ja: 'システム診断情報を自動添付',
                          zh: '自动附加系统诊断信息',
                          ko: '시스템 진단 정보 자동 첨부',
                        })}
                      </span>
                    </span>
                    <span className="font-mono text-[10px] opacity-80 truncate">
                      v{CURRENT_VERSION} • {currentUser?.username ? `@${currentUser.username}` : 'Guest'} • {ticketDeviceInfo}
                    </span>
                  </div>

                  {/* Footer Actions */}
                  <div
                    className={`flex flex-wrap items-center justify-between gap-2 pt-3.5 border-t ${
                      isLight ? 'border-slate-200' : 'border-white/[0.08]'
                    }`}
                  >
                    <div className="flex items-center gap-3 flex-wrap">
                      <button
                        type="button"
                        onClick={() => handleOpenContactUrl(buildTicketMailtoUrl())}
                        className={`inline-flex items-center gap-1.5 text-[11px] font-medium cursor-pointer transition-colors ${
                          isLight ? 'text-slate-500 hover:text-slate-900' : 'text-zinc-400 hover:text-white'
                        }`}
                      >
                        <ExternalLink className="w-3.5 h-3.5" />
                        <span>
                          {pickLang(language, {
                            vi: 'Mở ứng dụng Mail',
                            en: 'Open Mail app',
                            ja: 'メールアプリを開く',
                            zh: '通过邮件应用发送',
                            ko: '메일 앱 열기',
                          })}
                        </span>
                      </button>

                      {(ticketTitle.trim() || ticketDescription.trim() || ticketImages.length > 0) && (
                        <button
                          type="button"
                          disabled={ticketSubmitting}
                          onClick={handleClearBugTicketDraft}
                          className={`inline-flex items-center gap-1 text-[11px] font-medium cursor-pointer transition-colors ${
                            isLight ? 'text-rose-500 hover:text-rose-700' : 'text-rose-400/80 hover:text-rose-300'
                          }`}
                        >
                          <Trash2 className="w-3 h-3" />
                          <span>
                            {pickLang(language, {
                              vi: 'Xóa nháp',
                              en: 'Clear draft',
                              ja: '下書きを削除',
                              zh: '清除草稿',
                              ko: '초안 삭제',
                            })}
                          </span>
                        </button>
                      )}
                    </div>

                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        disabled={ticketSubmitting}
                        onClick={() => setShowBugTicketModal(false)}
                        className={`px-3.5 py-2 rounded-xl text-xs font-medium cursor-pointer transition-colors ${
                          isLight
                            ? 'bg-black/[0.06] hover:bg-black/[0.1] text-[#1c1917]'
                            : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                        }`}
                      >
                        {getTranslation(language, 'common.cancel')}
                      </button>
                      <button
                        type="submit"
                        disabled={ticketSubmitting}
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                        className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer transition-opacity hover:opacity-90 disabled:opacity-50 shadow-sm"
                      >
                        <Send className="w-3.5 h-3.5" />
                        <span>
                          {ticketSubmitting
                            ? pickLang(language, { vi: 'Đang gửi...', en: 'Sending...', ja: '送信中...', zh: '发送中...', ko: '전송 중...' })
                            : pickLang(language, { vi: 'Gửi Ticket', en: 'Submit Ticket', ja: 'チケットを送信', zh: '提交工单', ko: '티켓 보내기' })}
                        </span>
                      </button>
                    </div>
                  </div>
                </form>
              )}
            </div>
          </div>
        </div>
      )}

      {showRecapModal && (
        <Suspense fallback={null}>
          <RecapModal
            isOpen={showRecapModal}
            onClose={() => setShowRecapModal(false)}
            currentUser={currentUser}
            history={recapHistory ?? history}
            stats={stats}
            favoritesCount={stats.favorite_count}
            albumsCount={(() => {
              try {
                const raw = localStorage.getItem(albumsStorageKey);
                const parsed = raw ? JSON.parse(raw) : [];
                return Array.isArray(parsed) ? parsed.length : 0;
              } catch {
                return 0;
              }
            })()}
            accentColor={accentColor}
            themeMode={themeMode}
            language={language}
          />
        </Suspense>
      )}

      <FeatureNoticeModal
        notice={featureNotice}
        onClose={() => setFeatureNotice(null)}
        accentColor={accentColor}
        themeMode={themeMode}
        language={language}
      />
    </div>
  );
};
