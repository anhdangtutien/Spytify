import React, { useEffect, useState, useRef } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { open, save } from '@tauri-apps/plugin-dialog';
import { User, UserStats, HistoryItem, Track, UserAlbum } from '../types';
import { 
  User as UserIcon, LogOut, Clock, Heart, Headphones, 
  Music, RefreshCw, Disc, Palette, Camera, Upload, Trash2, 
  Check, Sparkles, Shield, Sun, Moon, Download, Database, HardDriveDownload,
  Cloud, CloudLightning, Key, ChevronDown, ChevronUp, Globe,
  Folder, FolderOpen, FolderDown, Copy, CheckCheck, ExternalLink, Zap, Power,
  Volume2, Sliders, RotateCcw, Search, Edit3,
  ShieldCheck, CheckCircle2, AlertCircle, Info, Lock,
  KeyRound, AlertTriangle, ArrowUpRight,
  Eye, EyeOff, X, Compass, Crop
} from 'lucide-react';
import { getContrastTextColor } from '../utils/trackUtils';
import { openUrl } from '@tauri-apps/plugin-opener';
import { 
  getStoredSupabaseConfig, getCustomSupabaseConfig, saveStoredSupabaseConfig, resetToDefaultSupabase,
  isSupabaseConfigured, cloudSyncPush, cloudSyncPull, SUPABASE_SCHEMA_SQL, testSupabaseConnection,
  getDeletedAlbumIds,
  mergeCloudAlbumsWithLocal,
  cloudSetTwoFactor,
  cloudSetTwoFactorScope,
  cloudResetUserPassword,
  cloudGetAccountSecurityStatus,
  cloudFetchProfilesBasicByIds,
  extractGoogleAvatarFromSessionUser,
  getSupabaseClient,
  encryptPasswordForUser,
  isRealPasswordHash
} from '../services/supabase';
import { generateTotpSecret, getOtpAuthUrl, getQrCodeImageUrl, verifyTotp } from '../services/totp';
import { checkStartupUpdatePolicy, CURRENT_VERSION, UpdateInfo } from '../services/updater';
import { openWebsite, getWebsiteUrl, setWebsiteUrl, DEFAULT_WEBSITE_URL } from '../services/website';
import { LanguageCode, SUPPORTED_LANGUAGES, getTranslation } from '../locales/i18n';
import { evaluatePasswordStrength } from '../utils/authValidation';
import { PasswordStrengthMeter } from './PasswordStrengthMeter';
import { ImageCropModal } from './ImageCropModal';
import {
  pauseAccountLifecycle,
  deleteAccountLifecycle,
  matchesDeleteConfirmation,
} from '../services/accountLifecycle';
import {
  resolveWebOAuthRedirectUrl,
  WEB_OAUTH_PENDING_KEY,
  WEB_OAUTH_RETURN_PATH_KEY,
  PENDING_GOOGLE_AVATAR_UID_KEY,
} from '../utils/oauthRedirect';

interface ProfileViewProps {
  currentUser: User | null;
  accentColor: string;
  themeMode: 'dark' | 'light';
  onUpdateAccentColor: (color: string) => void;
  onToggleThemeMode: () => void;
  onUpdateAvatar: (avatarBase64: string) => void;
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

// 6 Secret Agent SVG Preset Avatars
export const SPY_AVATARS = [
  {
    id: '007',
    name: 'Cyber Agent 007',
    svg: `data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="%230c0c10" rx="20"/><ellipse cx="50" cy="40" rx="35" ry="7" fill="%23ff2a55"/><path d="M28 40 C28 20 72 20 72 40 Z" fill="%23ffffff"/><path d="M28 36 C35 34 65 34 72 36" stroke="%23ff2a55" stroke-width="3" fill="none"/><rect x="30" y="47" width="17" height="10" rx="3" fill="%23111" stroke="%23fff" stroke-width="1.5"/><rect x="53" y="47" width="17" height="10" rx="3" fill="%23111" stroke="%23fff" stroke-width="1.5"/><line x1="47" y1="50" x2="53" y2="50" stroke="%23fff" stroke-width="2"/><polygon points="50,68 35,95 65,95" fill="%23ffffff"/><polygon points="50,75 42,95 58,95" fill="%23000000"/><circle cx="50" cy="74" r="3" fill="%23ff2a55"/></svg>`
  },
  {
    id: 'cyber',
    name: 'Cyber Hacker',
    svg: `data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="%23050a0a" rx="20"/><circle cx="50" cy="45" r="24" fill="%230f1717" stroke="%2300e5ff" stroke-width="2"/><path d="M30 42 C35 39 65 39 70 42 L68 52 C60 55 40 55 32 52 Z" fill="%2300e5ff"/><line x1="20" y1="75" x2="80" y2="75" stroke="%2300e5ff" stroke-width="1" stroke-dasharray="3,3"/><path d="M25 90 C25 72 75 72 75 90 Z" fill="%230a1919" stroke="%2300e5ff" stroke-width="1.5"/><circle cx="50" cy="47" r="2" fill="%23fff"/></svg>`
  },
  {
    id: 'gold',
    name: 'Golden Eye',
    svg: `data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="%23121006" rx="20"/><circle cx="50" cy="50" r="32" fill="none" stroke="%23ffe600" stroke-width="2" stroke-dasharray="6,4"/><circle cx="50" cy="50" r="20" fill="%231c1808" stroke="%23ffe600" stroke-width="3"/><circle cx="50" cy="50" r="10" fill="%23ffe600"/><circle cx="47" cy="47" r="3" fill="%23ffffff"/><line x1="12" y1="50" x2="88" y2="50" stroke="%23ffe600" stroke-width="1.5"/><line x1="50" y1="12" x2="50" y2="88" stroke="%23ffe600" stroke-width="1.5"/></svg>`
  },
  {
    id: 'ninja',
    name: 'Phantom Shadow',
    svg: `data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="%230e0a14" rx="20"/><path d="M22 90 C22 30 78 30 78 90 Z" fill="%23191224" stroke="%23a855f7" stroke-width="2"/><path d="M32 46 C35 43 65 43 68 46 L66 56 C60 58 40 58 34 56 Z" fill="%2307050a"/><polygon points="36,50 44,48 43,52" fill="%23a855f7"/><polygon points="64,50 56,48 57,52" fill="%23a855f7"/><circle cx="40" cy="50" r="1.5" fill="%23fff"/><circle cx="60" cy="50" r="1.5" fill="%23fff"/></svg>`
  },
  {
    id: 'dj',
    name: 'Covert DJ',
    svg: `data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="%230a120d" rx="20"/><path d="M25 45 A 25 25 0 0 1 75 45" fill="none" stroke="%2310b981" stroke-width="5" stroke-linecap="round"/><rect x="20" y="40" width="10" height="22" rx="5" fill="%2310b981"/><rect x="70" y="40" width="10" height="22" rx="5" fill="%2310b981"/><circle cx="50" cy="50" r="18" fill="%23122419"/><path d="M37 50 L42 46 L47 54 L52 45 L57 53 L63 50" fill="none" stroke="%2310b981" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/></svg>`
  },
  {
    id: 'viper',
    name: 'Viper Spec-Ops',
    svg: `data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="%23120c08" rx="20"/><polygon points="50,22 76,36 76,68 50,86 24,68 24,36" fill="%231f1610" stroke="%23ff6b00" stroke-width="2.5"/><line x1="32" y1="48" x2="68" y2="48" stroke="%23ff6b00" stroke-width="3"/><line x1="38" y1="56" x2="62" y2="56" stroke="%23ff6b00" stroke-width="2"/><circle cx="50" cy="48" r="4" fill="%23ffffff"/><circle cx="50" cy="48" r="8" fill="none" stroke="%23ff6b00" stroke-width="1.5" stroke-dasharray="2,2"/></svg>`
  }
];

export const ProfileView: React.FC<ProfileViewProps> = ({
  currentUser,
  accentColor,
  themeMode,
  onUpdateAccentColor,
  onToggleThemeMode,
  onUpdateAvatar,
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
  const [updateStatusMsg, setUpdateStatusMsg] = useState<string | null>(null);
  const [accountActionModal, setAccountActionModal] = useState<'pause' | 'delete' | null>(null);
  const [deleteConfirmInput, setDeleteConfirmInput] = useState('');
  const [accountActionLoading, setAccountActionLoading] = useState(false);
  const [accountActionError, setAccountActionError] = useState<string | null>(null);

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
        language === 'vi'
          ? `Vui lòng nhập chính xác "@${currentUser.username}" để xác nhận.`
          : `Please type "@${currentUser.username}" to confirm.`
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
          (language === 'vi' ? 'Không thể thực hiện thao tác lúc này.' : 'Unable to complete this action right now.')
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

  // Popup Đổi / Reset Mật Khẩu & Xem mật khẩu hiện tại
  const [showChangePasswordModal, setShowChangePasswordModal] = useState(false);
  const [changePasswordVerifyMode, setChangePasswordVerifyMode] = useState<'google_linked' | 'password' | 'authenticator'>('password');
  const [currentPasswordInput, setCurrentPasswordInput] = useState('');
  const [changePasswordTotpInput, setChangePasswordTotpInput] = useState('');
  const [newPasswordInput, setNewPasswordInput] = useState('');
  const [confirmNewPasswordInput, setConfirmNewPasswordInput] = useState('');
  const [changePasswordLoading, setChangePasswordLoading] = useState(false);
  const [changePasswordError, setChangePasswordError] = useState<string | null>(null);
  const [changePasswordSuccess, setChangePasswordSuccess] = useState<string | null>(null);
  const [recoverablePassword, setRecoverablePassword] = useState<string | null>(null);
  const [showCurrentPasswordPlain, setShowCurrentPasswordPlain] = useState(false);
  const [copiedCurrentPassword, setCopiedCurrentPassword] = useState(false);
  const [showNewPasswordPlain, setShowNewPasswordPlain] = useState(false);

  // Load recoverable password from SQLite cipher, Quick Login cache, or Cloud
  useEffect(() => {
    setShowCurrentPasswordPlain(false);
    setCopiedCurrentPassword(false);
    if (!currentUser?.id) {
      setRecoverablePassword(null);
      return;
    }
    let cancelled = false;
    (async () => {
      let found: string | null = null;
      try {
        found = await invoke<string | null>('auth_get_recoverable_password', { userId: currentUser.id });
      } catch {}
      if (!found) {
        try {
          const raw = localStorage.getItem('spytify_saved_account_profiles');
          if (raw) {
            const list = JSON.parse(raw);
            if (Array.isArray(list)) {
              const matched = list.find(
                (a: any) =>
                  a?.id === currentUser.id ||
                  (currentUser.username && a?.username?.toLowerCase() === currentUser.username.toLowerCase())
              );
              if (matched?.savedPassword) found = matched.savedPassword;
            }
          }
        } catch {}
      }
      if (!found && isSupabaseConfigured()) {
        try {
          const status = await cloudGetAccountSecurityStatus(currentUser.id);
          if (status?.recoverablePassword) found = status.recoverablePassword;
        } catch {}
      }
      if (!cancelled) {
        setRecoverablePassword(found || null);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [currentUser?.id, currentUser?.username]);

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
      alert('🎉 Đã kích hoạt Google Authenticator (2FA) thành công! Tài khoản của bạn được bảo mật tuyệt đối.');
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
      alert('Không thể tắt 2FA: ' + (err?.message || String(err)));
    }
  };

  const requires2FaForReset = twoFactorEnabled && (twoFactorScope === 'both' || twoFactorScope === 'reset_password');
  const hasLinkedGoogle = Boolean(currentUser?.email && currentUser.email.includes('@'));

  const handleOpenChangePasswordModal = () => {
    setCurrentPasswordInput('');
    setChangePasswordTotpInput('');
    setNewPasswordInput('');
    setConfirmNewPasswordInput('');
    setShowNewPasswordPlain(false);
    setChangePasswordError(null);
    setChangePasswordSuccess(null);
    setChangePasswordVerifyMode(requires2FaForReset ? 'authenticator' : hasLinkedGoogle ? 'google_linked' : 'password');
    setShowChangePasswordModal(true);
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
    try {
      // 1. Xác thực danh tính
      if (requires2FaForReset || changePasswordVerifyMode === 'authenticator') {
        // Xác thực qua Google Authenticator
        let secret = secret2Fa || currentUser.two_factor_secret;
        if (!secret) {
          try {
            const check = await invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: currentUser.id });
            if (check && check[1]) secret = check[1];
          } catch {}
        }
        if (!secret) {
          throw new Error('Chưa tìm thấy khóa bí mật 2FA của tài khoản này.');
        }
        const isValid = await verifyTotp(changePasswordTotpInput.trim(), secret);
        if (!isValid) {
          throw new Error('Mã Google Authenticator (6 chữ số) không chính xác hoặc đã hết hạn.');
        }
      } else if (changePasswordVerifyMode === 'google_linked' && hasLinkedGoogle) {
        // Đã đăng nhập qua tài khoản Google liên kết -> cho phép đổi mật khẩu trực tiếp không cần mật khẩu cũ
      } else {
        // Xác thực qua mật khẩu hiện tại
        if (!currentPasswordInput) {
          throw new Error('Vui lòng nhập mật khẩu hiện tại của bạn.');
        }
        const creds = await invoke<[string, string] | null>('auth_get_credentials', { userId: currentUser.id });
        if (creds && isRealPasswordHash(creds[0])) {
          const [storedHash, salt] = creds;
          const inputHash = await invoke<string>('auth_hash_password', { password: currentPasswordInput, salt });
          if (inputHash !== storedHash) {
            throw new Error('Mật khẩu hiện tại không chính xác.');
          }
        }
      }

      // 2. Cập nhật mật khẩu mới vào SQLite (tự động mã hóa password_cipher để xem lại)
      const [newHash, newSalt] = await invoke<[string, string]>('auth_update_password', {
        userId: currentUser.id,
        newPassword: newPasswordInput,
      });

      // 3. Đồng bộ mật khẩu mới + cipher lên Supabase Cloud
      if (isSupabaseConfigured()) {
        const pwdCipher = await encryptPasswordForUser(currentUser.id, newSalt, newPasswordInput);
        await cloudResetUserPassword(currentUser.id, newHash, newSalt, pwdCipher);
      }

      // 4. Cập nhật bản xem mật khẩu & bộ nhớ Đăng nhập nhanh (chỉ cập nhật nếu tài khoản này đã bật lưu mật khẩu trước đó)
      setRecoverablePassword(newPasswordInput);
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
        setNewPasswordInput('');
        setConfirmNewPasswordInput('');
        setShowNewPasswordPlain(false);
        setChangePasswordSuccess(null);
      }, 1500);
    } catch (err: any) {
      setChangePasswordError(err?.message || 'Không thể đổi mật khẩu lúc này.');
    } finally {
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
        alert('Chưa kết nối Supabase Cloud để lấy ảnh đại diện Google.');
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
        alert('Không lấy được ảnh đại diện từ tài khoản Google này.');
      }
    } catch (err: any) {
      alert('Không thể đồng bộ Avatar Google: ' + (err?.message || String(err)));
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
      alert(getTranslation(language, 'settings.cloudLoginRequired'));
      return;
    }
    if (!isSupabaseConfigured()) {
      setShowSupabaseSettings(true);
      alert(getTranslation(language, 'settings.cloudConfigRequired'));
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
        if (cloudData.accentColor && cloudData.accentColor !== accentColor) {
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
        accentColor: accentColor,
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
      alert(getTranslation(language, 'settings.backupImportSuccess'));
      window.location.reload();
    } catch (err) {
      alert(getTranslation(language, 'settings.backupImportInvalid', { error: String(err) }));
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
        accentColor: accentColor,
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
          alert(getTranslation(language, 'settings.backupExportSuccess', { path: filePath }));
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
      alert(getTranslation(language, 'settings.backupExportError', { error: String(err) }));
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
    | 'activity_history';

  const [activeTab, setActiveTab] = useState<SettingsSectionKey>('account');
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
      'account',
      'profile_appearance',
      'account_status',
      'playback',
      ...(isStandaloneWebMode ? [] : (['download_storage'] as const)),
      'cloud_sync',
      'system',
      'language',
      ...(isStandaloneWebMode ? [] : (['activity_history'] as const)),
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
        ref={backupInputRef} 
        type="file" 
        accept=".json" 
        onChange={handleHtmlFileChange} 
        className="hidden" 
      />

      {/* ──────── MOBILE SETTINGS VIEW (CLEAN, MINIMAL & STREAMLINED) ──────── */}
      <div className="md:hidden flex-1 overflow-y-auto p-4 space-y-4 pb-28">
        {/* Mobile Header */}
        <div className="flex items-center justify-between pb-2 border-b border-white/10">
          <div>
            <h1 className={`text-lg font-black tracking-tight ${themeMode === 'light' ? 'text-slate-900' : 'text-white'}`}>
              {language === 'vi' ? 'Cài đặt' : 'Settings'}
            </h1>
            <p className="text-[11px] text-zinc-400 font-medium">
              {language === 'vi' ? 'Tùy chỉnh Spytify cho điện thoại' : 'Personalize Spytify for mobile'}
            </p>
          </div>
          <span className="text-[10px] font-mono px-2 py-0.5 rounded-full bg-white/10 text-zinc-300 border border-white/10">
            v{CURRENT_VERSION}
          </span>
        </div>

        {/* 1. Account Card */}
        <div className={`p-4 rounded-2xl border ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          <div className="flex items-center gap-3">
            <div 
              onClick={() => fileInputRef.current?.click()}
              className="relative w-14 h-14 rounded-2xl overflow-hidden border-2 border-white/20 flex items-center justify-center text-white font-bold text-lg shadow-md flex-shrink-0 cursor-pointer"
              style={{ 
                background: currentUser?.avatar ? 'transparent' : `linear-gradient(135deg, ${accentColor} 0%, #000000 100%)`,
              }}
            >
              {currentUser?.avatar ? (
                <img src={currentUser.avatar} alt="Avatar" referrerPolicy="no-referrer" className="w-full h-full object-cover" />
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
                  {currentUser ? currentUser.display_name : (language === 'vi' ? 'Khách chưa đăng nhập' : 'Guest')}
                </h2>
                {currentUser && (
                  <span className="w-2 h-2 rounded-full bg-emerald-400 animate-pulse flex-shrink-0" />
                )}
              </div>
              <p className="text-xs text-zinc-400 truncate mt-0.5">
                {currentUser?.email || (language === 'vi' ? 'Chế độ ngoại tuyến / Offline' : 'Offline Mode')}
              </p>
            </div>

            {currentUser ? (
              <button
                type="button"
                onClick={onLogout}
                className="px-3 py-1.5 rounded-xl text-xs font-semibold bg-rose-500/10 text-rose-400 border border-rose-500/20 active:scale-95 transition-all cursor-pointer"
              >
                {language === 'vi' ? 'Đăng xuất' : 'Logout'}
              </button>
            ) : (
              <button
                type="button"
                onClick={onOpenAuth}
                className="px-3.5 py-1.5 rounded-xl text-xs font-bold text-black active:scale-95 transition-all shadow-md cursor-pointer"
                style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
              >
                {language === 'vi' ? 'Đăng nhập' : 'Sign in'}
              </button>
            )}
          </div>
        </div>

        {/* 2. Playback & Audio Card */}
        <div className={`p-4 rounded-2xl border space-y-3.5 ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          <div className="flex items-center gap-2 text-xs font-bold text-zinc-300">
            <Headphones className="w-4 h-4" style={{ color: accentColor }} />
            <span>{language === 'vi' ? 'Phát nhạc & Âm thanh' : 'Playback & Audio'}</span>
          </div>

          {/* Background Play Switch */}
          <div className="flex items-center justify-between pt-1">
            <div className="pr-2">
              <p className={`text-xs font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
                {language === 'vi' ? 'Phát nhạc khi tắt màn hình' : 'Background Playback'}
              </p>
              <p className="text-[11px] text-zinc-400 leading-tight mt-0.5">
                {language === 'vi' ? 'Giữ nhạc phát liên tục khi khoá màn hình iOS / Android' : 'Keep playing when screen is locked'}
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
                {language === 'vi' ? 'Chuyển bài chéo (Crossfade)' : 'Crossfade'}
              </span>
              <span className="font-mono text-zinc-400">
                {(crossfadeDuration || 0) === 0 ? (language === 'vi' ? 'Tắt' : 'Off') : `${crossfadeDuration}s`}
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
                  {sec === 0 ? (language === 'vi' ? 'Tắt' : 'Off') : `${sec}s`}
                </button>
              ))}
            </div>
          </div>
        </div>

        {/* 3. Appearance & Theme Card */}
        <div className={`p-4 rounded-2xl border space-y-3.5 ${themeMode === 'light' ? 'bg-white border-slate-200 shadow-sm' : 'bg-[#111115] border-white/10'}`}>
          <div className="flex items-center gap-2 text-xs font-bold text-zinc-300">
            <Sparkles className="w-4 h-4" style={{ color: accentColor }} />
            <span>{language === 'vi' ? 'Giao diện & Màu chủ đạo' : 'Appearance & Theme'}</span>
          </div>

          {/* Dark / Light Toggle */}
          <div className="flex items-center justify-between">
            <span className={`text-xs font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
              {language === 'vi' ? 'Chế độ hiển thị' : 'Theme Mode'}
            </span>
            <button
              type="button"
              onClick={onToggleThemeMode}
              className="px-3 py-1.5 rounded-xl text-xs font-semibold bg-white/5 border border-white/10 text-zinc-300 flex items-center gap-1.5 cursor-pointer"
            >
              {themeMode === 'light' ? <Sun className="w-3.5 h-3.5 text-amber-400" /> : <Moon className="w-3.5 h-3.5 text-indigo-300" />}
              <span>{themeMode === 'light' ? (language === 'vi' ? 'Sáng' : 'Light') : (language === 'vi' ? 'Tối' : 'Dark')}</span>
            </button>
          </div>

          {/* Accent Color Swatches */}
          <div className="pt-2 border-t border-white/5 space-y-2">
            <p className={`text-xs font-semibold ${themeMode === 'light' ? 'text-slate-800' : 'text-white'}`}>
              {language === 'vi' ? 'Màu chủ đạo' : 'Accent Color'}
            </p>
            <div className="flex items-center gap-2.5 overflow-x-auto pb-1 no-scrollbar">
              {THEME_PALETTE.map((pal) => (
                <button
                  key={pal.hex}
                  type="button"
                  onClick={() => onUpdateAccentColor(pal.hex)}
                  className={`w-8 h-8 rounded-full border-2 flex items-center justify-center transition-transform cursor-pointer ${
                    accentColor.toLowerCase() === pal.hex.toLowerCase()
                      ? 'scale-110 border-white'
                      : 'border-transparent opacity-70'
                  }`}
                  style={{ backgroundColor: pal.hex }}
                >
                  {accentColor.toLowerCase() === pal.hex.toLowerCase() && (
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
            <span>{language === 'vi' ? 'Ngôn ngữ' : 'Language'}</span>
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
                {language === 'vi' ? 'Đồng bộ Cloud' : 'Cloud Sync'}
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
              <span>{isCloudSyncing ? (language === 'vi' ? 'Đang đồng bộ...' : 'Syncing...') : (language === 'vi' ? 'Đồng bộ ngay' : 'Sync Now')}</span>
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
                {language === 'vi' ? 'Hướng dẫn sử dụng' : 'Interactive App Guide'}
              </span>
              <div className="flex items-center gap-1.5">
                {onStartSpyJamOnboarding && (
                  <button
                    type="button"
                    onClick={onStartSpyJamOnboarding}
                    className="px-2.5 py-1 rounded-lg text-[11px] font-semibold border border-white/10 bg-white/5 hover:bg-white/10 text-white flex items-center gap-1 cursor-pointer transition-colors"
                  >
                    <Headphones className="w-3.5 h-3.5" style={{ color: accentColor }} />
                    <span>{language === 'vi' ? 'Spy Jam' : 'Spy Jam'}</span>
                  </button>
                )}
                <button
                  type="button"
                  onClick={onStartOnboarding}
                  className="px-3 py-1 rounded-lg text-[11px] font-semibold border border-white/10 bg-white/5 hover:bg-white/10 text-white flex items-center gap-1.5 cursor-pointer transition-colors"
                >
                  <Compass className="w-3.5 h-3.5" style={{ color: accentColor }} />
                  <span>{language === 'vi' ? 'Mở hướng dẫn' : 'Start Guide'}</span>
                </button>
              </div>
            </div>
          )}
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
                background: currentUser?.avatar ? 'transparent' : `linear-gradient(135deg, ${accentColor} 0%, #111115 100%)`,
              }}
            >
              {currentUser?.avatar ? (
                <img src={currentUser.avatar} alt="Avatar" referrerPolicy="no-referrer" className="w-full h-full object-cover" />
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
                title={language === 'vi' ? 'Xóa tìm kiếm' : 'Clear search'}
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
                  { key: 'account' as SettingsSectionKey, label: getTranslation(language, 'settings.navAccount'), icon: UserIcon },
                  { key: 'profile_appearance' as SettingsSectionKey, label: getTranslation(language, 'settings.navAppearance'), icon: Palette },
                  { key: 'account_status' as SettingsSectionKey, label: getTranslation(language, 'settings.navAccountStatus'), icon: ShieldCheck },
                ],
              },
              {
                groupLabel: getTranslation(language, 'settings.appGroup'),
                items: [
                  { key: 'playback' as SettingsSectionKey, label: language === 'vi' ? 'Phát nhạc & Âm thanh' : 'Playback', icon: Headphones },
                  { key: 'download_storage' as SettingsSectionKey, label: getTranslation(language, 'settings.navDownloads'), icon: FolderDown },
                  { key: 'cloud_sync' as SettingsSectionKey, label: getTranslation(language, 'settings.navCloud'), icon: Cloud },
                  { key: 'system' as SettingsSectionKey, label: getTranslation(language, 'settings.navSystem'), icon: Zap },
                  { key: 'language' as SettingsSectionKey, label: getTranslation(language, 'settings.navLanguage'), icon: Globe },
                  { key: 'activity_history' as SettingsSectionKey, label: getTranslation(language, 'settings.navHistory'), icon: Clock },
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
        <div className="w-full max-w-3xl mx-auto px-6 sm:px-8 py-7 space-y-10 pb-28">
          {/* ─── SECTION 1: ACCOUNT ─── */}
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
                  onClick={() => alert(getTranslation(language, 'settings.usernameManaged'))}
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
                  onClick={() => alert(getTranslation(language, 'settings.emailSyncedCloud'))}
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
                  onClick={() => alert(getTranslation(language, 'settings.phoneComingSoon'))}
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
                      {language === 'vi' ? 'Tài khoản Google bảo vệ & khôi phục' : 'Linked Google Recovery Account'}
                    </p>
                    <p className={`text-xs truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {currentUser?.email
                        ? currentUser.email
                        : language === 'vi'
                        ? 'Chưa liên kết Google (hãy đăng nhập Google để gắn)'
                        : 'Not linked (sign in with Google to connect)'}
                    </p>
                  </div>
                  {currentUser?.email ? (
                    <span className="text-[11px] px-2.5 py-1 rounded-full bg-emerald-500/10 border border-emerald-500/25 text-emerald-400 font-medium shrink-0 flex items-center gap-1">
                      <CheckCircle2 className="w-3 h-3" />
                      <span>{language === 'vi' ? 'Đã gắn Google' : 'Google Linked'}</span>
                    </span>
                  ) : (
                    <span className="text-[11px] px-2.5 py-1 rounded-full bg-amber-500/10 border border-amber-500/25 text-amber-300 font-medium shrink-0">
                      {language === 'vi' ? 'Chưa liên kết' : 'Not linked'}
                    </span>
                  )}
                </div>

                <div className="p-4 flex items-center justify-between gap-3 flex-wrap">
                  <div className="min-w-0">
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'settings.password')}
                    </p>
                    <p className={`text-xs font-mono mt-0.5 break-all ${
                      showCurrentPasswordPlain && recoverablePassword
                        ? (isLight ? 'text-slate-900 font-semibold' : 'text-white font-semibold')
                        : (isLight ? 'text-slate-500' : 'text-zinc-400')
                    }`}>
                      {showCurrentPasswordPlain
                        ? (recoverablePassword || (language === 'vi' ? 'Chưa lưu bản xem trước — bấm Đổi mật khẩu để đặt mật khẩu mới' : 'No preview saved — click Change Password to set a new one'))
                        : '••••••••••••'}
                    </p>
                  </div>
                  <div className="flex items-center gap-2 shrink-0 flex-wrap">
                    <button
                      type="button"
                      onClick={() => setShowCurrentPasswordPlain(p => !p)}
                      className={`${btnSecondaryCls} flex items-center gap-1.5`}
                    >
                      {showCurrentPasswordPlain ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                      <span>
                        {showCurrentPasswordPlain
                          ? language === 'vi'
                            ? 'Ẩn'
                            : 'Hide'
                          : language === 'vi'
                          ? 'Xem mật khẩu'
                          : 'Show Password'}
                      </span>
                    </button>
                    {showCurrentPasswordPlain && recoverablePassword && (
                      <button
                        type="button"
                        onClick={() => {
                          navigator.clipboard.writeText(recoverablePassword);
                          setCopiedCurrentPassword(true);
                          setTimeout(() => setCopiedCurrentPassword(false), 2000);
                        }}
                        className={`${btnSecondaryCls} flex items-center gap-1.5`}
                      >
                        {copiedCurrentPassword ? <CheckCheck className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                        <span>{copiedCurrentPassword ? (language === 'vi' ? 'Đã chép' : 'Copied') : 'Copy'}</span>
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={handleOpenChangePasswordModal}
                      className={btnSecondaryCls}
                    >
                      {language === 'vi' ? 'Đổi mật khẩu' : 'Change Password'}
                    </button>
                  </div>
                </div>

                <div className="p-4 space-y-3">
                  <div className="flex items-center justify-between gap-3">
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
                        {language === 'vi'
                          ? 'Bảo mật tài khoản bằng mã xác thực 6 số (RFC 6238 TOTP)'
                          : 'Protect your account with 6-digit verification codes (RFC 6238 TOTP)'}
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
                            {language === 'vi' ? 'Tắt 2FA' : 'Disable 2FA'}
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
                          <span>{language === 'vi' ? 'Kích hoạt 2FA' : 'Enable 2FA'}</span>
                        </button>
                      )}
                    </div>
                  </div>

                  {twoFactorEnabled && (
                    <div className={`pt-3 border-t ${dividerCls} space-y-2`}>
                      <span className={`text-[11px] font-medium block ${isLight ? 'text-slate-600' : 'text-zinc-300'}`}>
                        {language === 'vi' ? 'Áp dụng xác thực 2FA khi:' : 'Require 2FA verification on:'}
                      </span>
                      <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                        {([
                          {
                            id: 'both' as const,
                            title: language === 'vi' ? 'Cả hai (Khuyên dùng)' : 'Both (Recommended)',
                            desc: language === 'vi' ? 'Đăng nhập & Đặt lại mật khẩu' : 'Sign in & Password reset',
                          },
                          {
                            id: 'login' as const,
                            title: language === 'vi' ? 'Chỉ khi đăng nhập' : 'Sign in only',
                            desc: language === 'vi' ? 'Reset pass dùng mã Email' : 'Use Email code for reset',
                          },
                          {
                            id: 'reset_password' as const,
                            title: language === 'vi' ? 'Chỉ khi đặt lại mật khẩu' : 'Password reset only',
                            desc: language === 'vi' ? 'Đăng nhập bằng pass thường' : 'Sign in with password only',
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

            {/* Account Management: Pause & Delete Account */}
            {currentUser && (
              <div className="space-y-2.5 pt-2">
                <h3 className={`text-xs font-semibold uppercase tracking-wider ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {language === 'vi' ? 'Quản lý tài khoản' : 'Account Management'}
                </h3>
                <div className={`${cardCls} divide-y ${dividerCls}`}>
                  <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {language === 'vi' ? 'Tạm dừng tài khoản' : 'Pause Account'}
                      </p>
                      <p className={`text-xs mt-0.5 leading-relaxed ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {language === 'vi'
                          ? 'Tạm ẩn và đăng xuất tài khoản khỏi thiết bị này. Toàn bộ album, lịch sử và máy chủ được giữ nguyên; đăng nhập lại bất cứ lúc nào để mở lại.'
                          : 'Temporarily pause and sign out on this device. Your albums, history, and servers stay intact; sign back in anytime to reactivate.'}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => openAccountActionModal('pause')}
                      className={`${btnSecondaryCls} shrink-0 self-start sm:self-center`}
                    >
                      {language === 'vi' ? 'Tạm dừng' : 'Pause'}
                    </button>
                  </div>

                  <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                    <div className="min-w-0">
                      <p className={`text-xs font-semibold ${isLight ? 'text-rose-700' : 'text-rose-400'}`}>
                        {language === 'vi' ? 'Xóa tài khoản vĩnh viễn' : 'Delete Account'}
                      </p>
                      <p className={`text-xs mt-0.5 leading-relaxed ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {language === 'vi'
                          ? 'Xóa vĩnh viễn hồ sơ, album, danh sách yêu thích, lịch sử nghe và dữ liệu đồng bộ. Không thể hoàn tác.'
                          : 'Permanently delete your profile, albums, favorites, listening history, and synced cloud data. This cannot be undone.'}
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
                      <span>{language === 'vi' ? 'Xóa tài khoản' : 'Delete Account'}</span>
                    </button>
                  </div>
                </div>
              </div>
            )}
          </section>

          {/* ─── SECTION 2: PROFILE & APPEARANCE ─── */}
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

            {currentUser && onUpdateDisplayName && (
              <div className={`${cardCls} p-4 space-y-3`}>
                <div>
                  <h3 className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                    {language === 'vi' ? 'Tên hiển thị (Spy Jam & Hồ sơ)' : 'Display Name (Spy Jam & Profile)'}
                  </h3>
                  <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    @{currentUser.username}
                  </p>
                </div>
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    if (displayNameInput.trim()) {
                      onUpdateDisplayName(displayNameInput.trim());
                    }
                  }}
                  className="flex flex-col sm:flex-row gap-2.5"
                >
                  <input
                    type="text"
                    maxLength={32}
                    value={displayNameInput}
                    onChange={(e) => setDisplayNameInput(e.target.value)}
                    placeholder={language === 'vi' ? 'Nhập tên hiển thị...' : 'Enter display name...'}
                    className={`flex-1 px-3 py-2 rounded-lg text-xs border outline-none ${
                      isLight
                        ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                        : 'bg-[#16161c] border-white/[0.08] text-white focus:border-white/25'
                    }`}
                  />
                  <button
                    type="submit"
                    disabled={!displayNameInput.trim() || displayNameInput.trim() === currentUser.display_name}
                    className={`px-4 py-2 rounded-lg text-xs font-semibold transition-colors cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed shrink-0 ${
                      isLight
                        ? 'bg-slate-900 hover:bg-slate-800 text-white'
                        : 'bg-white hover:bg-zinc-200 text-black'
                    }`}
                  >
                    {language === 'vi' ? 'Lưu tên hiển thị' : 'Save Name'}
                  </button>
                </form>
              </div>
            )}

            {/* Avatar Section */}
            <div className={`${cardCls} p-4 space-y-4`}>
              <div className="flex items-center justify-between gap-2">
                <span className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  {getTranslation(language, 'profile.avatar')}
                </span>
                <div className="flex items-center gap-3">
                  {currentUser?.avatar && !currentUser.avatar.startsWith('data:image/svg+xml') && (
                    <button
                      type="button"
                      onClick={() =>
                        setPendingAvatarCrop({
                          src: currentUser.avatar || '',
                          isObjectUrl: false,
                        })
                      }
                      className={`text-xs flex items-center gap-1 cursor-pointer transition-colors ${
                        isLight ? 'text-slate-700 hover:text-slate-900' : 'text-zinc-300 hover:text-white'
                      }`}
                    >
                      <Crop className="w-3.5 h-3.5" />
                      <span>{language === 'vi' ? 'Cắt ảnh' : 'Crop'}</span>
                    </button>
                  )}
                  {currentUser?.avatar && (
                    <button
                      type="button"
                      onClick={handleClearAvatar}
                      className="text-xs text-red-400 hover:text-red-300 flex items-center gap-1 cursor-pointer transition-colors"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                      <span>{getTranslation(language, 'profile.deleteAvatar')}</span>
                    </button>
                  )}
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <button
                  type="button"
                  onClick={() => fileInputRef.current?.click()}
                  className={`py-2.5 px-4 rounded-lg border border-dashed flex items-center justify-center gap-2 text-xs font-medium cursor-pointer transition-colors ${
                    isLight
                      ? 'border-slate-300 hover:border-slate-500 bg-slate-50 hover:bg-slate-100 text-slate-800'
                      : 'border-white/[0.15] hover:border-white/35 bg-white/[0.02] hover:bg-white/[0.05] text-zinc-200'
                  }`}
                >
                  <Upload className="w-4 h-4 text-zinc-400" />
                  <span>{getTranslation(language, 'profile.uploadAvatar')}</span>
                </button>

                <button
                  type="button"
                  onClick={handleSyncGoogleAvatar}
                  disabled={isSyncingGoogleAvatar}
                  className={`py-2.5 px-4 rounded-lg border flex items-center justify-center gap-2 text-xs font-medium cursor-pointer transition-colors disabled:opacity-60 ${
                    isLight
                      ? 'border-slate-200 hover:bg-slate-100 bg-slate-50 text-slate-800'
                      : 'border-white/[0.08] hover:border-white/25 bg-white/[0.03] hover:bg-white/[0.06] text-zinc-200'
                  }`}
                >
                  <RefreshCw className={`w-3.5 h-3.5 text-zinc-400 ${isSyncingGoogleAvatar ? 'animate-spin' : ''}`} />
                  <span>
                    {isSyncingGoogleAvatar
                      ? language === 'vi'
                        ? 'Đang lấy ảnh Google...'
                        : 'Fetching Google photo...'
                      : language === 'vi'
                      ? 'Lấy Avatar từ Google'
                      : 'Sync Google Avatar'}
                  </span>
                </button>
              </div>

              <div>
                <p className={`text-xs mb-2.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {getTranslation(language, 'settings.avatarPresetPrompt')}
                </p>
                <div className="grid grid-cols-3 sm:grid-cols-6 gap-2.5">
                  {SPY_AVATARS.map((preset) => {
                    const isSelected = currentUser?.avatar === preset.svg;
                    return (
                      <button
                        key={preset.id}
                        type="button"
                        onClick={() => onUpdateAvatar(preset.svg)}
                        title={preset.name}
                        className={`p-2 rounded-xl border text-center flex flex-col items-center gap-1.5 transition-colors cursor-pointer ${
                          isSelected
                            ? isLight
                              ? 'bg-slate-100 border-slate-900'
                              : 'bg-white/[0.08] border-white/40'
                            : isLight
                            ? 'bg-white border-slate-200 hover:bg-slate-50'
                            : 'bg-white/[0.02] border-white/[0.06] hover:bg-white/[0.05] hover:border-white/15'
                        }`}
                      >
                        <div className="w-11 h-11 rounded-lg overflow-hidden border border-white/10">
                          <img src={preset.svg} alt={preset.name} className="w-full h-full object-cover" />
                        </div>
                        <span className={`text-[10px] font-medium truncate w-full ${
                          isSelected ? (isLight ? 'text-slate-900' : 'text-white') : (isLight ? 'text-slate-600' : 'text-zinc-400')
                        }`}>
                          {preset.name}
                        </span>
                      </button>
                    );
                  })}
                </div>
              </div>
            </div>

            {/* Theme Mode & Accent Color */}
            <div className={`${cardCls} p-4 space-y-5`}>
              <div>
                <span className={`text-xs font-semibold block mb-2.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  {getTranslation(language, 'profile.themeMode')}
                </span>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <button
                    type="button"
                    onClick={() => themeMode === 'light' && onToggleThemeMode()}
                    className={`p-3.5 rounded-xl border text-left flex items-center justify-between gap-3 transition-colors cursor-pointer bg-[#09090b] ${
                      themeMode === 'dark'
                        ? 'border-white/40 ring-1 ring-white/20'
                        : 'border-white/[0.08] opacity-80 hover:opacity-100'
                    }`}
                  >
                    <div className="flex items-center gap-3 overflow-hidden">
                      <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 bg-[#161620] border border-white/10">
                        <Moon className="w-4 h-4 text-zinc-200" />
                      </div>
                      <div className="overflow-hidden">
                        <p className="text-xs font-semibold truncate text-white">
                          {getTranslation(language, 'profile.darkStealth')}
                        </p>
                        <p className="text-[11px] truncate text-zinc-400">
                          {getTranslation(language, 'profile.darkStealthDesc')}
                        </p>
                      </div>
                    </div>
                    {themeMode === 'dark' && (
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
                    onClick={() => themeMode === 'dark' && onToggleThemeMode()}
                    className={`p-3.5 rounded-xl border text-left flex items-center justify-between gap-3 transition-colors cursor-pointer bg-white ${
                      themeMode === 'light'
                        ? 'border-slate-900 ring-1 ring-slate-900/20'
                        : 'border-slate-300 opacity-85 hover:opacity-100'
                    }`}
                  >
                    <div className="flex items-center gap-3 overflow-hidden">
                      <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 bg-amber-50 border border-amber-200">
                        <Sun className="w-4 h-4 text-amber-500" />
                      </div>
                      <div className="overflow-hidden">
                        <p className="text-xs font-semibold truncate text-slate-900">
                          {getTranslation(language, 'profile.lightDossier')}
                        </p>
                        <p className="text-[11px] truncate text-slate-500">
                          {getTranslation(language, 'profile.lightDossierDesc')}
                        </p>
                      </div>
                    </div>
                    {themeMode === 'light' && (
                      <div
                        className="w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0"
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                      >
                        <Check className="w-3 h-3" />
                      </div>
                    )}
                  </button>
                </div>
              </div>

              <div className={`pt-4 border-t ${dividerCls}`}>
                <span className={`text-xs font-semibold block mb-2.5 ${isLight ? 'text-slate-900' : 'text-white'}`}>
                  {getTranslation(language, 'profile.accentColor')}
                </span>
                <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                  {THEME_PALETTE.map((theme) => {
                    const isSelected = accentColor.toUpperCase() === theme.hex.toUpperCase();
                    return (
                      <button
                        key={theme.hex}
                        type="button"
                        onClick={() => onUpdateAccentColor(theme.hex)}
                        className={`p-2.5 rounded-xl border text-left flex items-center gap-2.5 transition-colors cursor-pointer ${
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
                          className="w-6 h-6 rounded-md flex items-center justify-center flex-shrink-0 border border-white/10"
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
                    value={accentColor}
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
                    {accentColor.toUpperCase()}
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
                {language === 'vi' ? 'Phát nhạc & Âm thanh' : 'Playback & Audio'}
              </h2>
              <p className={subtextCls}>
                {language === 'vi'
                  ? 'Điều chỉnh âm lượng phát nhạc chính, chuyển bài mượt (Crossfade) và phát nền.'
                  : 'Configure master music volume, smooth crossfade transitions, and background playback.'}
              </p>
            </div>

            <div className={`${cardCls} divide-y ${dividerCls}`}>
              {/* Master Music Volume Slider */}
              {onVolumeChange !== undefined && (
                <div className="p-4 space-y-2.5">
                  <div className="flex items-center justify-between gap-3">
                    <div className="flex items-center gap-2">
                      <Volume2 className="w-4 h-4 text-zinc-400" />
                      <span className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                        {language === 'vi' ? 'Âm lượng phát nhạc chính (Master)' : 'Master Playback Volume'}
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
                    {language === 'vi' ? '0% – 100% · Đồng bộ trực tiếp với thanh phát nhạc' : '0% – 100% · Synced directly with PlayerBar'}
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
                      {language === 'vi'
                        ? 'Phát nhạc nền khi tắt màn hình'
                        : 'Background Audio Playback'}
                    </p>
                    <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {isBackgroundPlayEnabled
                        ? language === 'vi'
                          ? 'Giữ nhạc phát & tự chuyển bài khi thu gọn hoặc khóa màn hình'
                          : 'Keep music playing when minimized or locked'
                        : language === 'vi'
                        ? 'Trình duyệt có thể tạm dừng nhạc khi khóa màn hình'
                        : 'Browser may pause playback when locked'}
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
              <div className="flex items-center justify-between gap-3">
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
                          {language === 'vi' ? 'Phiên bản Web PWA' : 'Web PWA Version'}
                        </p>
                        <span className="text-[11px] px-2 py-0.5 rounded bg-emerald-500/10 text-emerald-400 border border-emerald-500/25">
                          {language === 'vi' ? 'Tự động đồng bộ GitHub' : 'Auto-synced'}
                        </span>
                      </div>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {language === 'vi'
                          ? 'Bản Web luôn cập nhật trực tiếp từ GitHub Cloud.'
                          : 'Web app updates automatically from GitHub Cloud.'}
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

                  {/* Version updater */}
                  <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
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
                        <p className="text-xs text-emerald-400 mt-1">{updateStatusMsg}</p>
                      )}
                    </div>
                    <button
                      type="button"
                      onClick={handleManualCheckUpdate}
                      disabled={isCheckingUpdate}
                      className={`${btnSecondaryCls} flex items-center gap-1.5 disabled:opacity-50 self-start sm:self-auto shrink-0`}
                    >
                      <RefreshCw className={`w-3.5 h-3.5 ${isCheckingUpdate ? 'animate-spin' : ''}`} />
                      <span>
                        {isCheckingUpdate
                          ? getTranslation(language, 'settings.checking')
                          : getTranslation(language, 'settings.checkUpdate')}
                      </span>
                    </button>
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
                          {language === 'vi' ? 'Hướng dẫn sử dụng tương tác' : 'Interactive App Guide'}
                        </p>
                      </div>
                      <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                        {language === 'vi'
                          ? 'Xem hướng dẫn từng bước cách dùng Bảng bài hát (TrackTable), tìm kiếm đa nguồn, Album và Hàng chờ.'
                          : 'Walk through TrackTable filtering/sorting, multi-source search, Vinyl Albums, and Queue controls.'}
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
                          <span>{language === 'vi' ? 'Hướng dẫn Spy Jam' : 'Spy Jam Guide'}</span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={onStartOnboarding}
                        style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
                        className="px-3.5 py-1.5 rounded-lg text-xs font-semibold flex items-center gap-1.5 cursor-pointer hover:opacity-90 transition-opacity shadow-sm"
                      >
                        <Compass className="w-3.5 h-3.5" />
                        <span>{language === 'vi' ? 'Mở hướng dẫn' : 'Start Guide'}</span>
                      </button>
                    </div>
                  </div>

                  {onToggleShowOnboardingOnStartup && (
                    <div className="pt-2.5 border-t border-white/[0.06] flex items-center justify-between gap-4">
                      <div>
                        <p className={`text-xs font-medium ${isLight ? 'text-slate-800' : 'text-zinc-200'}`}>
                          {language === 'vi'
                            ? 'Hiện hướng dẫn khi mở ứng dụng'
                            : 'Show guide when app starts'}
                        </p>
                        <p className={`text-[11px] mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                          {language === 'vi'
                            ? 'Tự động hiện hướng dẫn tương tác sau mỗi bản cập nhật mới (có thể bấm Bỏ qua bất cứ lúc nào)'
                            : 'Automatically show interactive guide after each app update (can be skipped anytime)'}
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

              {/* Spytify Website Card */}
              <div className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <p className={`text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                      {getTranslation(language, 'website.title')}
                    </p>
                    <span className={`text-[10px] px-2 py-0.5 rounded border ${
                      isLight ? 'bg-slate-100 border-slate-200 text-slate-600' : 'bg-white/[0.05] border-white/[0.08] text-zinc-300'
                    }`}>
                      Vercel Live
                    </span>
                  </div>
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
                        {language === 'vi' ? 'Đặt lại mặc định' : 'Reset to default'}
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
              <div>
                <h2 className={headingCls}>{getTranslation(language, 'settings.navHistory')}</h2>
                <p className={subtextCls}>{getTranslation(language, 'settings.historyDescription')}</p>
              </div>

              {currentUser && (
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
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
                    {language === 'vi' ? 'Thiết lập Google Authenticator (2FA)' : 'Set Up Google Authenticator (2FA)'}
                  </h3>
                  <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                    {language === 'vi' ? 'Bảo vệ tài khoản' : 'Protect account'} @{currentUser.username}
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
                  <span>{language === 'vi' ? 'Tải app Authenticator' : 'Install Authenticator App'}</span>
                </p>
                <p className={`text-[11px] pl-6 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {language === 'vi' ? (
                    <>
                      Tải <strong className={isLight ? 'text-slate-900' : 'text-white'}>Google Authenticator</strong> hoặc <strong className={isLight ? 'text-slate-900' : 'text-white'}>Microsoft Authenticator</strong> từ App Store / Google Play về điện thoại.
                    </>
                  ) : (
                    <>
                      Download <strong className={isLight ? 'text-slate-900' : 'text-white'}>Google Authenticator</strong> or <strong className={isLight ? 'text-slate-900' : 'text-white'}>Microsoft Authenticator</strong> from the App Store / Google Play.
                    </>
                  )}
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
                  <span>{language === 'vi' ? 'Quét mã QR hoặc nhập khóa thủ công' : 'Scan QR code or enter key manually'}</span>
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
                    {language === 'vi' ? 'Khóa bí mật (Secret Key) để nhập thủ công:' : 'Secret Key for manual entry:'}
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
                          ? language === 'vi'
                            ? 'Đã sao chép'
                            : 'Copied'
                          : language === 'vi'
                          ? 'Sao chép'
                          : 'Copy'}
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
                      {language === 'vi' ? 'Nhập mã 6 chữ số từ app để xác nhận' : 'Enter 6-digit code from the app to verify'}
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
                      ? language === 'vi'
                        ? 'Đang kiểm tra...'
                        : 'Verifying...'
                      : language === 'vi'
                      ? 'Xác nhận & Kích hoạt'
                      : 'Verify & Enable'}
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
                  {language === 'vi' ? 'Tắt xác thực 2 lớp (2FA)?' : 'Disable Two-Factor Auth (2FA)?'}
                </h3>
                <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                  {language === 'vi' ? 'Tài khoản' : 'Account'} @{currentUser.username}
                </p>
              </div>
            </div>

            <p className={`text-xs leading-relaxed p-3 rounded-xl border ${
              isLight ? 'bg-slate-50 border-slate-200 text-slate-600' : 'bg-white/[0.025] border-white/[0.07] text-zinc-300'
            }`}>
              {language === 'vi' ? (
                <>
                  Khi tắt xác thực 2 lớp, tài khoản của bạn sẽ không còn được bảo vệ bởi mã từ ứng dụng <strong className={isLight ? 'text-slate-900' : 'text-white'}>Google Authenticator</strong>. Bất kỳ ai có mật khẩu đều có thể đăng nhập hoặc đặt lại mật khẩu trực tiếp.
                </>
              ) : (
                <>
                  Disabling 2FA removes verification codes from <strong className={isLight ? 'text-slate-900' : 'text-white'}>Google Authenticator</strong>. Anyone with your password will be able to sign in or reset your password directly.
                </>
              )}
            </p>

            <div className={`flex items-center justify-end gap-2 pt-2 border-t ${isLight ? 'border-slate-200' : 'border-white/[0.07]'}`}>
              <button
                type="button"
                onClick={() => setShowDisable2FaConfirmModal(false)}
                className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
                  isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
                }`}
              >
                {language === 'vi' ? 'Giữ lại 2FA' : 'Keep 2FA'}
              </button>
              <button
                type="button"
                onClick={handleConfirmDisable2Fa}
                className="px-4 py-2 rounded-xl text-xs font-semibold text-white bg-red-600 hover:bg-red-500 transition-colors cursor-pointer"
              >
                {language === 'vi' ? 'Xác nhận tắt 2FA' : 'Disable 2FA'}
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
                    {language === 'vi' ? 'Đổi mật khẩu tài khoản' : 'Change Account Password'}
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
                    {language === 'vi' ? 'Phương thức xác minh danh tính' : 'Identity Verification Method'}
                  </label>
                  <div className={`grid gap-2 ${twoFactorEnabled && hasLinkedGoogle ? 'grid-cols-3' : 'grid-cols-2'}`}>
                    {hasLinkedGoogle && !requires2FaForReset && (
                      <button
                        type="button"
                        onClick={() => setChangePasswordVerifyMode('google_linked')}
                        className={`p-2 rounded-xl text-left border text-[11px] flex items-center gap-1.5 cursor-pointer transition-colors ${
                          changePasswordVerifyMode === 'google_linked'
                            ? (isLight ? 'bg-slate-900 border-slate-900 text-white font-semibold' : 'bg-white/[0.11] border-white/25 text-white font-semibold')
                            : (isLight ? 'bg-slate-50 border-slate-200 text-slate-600 hover:text-slate-900' : 'bg-white/[0.025] border-white/[0.08] text-zinc-400 hover:text-white')
                        }`}
                      >
                        <CheckCircle2 className="w-3.5 h-3.5 shrink-0" />
                        <span className="truncate">{language === 'vi' ? 'Google liên kết' : 'Linked Google'}</span>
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
                        <span className="truncate">{language === 'vi' ? 'Mật khẩu cũ' : 'Current Password'}</span>
                      </button>
                    )}
                  </div>
                </div>
              )}

              {/* Input xác minh */}
              {requires2FaForReset || changePasswordVerifyMode === 'authenticator' ? (
                <div>
                  <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                    {language === 'vi' ? 'Mã xác thực Google Authenticator (6 chữ số)' : 'Google Authenticator Code (6 digits)'}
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
              ) : changePasswordVerifyMode === 'google_linked' && hasLinkedGoogle ? (
                <div className="p-3 rounded-xl bg-emerald-500/10 border border-emerald-500/20 text-emerald-400 text-xs leading-relaxed flex items-start gap-2">
                  <CheckCircle2 className="w-4 h-4 shrink-0 mt-0.5 text-emerald-400" />
                  <span>
                    {language === 'vi' ? (
                      <>
                        Đã xác minh qua tài khoản Google liên kết (<strong className={isLight ? 'text-slate-900' : 'text-white'}>{currentUser?.email}</strong>) — bạn có thể đặt mật khẩu mới ngay mà không cần nhớ mật khẩu cũ.
                      </>
                    ) : (
                      <>
                        Verified via linked Google account (<strong className={isLight ? 'text-slate-900' : 'text-white'}>{currentUser?.email}</strong>) — you can set a new password right away.
                      </>
                    )}
                  </span>
                </div>
              ) : (
                <div>
                  <label className={`block text-xs font-medium mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                    {language === 'vi' ? 'Mật khẩu hiện tại' : 'Current Password'}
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
                    {language === 'vi' ? 'Mật khẩu mới (8+ ký tự, gồm chữ và số)' : 'New Password (8+ chars, letters & numbers)'}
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
                        ? language === 'vi'
                          ? 'Ẩn'
                          : 'Hide'
                        : language === 'vi'
                        ? 'Hiện mật khẩu'
                        : 'Show password'}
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
                  placeholder={language === 'vi' ? 'Nhập mật khẩu mới...' : 'Enter new password...'}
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
                  {language === 'vi' ? 'Nhập lại mật khẩu mới' : 'Confirm New Password'}
                </label>
                <input
                  type={showNewPasswordPlain ? 'text' : 'password'}
                  required
                  minLength={8}
                  maxLength={64}
                  value={confirmNewPasswordInput}
                  onChange={(e) => setConfirmNewPasswordInput(e.target.value)}
                  placeholder={language === 'vi' ? 'Xác nhận mật khẩu mới...' : 'Confirm new password...'}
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
                    ? language === 'vi'
                      ? 'Đang cập nhật...'
                      : 'Updating...'
                    : language === 'vi'
                    ? 'Cập nhật mật khẩu'
                    : 'Update Password'}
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
                      ? language === 'vi'
                        ? 'Tạm dừng tài khoản'
                        : 'Pause Account'
                      : language === 'vi'
                      ? 'Xóa tài khoản vĩnh viễn'
                      : 'Delete Account Permanently'}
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
                  {language === 'vi'
                    ? 'Đăng xuất và xóa mật khẩu lưu nhanh khỏi thiết bị này để đảm bảo riêng tư.'
                    : 'Signs out and clears any quick-login password saved on this device.'}
                </li>
                <li>
                  {language === 'vi'
                    ? 'Giữ nguyên toàn bộ album, yêu thích và máy chủ; đăng nhập lại bằng Google hoặc mật khẩu để mở lại.'
                    : 'Keeps all albums, favorites, and servers safe; sign in again with Google or your password to reactivate.'}
                </li>
              </ul>
            ) : (
              <div className="space-y-3">
                <p className={`text-xs leading-relaxed ${isLight ? 'text-[#44403c]' : 'text-zinc-300'}`}>
                  {language === 'vi'
                    ? 'Hành động này sẽ xóa vĩnh viễn hồ sơ, album, danh sách yêu thích, lịch sử nghe và dữ liệu đồng bộ trên Cloud lẫn thiết bị này.'
                    : 'This will permanently erase your profile, albums, favorites, listening history, and synced data on both Cloud and this device.'}
                </p>
                <div>
                  <label className={`block text-[11px] font-medium mb-1.5 ${isLight ? 'text-[#57534e]' : 'text-zinc-400'}`}>
                    {language === 'vi'
                      ? `Nhập "${currentUser.username}" để xác nhận xóa:`
                      : `Type "${currentUser.username}" to confirm deletion:`}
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
                    ? language === 'vi'
                      ? 'Đang xử lý...'
                      : 'Pausing...'
                    : language === 'vi'
                    ? 'Xác nhận tạm dừng'
                    : 'Confirm Pause'}
                </button>
              ) : (
                <button
                  type="submit"
                  disabled={accountActionLoading || !matchesDeleteConfirmation(deleteConfirmInput, currentUser.username)}
                  className="px-4 py-2 rounded-xl text-xs font-semibold bg-rose-600 hover:bg-rose-500 text-white cursor-pointer transition-colors disabled:opacity-40 disabled:cursor-not-allowed"
                >
                  {accountActionLoading
                    ? language === 'vi'
                      ? 'Đang xóa...'
                      : 'Deleting...'
                    : language === 'vi'
                    ? 'Xóa vĩnh viễn'
                    : 'Delete Permanently'}
                </button>
              )}
            </form>
          </div>
        </div>
      )}
    </div>
  );
};
