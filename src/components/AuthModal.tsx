import { DEFAULT_API_ORIGIN } from '../services/apiAuth';
import React, { useState, useEffect, useRef } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { openUrl } from '@tauri-apps/plugin-opener';
import {
  X,
  Lock,
  User as UserIcon,
  Loader2,
  Mail,
  AlertTriangle,
  CheckCircle2,
  ArrowLeft,
  KeyRound,
  Trash2,
  Check,
  ShieldCheck,
  Eye,
  EyeOff,
  LogOut,
  ChevronRight,
  Home
} from 'lucide-react';
import { User } from '../types';
import { SpytifyBrandLogo } from './Icons';
import { verifyTotp } from '../services/totp';
import { mintSpytifyApiSession } from '../services/apiAuth';
import {
  isSupabaseConfigured,
  cloudRegisterUser,
  cloudLoginUser,
  cloudLoginOrLinkGoogleUser,
  cloudSetupUsernameAndPassword,
  cloudUpdateProfileIdentity,
  cloudLinkGoogleToExistingUser,
  cloudGetAccountSecurityStatus,
  cloudFindUserByEmail,
  cloudFindUserByUsernameOrEmail,
  cloudResetUserPassword,
  cloudVerifyTwoFactorCode,
  extractGoogleAvatarFromSessionUser,
  cloudFetchProfilesBasicByIds,
  isRealPasswordHash,
  getSupabaseClient
} from '../services/supabase';
import { getTranslation, LanguageCode } from '../locales/i18n';
import {
  USERNAME_MAX_LENGTH,
  DISPLAY_NAME_MAX_LENGTH,
  sanitizeUsernameInput,
  validateUsername,
  isValidUsername,
  validateDisplayName,
  isValidDisplayName,
  hasValidEmail,
  evaluatePasswordStrength,
  isOfficialSpytifyEmail,
  OFFICIAL_SPYTIFY_USERNAME,
  OFFICIAL_SPYTIFY_DISPLAY_NAME,
} from '../utils/authValidation';
import { PasswordStrengthMeter } from './PasswordStrengthMeter';
import {
  resolveWebOAuthRedirectUrl,
  WEB_OAUTH_PENDING_KEY,
  WEB_OAUTH_RETURN_PATH_KEY,
  PENDING_LINK_GOOGLE_UID_KEY,
  PASSWORD_RESET_OTP_ACTIVE_KEY,
} from '../utils/oauthRedirect';
import { ACCOUNT_POLICY_COPY, ACCOUNT_POLICY_VERSION } from '../data/accountPolicy';

export interface AccountSetupRequirements {
  needsEmail: boolean;
  needsUsername: boolean;
  needsDisplayName: boolean;
  needsPassword: boolean;
}

interface AuthModalProps {
  isOpen: boolean;
  onClose: () => void;
  onSuccess: (user: User) => void;
  language?: LanguageCode;
  isSpyJamOnly?: boolean;
  accentColor?: string;
  themeMode?: 'dark' | 'light';
  setupCredentialsUser?: User | null;
  setupRequirements?: AccountSetupRequirements | null;
  onCredentialsCompleted?: (updatedUser: User) => void;
  onLogoutForcedSetup?: () => void;
}

export interface SavedAccountProfile {
  id: string;
  username: string;
  displayName: string;
  email?: string | null;
  avatar?: string | null;
  lastLogin: number;
  savedPassword?: string;
}

const SAVED_ACCOUNTS_KEY = 'spytify_saved_account_profiles';

export const AuthModal: React.FC<AuthModalProps> = ({
  isOpen,
  onClose,
  onSuccess,
  language = 'vi',
  isSpyJamOnly = false,
  accentColor,
  themeMode = 'dark',
  setupCredentialsUser = null,
  setupRequirements = null,
  onCredentialsCompleted,
  onLogoutForcedSetup,
}) => {
  const effectiveAccent =
    accentColor ||
    (typeof window !== 'undefined' ? localStorage.getItem('spytify_accent_color') : null) ||
    '#ff2a55';
  const t = (key: string, params?: Record<string, string | number>) => getTranslation(language, `auth.${key}`, params);
  const passwordInputRef = useRef<HTMLInputElement>(null);
  const quickPasswordInputRef = useRef<HTMLInputElement>(null);

  // Tabs: 'login' | 'register' | 'forgot_password'
  const [activeTab, setActiveTab] = useState<'login' | 'register' | 'forgot_password'>('login');
  const [pendingCredentialUser, setPendingCredentialUser] = useState<User | null>(setupCredentialsUser);
  const [pendingSetupNeedsPassword, setPendingSetupNeedsPassword] = useState<boolean>(
    setupRequirements ? setupRequirements.needsPassword : true
  );
  const [setupDisplayNameInput, setSetupDisplayNameInput] = useState(
    isValidDisplayName(setupCredentialsUser?.display_name) ? setupCredentialsUser!.display_name! : ''
  );
  const [setupUsernameInput, setSetupUsernameInput] = useState(
    isValidUsername(setupCredentialsUser?.username, setupCredentialsUser?.email)
      ? setupCredentialsUser!.username
      : ''
  );
  const [setupPasswordInput, setSetupPasswordInput] = useState('');
  const [setupConfirmPasswordInput, setSetupConfirmPasswordInput] = useState('');
  const [showSetupPassword, setShowSetupPassword] = useState(false);
  const [setupRememberPassword, setSetupRememberPassword] = useState(false);
  const [setupStep, setSetupStep] = useState<1 | 2>(1);
  const [hasScrolledSetupPolicyToEnd, setHasScrolledSetupPolicyToEnd] = useState(false);
  const setupPolicyScrollRef = useRef<HTMLDivElement>(null);

  // Legacy account missing mandatory Google link
  const [pendingLinkGoogleUser, setPendingLinkGoogleUser] = useState<User | null>(null);
  const [pendingLinkGooglePassword, setPendingLinkGooglePassword] = useState('');
  const [pendingRememberChoice, setPendingRememberChoice] = useState(false);

  // Form states
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [showLoginPassword, setShowLoginPassword] = useState(false);
  const [quickPasswordInput, setQuickPasswordInput] = useState('');
  const [showQuickPassword, setShowQuickPassword] = useState(false);
  const [quickRememberPassword, setQuickRememberPassword] = useState(false);
  const [loading, setLoading] = useState(false);
  const [googleLoading, setGoogleLoading] = useState(false);
  const lastVerifiedOtpTokenRef = useRef<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);

  // Remember password state (default false for privacy unless user explicitly checks it)
  const [rememberPassword, setRememberPassword] = useState<boolean>(false);
  const [acceptedTerms, setAcceptedTerms] = useState<boolean>(false);
  const [showPolicyModal, setShowPolicyModal] = useState<boolean>(false);

  // Saved accounts state
  const [savedAccounts, setSavedAccounts] = useState<SavedAccountProfile[]>(() => {
    try {
      const stored = localStorage.getItem(SAVED_ACCOUNTS_KEY);
      if (stored) return JSON.parse(stored);
    } catch {}
    return [];
  });
  const [selectedSavedAccount, setSelectedSavedAccount] = useState<SavedAccountProfile | null>(null);
  const [loginModeTab, setLoginModeTab] = useState<'saved' | 'other'>(() =>
    savedAccounts.length > 0 ? 'saved' : 'other'
  );

  // Forgot password states
  const [forgotEmail, setForgotEmail] = useState('');
  const [resetCodeInput, setResetCodeInput] = useState('');
  const [newPasswordInput, setNewPasswordInput] = useState('');
  const [targetResetUser, setTargetResetUser] = useState<{
    id: string;
    username: string;
    email: string;
    two_factor_enabled?: boolean;
    two_factor_secret?: string | null;
    two_factor_scope?: 'both' | 'login' | 'reset_password' | null;
  } | null>(null);
  const [codeSentStep, setCodeSentStep] = useState(false);
  const [resetUserHas2Fa, setResetUserHas2Fa] = useState(false);

  // Email + OTP account registration states
  const [registerStep, setRegisterStep] = useState<'form' | 'policy' | 'otp'>('form');
  const [hasScrolledRegisterPolicyToEnd, setHasScrolledRegisterPolicyToEnd] = useState(false);
  const registerPolicyScrollRef = useRef<HTMLDivElement>(null);
  const [registerEmail, setRegisterEmail] = useState('');
  const [registerDisplayName, setRegisterDisplayName] = useState('');
  const [registerUsername, setRegisterUsername] = useState('');
  const [registerPassword, setRegisterPassword] = useState('');
  const [registerConfirmPassword, setRegisterConfirmPassword] = useState('');
  const [showRegisterPassword, setShowRegisterPassword] = useState(false);
  const [registerRememberPassword, setRegisterRememberPassword] = useState(true);
  const [registerAcceptedTerms, setRegisterAcceptedTerms] = useState(false);
  const [registerOtpInput, setRegisterOtpInput] = useState('');

  // Google Authenticator 2FA Verification States (Login for legacy email accounts)
  const [is2FaStep, setIs2FaStep] = useState(false);
  const [twoFactorCodeInput, setTwoFactorCodeInput] = useState('');
  const [pending2FaUser, setPending2FaUser] = useState<User | null>(null);
  const [pending2FaPassword, setPending2FaPassword] = useState('');

  // Sync forced setupCredentialsUser prop into mandatory credential setup screen
  useEffect(() => {
    if (isOpen && setupCredentialsUser) {
      setPendingCredentialUser(setupCredentialsUser);
      setPendingSetupNeedsPassword(setupRequirements ? setupRequirements.needsPassword : true);
      setSetupDisplayNameInput(
        isValidDisplayName(setupCredentialsUser.display_name)
          ? setupCredentialsUser.display_name
          : isOfficialSpytifyEmail(setupCredentialsUser.email)
            ? OFFICIAL_SPYTIFY_DISPLAY_NAME
            : ''
      );
      setSetupUsernameInput(
        isValidUsername(setupCredentialsUser.username, setupCredentialsUser.email)
          ? setupCredentialsUser.username
          : isOfficialSpytifyEmail(setupCredentialsUser.email)
            ? OFFICIAL_SPYTIFY_USERNAME
            : ''
      );
      setSetupPasswordInput('');
      setSetupConfirmPasswordInput('');
      setSetupStep(1);
      setHasScrolledSetupPolicyToEnd(false);
      setAcceptedTerms(false);
      setError(null);
      setSuccessMsg(null);
    } else if (!setupCredentialsUser && !isOpen) {
      setPendingCredentialUser(null);
      setSetupStep(1);
      setHasScrolledSetupPolicyToEnd(false);
    }
  }, [isOpen, setupCredentialsUser, setupRequirements]);

  const isScrolledToBottom = (el: HTMLDivElement): boolean => {
    return el.scrollTop + el.clientHeight >= el.scrollHeight - 16;
  };

  useEffect(() => {
    if (setupStep === 2 && setupPolicyScrollRef.current) {
      const el = setupPolicyScrollRef.current;
      if (el.scrollHeight <= el.clientHeight + 16) {
        setHasScrolledSetupPolicyToEnd(true);
        setAcceptedTerms(true);
      }
    }
  }, [setupStep, language]);

  useEffect(() => {
    if (registerStep === 'policy' && registerPolicyScrollRef.current) {
      const el = registerPolicyScrollRef.current;
      if (el.scrollHeight <= el.clientHeight + 16) {
        setHasScrolledRegisterPolicyToEnd(true);
        setRegisterAcceptedTerms(true);
      }
    }
  }, [registerStep, language]);

  // Reload saved accounts when opening modal from SQLite and localStorage
  useEffect(() => {
    if (!isOpen) return;

    // Luôn reset trạng thái quên mật khẩu & 2FA khi mở modal để tránh bị kẹt tài khoản trước đó
    setActiveTab('login');
    setCodeSentStep(false);
    setTargetResetUser(null);
    setResetCodeInput('');
    setNewPasswordInput('');
    setResetUserHas2Fa(false);
    setRegisterStep('form');
    setHasScrolledRegisterPolicyToEnd(false);
    setRegisterEmail('');
    setRegisterDisplayName('');
    setRegisterUsername('');
    setRegisterPassword('');
    setRegisterConfirmPassword('');
    setShowRegisterPassword(false);
    setRegisterRememberPassword(true);
    setRegisterAcceptedTerms(false);
    setRegisterOtpInput('');
    setIs2FaStep(false);
    setTwoFactorCodeInput('');
    setPending2FaUser(null);
    setPendingLinkGoogleUser(null);
    setPendingLinkGooglePassword('');
    setPendingRememberChoice(false);
    setQuickPasswordInput('');
    setShowQuickPassword(false);
    setQuickRememberPassword(false);
    setRememberPassword(false);
    setSetupRememberPassword(false);
    setSetupStep(1);
    setHasScrolledSetupPolicyToEnd(false);
    setAcceptedTerms(false);
    setShowPolicyModal(false);
    if (!setupCredentialsUser) {
      setPendingCredentialUser(null);
      setSetupPasswordInput('');
      setSetupConfirmPasswordInput('');
    }
    setGoogleLoading(false);
    setError(null);
    setSuccessMsg(null);

    let isMounted = true;
    const syncLocalAccounts = async () => {
      let storedList: SavedAccountProfile[] = [];
      try {
        const stored = localStorage.getItem(SAVED_ACCOUNTS_KEY);
        if (stored) {
          storedList = JSON.parse(stored);
        }
      } catch {}

      try {
        const dbUsers = await invoke<User[]>('auth_get_saved_accounts');
        if (isMounted && Array.isArray(dbUsers) && dbUsers.length > 0) {
          const byId = new Map<string, SavedAccountProfile>();
          // Add existing accounts from localStorage first (preserves saved passwords)
          storedList.forEach(acc => byId.set(acc.id, acc));
          // Merge with all local accounts from SQLite database
          dbUsers.forEach(u => {
            const prev = byId.get(u.id);
            byId.set(u.id, {
              id: u.id,
              username: u.username,
              displayName: u.display_name || u.username,
              email: u.email || null,
              avatar: u.avatar || prev?.avatar || null,
              savedPassword: prev?.savedPassword,
              lastLogin: prev?.lastLogin || Date.now(),
            });
          });
          const merged = Array.from(byId.values());
          if (merged.length > 0) {
            setSavedAccounts(merged);
            localStorage.setItem(SAVED_ACCOUNTS_KEY, JSON.stringify(merged));
            setLoginModeTab('saved');
            if (!selectedSavedAccount) {
              setSelectedSavedAccount(merged[0]);
              setIdentifier(merged[0].username || merged[0].email || '');
              if (merged[0].savedPassword) {
                setPassword(merged[0].savedPassword);
              }
            }
            // Backfill Google avatars from Supabase Cloud & active Google session
            if (isSupabaseConfigured()) {
              (async () => {
                try {
                  const cloudMap = await cloudFetchProfilesBasicByIds(merged.map(a => a.id));
                  let sessionAvatar: string | null = null;
                  let sessionEmail: string | null = null;
                  try {
                    const sb = getSupabaseClient();
                    const { data: sessData } = (await sb?.auth.getSession()) || {};
                    if (sessData?.session?.user?.email) {
                      sessionEmail = sessData.session.user.email.trim().toLowerCase();
                      sessionAvatar = await extractGoogleAvatarFromSessionUser(
                        sessData.session.user,
                        sessData.session.provider_token
                      );
                    }
                  } catch {}
                  if (!isMounted) return;
                  let changed = false;
                  const backfilled = merged.map(acc => {
                    const cloudAv = cloudMap[acc.id]?.avatar;
                    const matchSessAv =
                      sessionEmail && acc.email?.toLowerCase() === sessionEmail ? sessionAvatar : null;
                    const bestAv =
                      acc.avatar && acc.avatar.startsWith('data:image/')
                        ? acc.avatar
                        : matchSessAv || cloudAv || acc.avatar || null;
                    if (bestAv && bestAv !== acc.avatar) {
                      changed = true;
                      invoke('auth_update_avatar', { userId: acc.id, avatar: bestAv }).catch(() => {});
                      return { ...acc, avatar: bestAv };
                    }
                    return acc;
                  });
                  if (changed && isMounted) {
                    setSavedAccounts(backfilled);
                    localStorage.setItem(SAVED_ACCOUNTS_KEY, JSON.stringify(backfilled));
                    setSelectedSavedAccount(prev =>
                      prev ? backfilled.find(b => b.id === prev.id) || prev : prev
                    );
                  }
                } catch {}
              })();
            }
          } else {
            setLoginModeTab('other');
          }
          return;
        }
      } catch (err) {
        console.warn('Could not load accounts from SQLite:', err);
      }

      if (isMounted) {
        if (storedList.length > 0) {
          setSavedAccounts(storedList);
          setLoginModeTab('saved');
          if (!selectedSavedAccount) {
            setSelectedSavedAccount(storedList[0]);
            setIdentifier(storedList[0].username || storedList[0].email || '');
            if (storedList[0].savedPassword) {
              setPassword(storedList[0].savedPassword);
            }
          }
        } else {
          setLoginModeTab('other');
        }
      }
    };

    syncLocalAccounts();

    return () => {
      isMounted = false;
    };
  }, [isOpen]);

  if (!isOpen) return null;

  const saveAccountProfileToStorage = (u: User, pwd?: string, shouldSavePwd?: boolean) => {
    try {
      const allowSave = shouldSavePwd !== undefined ? shouldSavePwd : rememberPassword;
      localStorage.setItem('spytify_remember_password', allowSave ? 'true' : 'false');
      let currentSaved: SavedAccountProfile[] = savedAccounts;
      try {
        const raw = localStorage.getItem(SAVED_ACCOUNTS_KEY);
        if (raw) currentSaved = JSON.parse(raw);
      } catch {}

      const existingAccount = currentSaved.find(a => a.id === u.id || a.username.toLowerCase() === u.username.toLowerCase());
      const profile: SavedAccountProfile = {
        id: u.id,
        username: u.username,
        displayName: u.display_name || u.username,
        email: u.email || null,
        avatar: u.avatar || existingAccount?.avatar || null,
        lastLogin: Date.now(),
        savedPassword: allowSave ? (pwd || existingAccount?.savedPassword) : undefined,
      };
      const existing = currentSaved.filter(a => a.id !== u.id && a.username.toLowerCase() !== u.username.toLowerCase());
      const updated = [profile, ...existing].slice(0, 50); // Cho phép lưu tối đa 50 tài khoản trên máy
      setSavedAccounts(updated);
      localStorage.setItem(SAVED_ACCOUNTS_KEY, JSON.stringify(updated));
    } catch {}
    const effectivePwd = pwd?.trim();
    if (effectivePwd) {
      void mintSpytifyApiSession(u.username || u.email || u.id, effectivePwd);
    }
  };

  const handleForgetSavedPassword = (e: React.MouseEvent, id: string) => {
    e.stopPropagation();
    const updated = savedAccounts.map(a => (a.id === id ? { ...a, savedPassword: undefined } : a));
    setSavedAccounts(updated);
    try {
      localStorage.setItem(SAVED_ACCOUNTS_KEY, JSON.stringify(updated));
    } catch {}
    if (selectedSavedAccount?.id === id) {
      setSelectedSavedAccount(prev => (prev ? { ...prev, savedPassword: undefined } : null));
      setPassword('');
      setQuickPasswordInput('');
      setRememberPassword(false);
    }
  };

  const handleRemoveSavedAccount = (e: React.MouseEvent, id: string) => {
    e.stopPropagation();
    const updated = savedAccounts.filter(a => a.id !== id);
    setSavedAccounts(updated);
    try {
      localStorage.setItem(SAVED_ACCOUNTS_KEY, JSON.stringify(updated));
    } catch {}
    if (selectedSavedAccount?.id === id) {
      if (updated.length > 0) {
        setSelectedSavedAccount(updated[0]);
        setIdentifier(updated[0].username || updated[0].email || '');
        setPassword(updated[0].savedPassword || '');
        setQuickPasswordInput('');
      } else {
        setSelectedSavedAccount(null);
        setIdentifier('');
        setPassword('');
        setQuickPasswordInput('');
        setLoginModeTab('other');
      }
    }
  };

  const handlePickSavedAccount = (acc: SavedAccountProfile) => {
    setSelectedSavedAccount(acc);
    setIdentifier(acc.username || acc.email || '');
    if (acc.email) {
      setForgotEmail(acc.email);
    } else if (acc.username) {
      setForgotEmail(acc.username);
    }
    setCodeSentStep(false);
    setTargetResetUser(null);
    setResetCodeInput('');
    setNewPasswordInput('');
    setResetUserHas2Fa(false);
    setQuickPasswordInput('');
    setShowQuickPassword(false);
    setQuickRememberPassword(false);
    if (acc.savedPassword) {
      setPassword(acc.savedPassword);
      setRememberPassword(true);
    } else {
      setPassword('');
      setRememberPassword(false);
      setTimeout(() => quickPasswordInputRef.current?.focus(), 40);
    }
    setError(null);
    setSuccessMsg(null);
  };

  const handleUseOtherAccount = () => {
    setSelectedSavedAccount(null);
    setIdentifier('');
    setPassword('');
    setLoginModeTab('other');
    setForgotEmail('');
    setCodeSentStep(false);
    setTargetResetUser(null);
    setResetCodeInput('');
    setNewPasswordInput('');
    setResetUserHas2Fa(false);
    setError(null);
    setSuccessMsg(null);
  };

  const handleOpenForgotPassword = () => {
    setActiveTab('forgot_password');
    setError(null);
    setSuccessMsg(null);
    setCodeSentStep(false);
    setTargetResetUser(null);
    setResetCodeInput('');
    setNewPasswordInput('');
    setResetUserHas2Fa(false);

    const currentAccount = selectedSavedAccount || savedAccounts.find(a => 
      a.username.toLowerCase() === identifier.trim().toLowerCase() ||
      a.email?.toLowerCase() === identifier.trim().toLowerCase()
    );

    if (currentAccount?.email) {
      setForgotEmail(currentAccount.email);
    } else if (identifier.trim()) {
      setForgotEmail(identifier.trim());
    } else {
      setForgotEmail('');
    }
  };

  // Shared credential login helper (used by both Username+Password form & Quick Login Confirm button)
  const authenticateWithCredentials = async (rawIdentifier: string, pwd: string, explicitRemember?: boolean) => {
    const effectiveRemember = explicitRemember !== undefined ? explicitRemember : rememberPassword;
    let user: User | null = null;
    const cleanUsername = rawIdentifier.trim().replace(/^@+/, '');
    try {
      user = await invoke<User>('auth_login', {
        username: cleanUsername,
        password: pwd,
      });
    } catch (localErr) {
      if (isSupabaseConfigured()) {
        user = await cloudLoginUser(rawIdentifier.trim(), pwd);
      }
      if (!user) throw localErr;
    }

    if (!user) return;

    // 1. Check 2FA requirement
    let has2Fa = Boolean(user.two_factor_enabled && (user.two_factor_secret || isSupabaseConfigured()));
    let scope = user.two_factor_scope || 'both';
    try {
      const check2fa = await invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: user.id });
      if (check2fa && check2fa[0]) {
        has2Fa = true;
        user.two_factor_enabled = true;
        if (check2fa[1]) user.two_factor_secret = check2fa[1];
        if (check2fa[2]) {
          scope = check2fa[2] as 'both' | 'login' | 'reset_password';
          user.two_factor_scope = scope;
        }
      }
    } catch {}

    const require2FaForLogin = has2Fa && (scope === 'both' || scope === 'login');
    if (require2FaForLogin) {
      setPending2FaUser(user);
      setPending2FaPassword(pwd);
      setPendingRememberChoice(effectiveRemember);
      setTwoFactorCodeInput('');
      setIs2FaStep(true);
      return;
    }

    // 2. Ensure account has Google linked (mandatory for all accounts!)
    let hasGoogle = Boolean(user.email && user.email.includes('@'));
    if (isSupabaseConfigured()) {
      try {
        const creds = await invoke<[string, string] | null>('auth_get_credentials', { userId: user.id });
        if (creds) {
          await cloudRegisterUser(user, user.email || null, creds[0], creds[1]);
        }
        const status = await cloudGetAccountSecurityStatus(user.id);
        if (status?.hasGoogle) {
          hasGoogle = true;
          if (!user.email && status.email) user = { ...user, email: status.email };
        }
      } catch {}
    }

    if (!hasGoogle) {
      setPendingLinkGoogleUser(user);
      setPendingLinkGooglePassword(pwd);
      setPendingRememberChoice(effectiveRemember);
      setError(null);
      return;
    }

    saveAccountProfileToStorage(user, pwd, effectiveRemember);
    onSuccess(user);
    onClose();
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setSuccessMsg(null);

    const rawIdentifier = identifier.trim() || selectedSavedAccount?.username || selectedSavedAccount?.email || '';
    if (!rawIdentifier) {
      setError(t('identifierRequired'));
      return;
    }
    if (!password) {
      setError(language === 'vi' ? 'Vui lòng nhập mật khẩu hoặc dùng Đăng nhập nhanh / Google.' : 'Please enter password.');
      return;
    }

    setLoading(true);
    try {
      await authenticateWithCredentials(rawIdentifier, password, rememberPassword);
    } catch (err: unknown) {
      setError(typeof err === 'string' ? err : t('credentialsInvalid'));
    } finally {
      setLoading(false);
    }
  };

  // Dedicated Quick Login Confirm button handler — STRICT PRIVACY: requires password whenever account did NOT save password!
  const handleConfirmQuickLogin = async (e?: React.FormEvent) => {
    if (e) e.preventDefault();
    const target = selectedSavedAccount || savedAccounts[0];
    if (!target) return;
    setError(null);
    setSuccessMsg(null);

    if (target.savedPassword) {
      setLoading(true);
      try {
        await authenticateWithCredentials(target.username || target.email || target.id, target.savedPassword, true);
      } catch (err: unknown) {
        setError(typeof err === 'string' ? err : t('credentialsInvalid'));
      } finally {
        setLoading(false);
      }
      return;
    }

    // Account did NOT opt in to save password -> MUST require typing password right here (never auto-login or bypass!)
    if (!quickPasswordInput) {
      let hasRealPassword = true;
      try {
        const creds = await invoke<[string, string] | null>('auth_get_credentials', { userId: target.id });
        if (!creds || !isRealPasswordHash(creds[0])) {
          hasRealPassword = false;
        }
      } catch {}
      if (!hasRealPassword && isSupabaseConfigured()) {
        try {
          const status = await cloudGetAccountSecurityStatus(target.id);
          if (status?.hasPassword) hasRealPassword = true;
        } catch {}
      }

      setError(
        !hasRealPassword
          ? `Tài khoản @${target.username} chưa đặt mật khẩu — vui lòng sang tab "Tài khoản khác" và nhấn Đăng nhập Google để xác minh chính chủ.`
          : `Tài khoản @${target.username} chưa bật lưu mật khẩu — vui lòng nhập mật khẩu để đảm bảo riêng tư.`
      );
      setTimeout(() => quickPasswordInputRef.current?.focus(), 40);
      return;
    }

    setLoading(true);
    try {
      await authenticateWithCredentials(target.username || target.email || target.id, quickPasswordInput, quickRememberPassword);
    } catch (err: unknown) {
      setError(typeof err === 'string' ? err : t('credentialsInvalid'));
    } finally {
      setLoading(false);
    }
  };

  const handleModalClose = () => {
    if (pendingCredentialUser || pendingLinkGoogleUser) {
      return; // Mandatory setup / Google link cannot be dismissed without completing or logging out
    }
    onClose();
  };

  // ──────── 2. FORGOT PASSWORD & RECOVERY FLOW ────────
  const handleVerify2FaLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!pending2FaUser || (!pending2FaUser.two_factor_secret && !isSupabaseConfigured())) return;
    setLoading(true);
    setError(null);
    try {
      let isValid = false;
      if (pending2FaUser.two_factor_secret) {
        isValid = await verifyTotp(twoFactorCodeInput, pending2FaUser.two_factor_secret);
      } else {
        const serverValid = await cloudVerifyTwoFactorCode(pending2FaUser.id, twoFactorCodeInput);
        isValid = Boolean(serverValid);
      }
      if (!isValid) {
        setError('Mã xác thực Google Authenticator (6 chữ số) không chính xác hoặc đã hết hạn!');
        setLoading(false);
        return;
      }

      // Check Google link requirement after 2FA too
      let verifiedUser = pending2FaUser;
      let hasGoogle = Boolean(verifiedUser.email && verifiedUser.email.includes('@'));
      if (isSupabaseConfigured()) {
        try {
          const creds = await invoke<[string, string] | null>('auth_get_credentials', { userId: verifiedUser.id });
          if (creds) {
            await cloudRegisterUser(verifiedUser, verifiedUser.email || null, creds[0], creds[1]);
          }
          const status = await cloudGetAccountSecurityStatus(verifiedUser.id);
          if (status?.hasGoogle) {
            hasGoogle = true;
            if (!verifiedUser.email && status.email) verifiedUser = { ...verifiedUser, email: status.email };
          }
        } catch {}
      }
      if (!hasGoogle) {
        setIs2FaStep(false);
        setPending2FaUser(null);
        setPendingLinkGoogleUser(verifiedUser);
        setPendingLinkGooglePassword(pending2FaPassword);
        setLoading(false);
        return;
      }

      saveAccountProfileToStorage(verifiedUser, pending2FaPassword, pendingRememberChoice);
      onSuccess(verifiedUser);
      onClose();
    } catch (err: any) {
      setError(err?.message || 'Lỗi khi kiểm tra mã 2FA. Vui lòng thử lại!');
    } finally {
      setLoading(false);
    }
  };

    const OTP_COOLDOWN_SECS = 30;
  const OTP_COOLDOWN_KEY = 'spytify_otp_last_sent_at';
  const [otpCooldown, setOtpCooldown] = useState(0);

  useEffect(() => {
    try {
      const last = Number(localStorage.getItem(OTP_COOLDOWN_KEY) || 0);
      if (Number.isFinite(last) && last > 0) {
        const remaining = Math.ceil((OTP_COOLDOWN_SECS * 1000 - (Date.now() - last)) / 1000);
        if (remaining > 0) setOtpCooldown(remaining);
      }
    } catch {}
  }, []);

  useEffect(() => {
    if (otpCooldown <= 0) return;
    const timer = window.setInterval(() => {
      setOtpCooldown(prev => (prev <= 1 ? 0 : prev - 1));
    }, 1000);
    return () => window.clearInterval(timer);
  }, [otpCooldown]);

  const markOtpSent = () => {
    try {
      localStorage.setItem(OTP_COOLDOWN_KEY, String(Date.now()));
    } catch {}
    setOtpCooldown(OTP_COOLDOWN_SECS);
  };
const sendEmailRecoveryOtp = async (cleanMail: string): Promise<void> => {
    const client = getSupabaseClient();
    if (!client) {
      throw new Error(
        language === 'vi'
          ? 'Chưa kết nối Supabase Cloud để gửi mã OTP qua Email.'
          : 'Supabase Cloud is not configured to send Email OTP.'
      );
    }

    // Preferred path: our own API proxy applies IP + per-email rate limits.
  try {
    const proxyRes = await fetch(`${DEFAULT_API_ORIGIN}/api/otp`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: cleanMail, createUser: true }),
    });
    if (proxyRes.ok) return;
    if (proxyRes.status === 429) {
      throw new Error(
        language === 'vi'
          ? 'Bạn thao tác hơi nhanh, vui lòng đợi khoảng 30 giây rồi gửi lại mã.'
          : 'Too many requests. Please wait ~30 seconds before requesting another code.'
      );
    }
    // Other proxy failures fall through to the direct Supabase call.
  } catch (proxyErr: any) {
    if (proxyErr?.message && /30 (giây|seconds)/i.test(proxyErr.message)) throw proxyErr;
  }

  const { error: otpErr } = await client.auth.signInWithOtp({
      email: cleanMail,
      options: {
        shouldCreateUser: true,
      },
    });

    if (otpErr) {
      const rawMsg = String(otpErr.message || '');
      const lower = rawMsg.toLowerCase();
      if (lower.includes('rate limit') || lower.includes('security purposes') || lower.includes('seconds')) {
        throw new Error(
          language === 'vi'
            ? 'Bạn thao tác hơi nhanh, vui lòng đợi khoảng 60 giây rồi gửi lại mã.'
            : 'Too many requests. Please wait ~60 seconds before requesting another code.'
        );
      }
      throw new Error(rawMsg || (language === 'vi' ? 'Không thể gửi email OTP.' : 'Failed to send Email OTP.'));
    }
  };

  const verifyEmailOtpToken = async (cleanMail: string, rawToken: string): Promise<boolean> => {
    const cleanToken = rawToken.trim();
    if (cleanToken.length < 6) return false;
    const client = getSupabaseClient();
    if (!client) {
      throw new Error(
        language === 'vi'
          ? 'Chưa kết nối Supabase Cloud để xác minh mã Email OTP.'
          : 'Supabase Cloud is not configured to verify Email OTP.'
      );
    }
    try {
      try {
        sessionStorage.setItem(PASSWORD_RESET_OTP_ACTIVE_KEY, '1');
      } catch {}
      const { data: verifyData, error: verifyErr } = await client.auth.verifyOtp({
        email: cleanMail,
        token: cleanToken,
        type: 'email',
      });
      lastVerifiedOtpTokenRef.current = !verifyErr ? (verifyData?.session?.access_token || null) : null;
      await client.auth.signOut({ scope: 'local' }).catch(() => {});
      return !verifyErr && Boolean(verifyData?.session || verifyData?.user);
    } finally {
      try {
        sessionStorage.removeItem(PASSWORD_RESET_OTP_ACTIVE_KEY);
      } catch {}
    }
  };

  const handleSendRecoveryCode = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setSuccessMsg(null);
    const cleanInput = forgotEmail.trim();
    if (!cleanInput) {
      setError(language === 'vi' ? 'Vui lòng nhập Email hoặc Tên tài khoản' : 'Please enter Email or Username');
      return;
    }

    setLoading(true);
    try {
      // 1. Kiểm tra tài khoản bằng username hoặc email trong Supabase Cloud hoặc Local
      let foundUser: {
        id: string;
        username: string;
        display_name: string;
        email: string;
        two_factor_enabled?: boolean;
        two_factor_secret?: string | null;
        two_factor_scope?: 'both' | 'login' | 'reset_password' | null;
      } | null = null;
      if (isSupabaseConfigured()) {
        foundUser = await cloudFindUserByUsernameOrEmail(cleanInput);
      }
      
      if (!foundUser) {
        const cleanLower = cleanInput.toLowerCase();
        const cleanUsername = cleanInput.replace(/^@+/, '').toLowerCase();
        // Fallback kiểm tra savedAccounts hoặc SQLite
        const matchedSaved = savedAccounts.find(a =>
          a.email?.toLowerCase() === cleanLower ||
          a.username.toLowerCase() === cleanUsername
        );
        if (matchedSaved && matchedSaved.email) {
          foundUser = {
            id: matchedSaved.id,
            username: matchedSaved.username,
            display_name: matchedSaved.displayName || matchedSaved.username,
            email: matchedSaved.email,
          };
        } else {
          try {
            const localUsers = await invoke<User[]>('auth_get_saved_accounts');
            const foundLocal = localUsers?.find(u =>
              u.email?.toLowerCase() === cleanLower ||
              u.username.toLowerCase() === cleanUsername
            );
            if (foundLocal && foundLocal.email) {
              foundUser = {
                id: foundLocal.id,
                username: foundLocal.username,
                display_name: foundLocal.display_name,
                email: foundLocal.email,
                two_factor_enabled: foundLocal.two_factor_enabled,
                two_factor_secret: foundLocal.two_factor_secret,
                two_factor_scope: foundLocal.two_factor_scope,
              };
            }
          } catch {}
        }
      }

      if (!foundUser || !foundUser.email) {
        setError(language === 'vi' ? 'Không tìm thấy tài khoản hoặc tài khoản chưa có Email liên kết.' : t('emailNotFound'));
        setLoading(false);
        return;
      }

      const cleanMail = foundUser.email.toLowerCase();

      // Kiểm tra xem tài khoản này có bật 2FA (Google Authenticator) và scope có bao gồm đặt lại mật khẩu không
      let has2Fa = false;
      let scope = foundUser.two_factor_scope || 'both';
      try {
        const check2fa = await invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: foundUser.id });
        if (check2fa && check2fa[0] && check2fa[1]) {
          has2Fa = true;
          foundUser.two_factor_enabled = true;
          foundUser.two_factor_secret = check2fa[1];
          if (check2fa[2]) {
            scope = check2fa[2] as 'both' | 'login' | 'reset_password';
            foundUser.two_factor_scope = scope;
          }
        }
      } catch {}

      setTargetResetUser(foundUser);
      const require2FaForReset = has2Fa && (scope === 'both' || scope === 'reset_password');
      setResetUserHas2Fa(require2FaForReset);

      if (require2FaForReset) {
        // Tài khoản yêu cầu 2FA khi đặt lại mật khẩu: Xác minh trực tiếp qua mã Google Authenticator
        setCodeSentStep(true);
        setSuccessMsg(
          language === 'vi'
            ? 'Tài khoản yêu cầu bảo mật 2FA. Vui lòng mở ứng dụng Google Authenticator trên điện thoại để lấy mã xác thực 6 chữ số.'
            : 'Two-factor authentication is required. Please enter the 6-digit code from your Authenticator app.'
        );
      } else {
        // Tài khoản không yêu cầu 2FA cho đặt lại mật khẩu: Gửi OTP thật qua Supabase Auth + Custom SMTP (Resend)
        await sendEmailRecoveryOtp(cleanMail);
        setCodeSentStep(true);
        setSuccessMsg(t('resetCodeSent'));
      }
    } catch (err: any) {
      setError(err?.message || 'Không thể gửi mã khôi phục lúc này.');
    } finally {
      setLoading(false);
    }
  };

  const handleConfirmResetPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setSuccessMsg(null);

    if (!targetResetUser) return;
    const pwdCheck = evaluatePasswordStrength(newPasswordInput, language);
    if (!pwdCheck.isValid) {
      setError(pwdCheck.error || t('passwordPlaceholder'));
      return;
    }

    const cleanMail = targetResetUser.email.toLowerCase();
    const cleanToken = resetCodeInput.trim();
    let valid = false;

    setLoading(true);
    try {
      // 1. Nếu tài khoản yêu cầu 2FA khi đặt lại mật khẩu, xác minh bằng mã Google Authenticator (TOTP)
      if (resetUserHas2Fa) {
        try {
          const serverTotp = await cloudVerifyTwoFactorCode(targetResetUser.id, cleanToken);
          if (serverTotp === true) {
            valid = true;
          } else if (serverTotp === null) {
            const check2fa = await invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: targetResetUser.id });
            if (check2fa && check2fa[0] && check2fa[1]) {
              const isValidTotp = await verifyTotp(cleanToken, check2fa[1]);
              if (isValidTotp) {
                valid = true;
              }
            }
          }
        } catch {}
      } else if (cleanToken.length >= 6) {
        // 2. Xác minh OTP thật qua Supabase Auth verifyOtp
        valid = await verifyEmailOtpToken(cleanMail, cleanToken);
      }

      if (!valid) {
        setError(
          resetUserHas2Fa
            ? (language === 'vi' ? 'Mã xác thực 2FA (Google Authenticator) không đúng hoặc đã hết hạn.' : 'Invalid or expired 2FA Authenticator code.')
            : t('invalidCode')
        );
        return;
      }

      // 1. Cập nhật mật khẩu trong SQLite nội bộ bằng Rust
      const [newHash, newSalt] = await invoke<[string, string]>('auth_update_password', {
        userId: targetResetUser.id,
        newPassword: newPasswordInput,
      });

      // 2. Đồng bộ mật khẩu mới lên Cloud (kèm bằng chứng OTP / 2FA đã xác minh)
      if (isSupabaseConfigured()) {
        await cloudResetUserPassword(targetResetUser.id, newHash, newSalt, {
          newPasswordPlain: newPasswordInput,
          otpAccessToken: lastVerifiedOtpTokenRef.current,
          totpCode: resetUserHas2Fa ? cleanToken : null,
        });
      }
      lastVerifiedOtpTokenRef.current = null;

      setSuccessMsg(t('resetSuccess'));
      setTimeout(() => {
        setActiveTab('login');
        setIdentifier(targetResetUser.username || targetResetUser.email);
        setPassword('');
        setCodeSentStep(false);
        setResetUserHas2Fa(false);
        setTargetResetUser(null);
        setSuccessMsg(null);
      }, 2000);
    } catch (err: any) {
      setError(typeof err === 'string' ? err : (err?.message || 'Không thể cập nhật mật khẩu.'));
    } finally {
      setLoading(false);
    }
  };

  const handleOpenRegister = () => {
    setActiveTab('register');
    setRegisterStep('form');
    setHasScrolledRegisterPolicyToEnd(false);
    setRegisterAcceptedTerms(false);
    setRegisterOtpInput('');
    setError(null);
    setSuccessMsg(null);
  };

  const handleAdvanceRegisterToPolicy = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setSuccessMsg(null);

    const cleanEmail = registerEmail.trim().toLowerCase();
    const cleanDisplayName = registerDisplayName.trim();
    const cleanUsername = sanitizeUsernameInput(registerUsername);

    if (!hasValidEmail(cleanEmail)) {
      setError(
        language === 'vi'
          ? 'Vui lòng nhập địa chỉ Email hợp lệ để xác thực tài khoản.'
          : 'Please enter a valid email address to verify your account.'
      );
      return;
    }

    const displayNameErr = validateDisplayName(cleanDisplayName, language);
    if (displayNameErr) {
      setError(displayNameErr);
      return;
    }

    const usernameErr = validateUsername(cleanUsername, language, cleanEmail);
    if (usernameErr) {
      setError(usernameErr);
      return;
    }

    const pwdCheck = evaluatePasswordStrength(registerPassword, language);
    if (!pwdCheck.isValid) {
      setError(pwdCheck.error || t('passwordPlaceholder'));
      return;
    }

    if (registerPassword !== registerConfirmPassword) {
      setError(language === 'vi' ? 'Xác nhận mật khẩu chưa khớp.' : 'Passwords do not match.');
      return;
    }

    setLoading(true);
    try {
      if (isSupabaseConfigured()) {
        const existingByEmail = await cloudFindUserByEmail(cleanEmail);
        if (existingByEmail) {
          setError(
            language === 'vi'
              ? 'Email này đã được đăng ký. Vui lòng đăng nhập hoặc dùng Quên mật khẩu.'
              : 'This email is already registered. Please sign in or use Forgot Password.'
          );
          return;
        }
        const existingByUsername = await cloudFindUserByUsernameOrEmail(cleanUsername);
        if (existingByUsername) {
          setError(
            language === 'vi'
              ? 'Username này đã có người sử dụng. Vui lòng chọn tên khác.'
              : 'This username is already taken. Please choose another.'
          );
          return;
        }
      }

      const localUsers = await invoke<User[]>('auth_get_saved_accounts').catch(() => [] as User[]);
      if (localUsers.some(u => (u.email || '').toLowerCase() === cleanEmail)) {
        setError(
          language === 'vi'
            ? 'Email này đã tồn tại trên thiết bị. Vui lòng chuyển sang tab Đăng nhập.'
            : 'This email already exists on this device. Please sign in instead.'
        );
        return;
      }
      if (localUsers.some(u => u.username.toLowerCase() === cleanUsername)) {
        setError(
          language === 'vi'
            ? 'Username này đã tồn tại trên thiết bị. Vui lòng chọn tên khác.'
            : 'This username already exists on this device. Please choose another.'
        );
        return;
      }

      setHasScrolledRegisterPolicyToEnd(false);
      setRegisterAcceptedTerms(false);
      setRegisterStep('policy');
    } catch (err: any) {
      setError(err?.message || (language === 'vi' ? 'Không thể kiểm tra thông tin đăng ký.' : 'Failed to validate registration.'));
    } finally {
      setLoading(false);
    }
  };

  const handleSendRegisterOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setSuccessMsg(null);

    const cleanEmail = registerEmail.trim().toLowerCase();
    if (!hasScrolledRegisterPolicyToEnd) {
      setError(
        language === 'vi'
          ? 'Vui lòng lướt đọc hết Điều khoản sử dụng & Chính sách tài khoản trước khi tiếp tục.'
          : 'Please scroll through and read the Terms of Use & Account Policy before continuing.'
      );
      return;
    }

    setLoading(true);
    try {
      setRegisterAcceptedTerms(true);
      await sendEmailRecoveryOtp(cleanEmail);
      setRegisterStep('otp');
      setRegisterOtpInput('');
      setSuccessMsg(
        language === 'vi'
          ? `Mã xác thực OTP đã được gửi tới ${cleanEmail}. Vui lòng kiểm tra hộp thư (và mục Spam/Rác).`
          : `Verification OTP sent to ${cleanEmail}. Please check your inbox and Spam folder.`
      );
    } catch (err: any) {
      setError(err?.message || (language === 'vi' ? 'Không thể gửi mã OTP đăng ký.' : 'Failed to send sign-up OTP.'));
    } finally {
      setLoading(false);
    }
  };

  const handleConfirmRegisterOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setSuccessMsg(null);

    const cleanEmail = registerEmail.trim().toLowerCase();
    const cleanDisplayName = registerDisplayName.trim();
    const cleanUsername = sanitizeUsernameInput(registerUsername);
    const cleanOtp = registerOtpInput.trim();

    if (cleanOtp.length < 6) {
      setError(t('invalidCode'));
      return;
    }

    setLoading(true);
    try {
      const otpValid = await verifyEmailOtpToken(cleanEmail, cleanOtp);
      if (!otpValid) {
        setError(t('invalidCode'));
        return;
      }

      const createdUser = await invoke<User>('auth_register', {
        username: cleanUsername,
        email: cleanEmail,
        password: registerPassword,
        displayName: cleanDisplayName,
      });

      const creds = await invoke<[string, string] | null>('auth_get_credentials', {
        userId: createdUser.id,
      }).catch(() => null);

      let finalUser: User = {
        ...createdUser,
        username: cleanUsername,
        display_name: cleanDisplayName,
        email: cleanEmail,
      };

      if (isSupabaseConfigured() && creds) {
        finalUser = await cloudSetupUsernameAndPassword(
          finalUser,
          cleanUsername,
          creds[0],
          creds[1],
          cleanDisplayName,
          registerPassword
        );
      }

      try {
        localStorage.setItem(`spytify_user_display_name_${finalUser.id}`, cleanDisplayName);
        localStorage.setItem(`spytify_terms_accepted_${finalUser.id}`, ACCOUNT_POLICY_VERSION);
      } catch {}

      saveAccountProfileToStorage(finalUser, registerPassword, registerRememberPassword);
      setRegisterStep('form');
      setRegisterEmail('');
      setRegisterDisplayName('');
      setRegisterUsername('');
      setRegisterPassword('');
      setRegisterConfirmPassword('');
      setRegisterOtpInput('');
      setRegisterAcceptedTerms(false);
      setActiveTab('login');
      onSuccess(finalUser);
      onClose();
    } catch (err: any) {
      setError(typeof err === 'string' ? err : (err?.message || (language === 'vi' ? 'Không thể tạo tài khoản.' : 'Failed to create account.')));
    } finally {
      setLoading(false);
    }
  };

  // Reusable Google OAuth2 Desktop loopback / Web redirect flow
  const runGoogleOAuthFlow = async (pendingLinkUserId?: string): Promise<{
    googleId: string;
    email: string;
    displayName: string;
    avatar: string | null;
  } | null> => {
    const client = getSupabaseClient();
    if (!client) {
      throw new Error(
        language === 'vi'
          ? 'Chưa cấu hình kết nối Supabase Cloud để đăng nhập Google OAuth2.'
          : 'Supabase Cloud is not configured for Google OAuth2.'
      );
    }

    const isWebShim = typeof window !== 'undefined' && Boolean((window as any).__TAURI_WEB_SHIM__);
    if (isWebShim) {
      const redirectTo = resolveWebOAuthRedirectUrl(window.location);
      try {
        sessionStorage.setItem(WEB_OAUTH_PENDING_KEY, '1');
        sessionStorage.setItem(WEB_OAUTH_RETURN_PATH_KEY, new URL(redirectTo).pathname);
        if (pendingLinkUserId) {
          sessionStorage.setItem(PENDING_LINK_GOOGLE_UID_KEY, pendingLinkUserId);
        }
      } catch {}
      const { error: oauthErr } = await client.auth.signInWithOAuth({
        provider: 'google',
        options: {
          redirectTo,
          queryParams: {
            prompt: 'select_account',
          },
        },
      });
      if (oauthErr) throw oauthErr;
      return null; // Web redirects out and resumes on App load
    }

    const redirectUri = await invoke<string>('oauth_prepare_callback_server');
    const { data, error: oauthErr } = await client.auth.signInWithOAuth({
      provider: 'google',
      options: {
        redirectTo: redirectUri,
        skipBrowserRedirect: true,
        queryParams: {
          access_type: 'offline',
          prompt: 'select_account',
        },
      },
    });

    if (oauthErr || !data?.url) {
      throw oauthErr || new Error('Không thể khởi tạo liên kết đăng nhập Google.');
    }

    await openUrl(data.url);

    const callback = await invoke<{
      code?: string | null;
      access_token?: string | null;
      refresh_token?: string | null;
      error?: string | null;
    }>('oauth_wait_for_callback');

    if (callback.error) {
      throw new Error(callback.error);
    }

    let sessionUser: any = null;
    let providerToken: string | null = null;
    if (callback.code) {
      const { data: sessionData, error: exErr } = await client.auth.exchangeCodeForSession(callback.code);
      if (exErr) throw exErr;
      sessionUser = sessionData?.session?.user || sessionData?.user;
      providerToken = sessionData?.session?.provider_token || null;
    } else if (callback.access_token && callback.refresh_token) {
      const { data: sessionData, error: setErr } = await client.auth.setSession({
        access_token: callback.access_token,
        refresh_token: callback.refresh_token,
      });
      if (setErr) throw setErr;
      sessionUser = sessionData?.session?.user || sessionData?.user;
      providerToken = sessionData?.session?.provider_token || null;
    }

    if (!sessionUser?.email) {
      throw new Error(
        language === 'vi'
          ? 'Không nhận được email xác thực từ Google OAuth2.'
          : 'Could not retrieve verified email from Google OAuth2.'
      );
    }

    const googleId = String(sessionUser.user_metadata?.sub || sessionUser.id || '');
    const displayName = String(
      sessionUser.user_metadata?.full_name ||
      sessionUser.user_metadata?.name ||
      sessionUser.email.split('@')[0] ||
      'Google User'
    );
    const avatar = await extractGoogleAvatarFromSessionUser(sessionUser, providerToken);
    return { googleId, email: sessionUser.email, displayName, avatar };
  };

  const handleGoogleOAuthLogin = async () => {
    setError(null);
    setSuccessMsg(null);
    setGoogleLoading(true);
    try {
      const profile = await runGoogleOAuthFlow();
      if (!profile) return;

      const { user, needsCredentialSetup } = await cloudLoginOrLinkGoogleUser({
        googleId: profile.googleId,
        email: profile.email,
        displayName: profile.displayName,
        avatar: profile.avatar,
      });

      if (needsCredentialSetup) {
        let needsPwd = true;
        if (isSupabaseConfigured()) {
          const sec = await cloudGetAccountSecurityStatus(user.id).catch(() => null);
          if (sec) needsPwd = !sec.hasPassword;
        }
        setPendingCredentialUser(user);
        setPendingSetupNeedsPassword(needsPwd);
        setSetupDisplayNameInput(
          isValidDisplayName(user.display_name)
            ? user.display_name
            : isOfficialSpytifyEmail(user.email)
              ? OFFICIAL_SPYTIFY_DISPLAY_NAME
              : ''
        );
        setSetupUsernameInput(
          isValidUsername(user.username, user.email)
            ? user.username
            : isOfficialSpytifyEmail(user.email)
              ? OFFICIAL_SPYTIFY_USERNAME
              : ''
        );
        setSetupPasswordInput('');
        setSetupConfirmPasswordInput('');
        setActiveTab('login');
        setError(null);
        return;
      }

      // Only keep savedPassword if this account already explicitly opted into saving password on this device
      const existingSaved = savedAccounts.find(a => a.id === user.id);
      saveAccountProfileToStorage(user, existingSaved?.savedPassword, Boolean(existingSaved?.savedPassword));
      onSuccess(user);
      onClose();
    } catch (err: any) {
      const msg = err?.message || (typeof err === 'string' ? err : t('googleLoginFailed'));
      setError(msg);
    } finally {
      setGoogleLoading(false);
    }
  };

  const handleLinkGoogleToLegacyUser = async () => {
    if (!pendingLinkGoogleUser) return;
    setError(null);
    setGoogleLoading(true);
    try {
      const profile = await runGoogleOAuthFlow(pendingLinkGoogleUser.id);
      if (!profile) return;

      let updatedUser = await invoke<User>('auth_link_google_to_user', {
        userId: pendingLinkGoogleUser.id,
        googleId: profile.googleId,
        email: profile.email,
        avatar: profile.avatar,
      });

      if (isSupabaseConfigured()) {
        updatedUser = await cloudLinkGoogleToExistingUser(updatedUser, {
          googleId: profile.googleId,
          email: profile.email,
          avatar: profile.avatar,
        });
      }

      saveAccountProfileToStorage(updatedUser, pendingLinkGooglePassword || undefined, pendingRememberChoice);
      setPendingLinkGoogleUser(null);
      setPendingLinkGooglePassword('');
      onSuccess(updatedUser);
      onClose();
    } catch (err: any) {
      setError(err?.message || (typeof err === 'string' ? err : 'Không thể liên kết tài khoản Google.'));
    } finally {
      setGoogleLoading(false);
    }
  };

  const handleLinkGoogleInsideSetup = async () => {
    if (!pendingCredentialUser) return;
    setError(null);
    setSuccessMsg(null);
    setGoogleLoading(true);
    try {
      const profile = await runGoogleOAuthFlow(pendingCredentialUser.id);
      if (!profile) return;

      let updatedUser = await invoke<User>('auth_link_google_to_user', {
        userId: pendingCredentialUser.id,
        googleId: profile.googleId,
        email: profile.email,
        avatar: profile.avatar,
      });

      if (isSupabaseConfigured()) {
        updatedUser = await cloudLinkGoogleToExistingUser(updatedUser, {
          googleId: profile.googleId,
          email: profile.email,
          avatar: profile.avatar,
        });
      }

      const mergedUser: User = {
        ...pendingCredentialUser,
        ...updatedUser,
        email: profile.email.trim().toLowerCase(),
        avatar: updatedUser.avatar || pendingCredentialUser.avatar || profile.avatar || null,
      };
      setPendingCredentialUser(mergedUser);
      if (!setupDisplayNameInput.trim() && isValidDisplayName(profile.displayName)) {
        setSetupDisplayNameInput(profile.displayName.trim().slice(0, DISPLAY_NAME_MAX_LENGTH));
      }
      setSuccessMsg(
        language === 'vi'
          ? `Đã liên kết email ${mergedUser.email}. Tiếp tục hoàn tất hồ sơ bên dưới.`
          : `Linked ${mergedUser.email}. Complete your profile below.`
      );
    } catch (err: any) {
      setError(err?.message || (typeof err === 'string' ? err : 'Không thể liên kết tài khoản Google.'));
    } finally {
      setGoogleLoading(false);
    }
  };

  const handleAdvanceSetupToPolicy = (e: React.FormEvent) => {
    e.preventDefault();
    if (!pendingCredentialUser) return;
    setError(null);
    setSuccessMsg(null);

    if (!hasValidEmail(pendingCredentialUser.email)) {
      setError(
        language === 'vi'
          ? 'Tài khoản này chưa có Email/Google hợp lệ. Vui lòng liên kết Google trước khi tiếp tục.'
          : 'A verified Google email is required before saving.'
      );
      return;
    }

    const cleanDisplayName = setupDisplayNameInput.trim();
    const displayNameErr = validateDisplayName(cleanDisplayName, language);
    if (displayNameErr) {
      setError(displayNameErr);
      return;
    }

    const cleanUsername = sanitizeUsernameInput(setupUsernameInput);
    const usernameErr = validateUsername(cleanUsername, language, pendingCredentialUser.email);
    if (usernameErr) {
      setError(usernameErr);
      return;
    }

    if (pendingSetupNeedsPassword) {
      const pwdCheck = evaluatePasswordStrength(setupPasswordInput, language);
      if (!pwdCheck.isValid) {
        setError(pwdCheck.error || 'Mật khẩu chưa đạt yêu cầu bảo mật.');
        return;
      }
      if (setupPasswordInput !== setupConfirmPasswordInput) {
        setError(language === 'vi' ? 'Xác nhận mật khẩu chưa khớp.' : 'Passwords do not match.');
        return;
      }
    }

    setHasScrolledSetupPolicyToEnd(false);
    setAcceptedTerms(false);
    setSetupStep(2);
  };

  const handleCompleteCredentialSetup = async (e?: React.FormEvent) => {
    if (e) e.preventDefault();
    if (!pendingCredentialUser) return;
    setError(null);

    if (!hasValidEmail(pendingCredentialUser.email)) {
      setError(
        language === 'vi'
          ? 'Tài khoản này chưa có Email/Google hợp lệ. Vui lòng liên kết Google trước khi tiếp tục.'
          : 'A verified Google email is required before saving.'
      );
      return;
    }

    const cleanDisplayName = setupDisplayNameInput.trim();
    const displayNameErr = validateDisplayName(cleanDisplayName, language);
    if (displayNameErr) {
      setError(displayNameErr);
      return;
    }

    const cleanUsername = sanitizeUsernameInput(setupUsernameInput);
    const usernameErr = validateUsername(cleanUsername, language, pendingCredentialUser.email);
    if (usernameErr) {
      setError(usernameErr);
      return;
    }

    if (pendingSetupNeedsPassword) {
      const pwdCheck = evaluatePasswordStrength(setupPasswordInput, language);
      if (!pwdCheck.isValid) {
        setError(pwdCheck.error || 'Mật khẩu chưa đạt yêu cầu bảo mật.');
        return;
      }
      if (setupPasswordInput !== setupConfirmPasswordInput) {
        setError(language === 'vi' ? 'Xác nhận mật khẩu chưa khớp.' : 'Passwords do not match.');
        return;
      }
    }

    if (!hasScrolledSetupPolicyToEnd && !acceptedTerms) {
      setError(
        language === 'vi'
          ? 'Vui lòng lướt đọc hết Điều khoản sử dụng & Chính sách tài khoản trước khi lưu.'
          : 'Please scroll through and read the Terms of Use & Account Policy before saving.'
      );
      return;
    }

    setLoading(true);
    try {
      let finalUser: User = pendingCredentialUser;
      let rememberedPwd: string | undefined;

      if (pendingSetupNeedsPassword) {
        const [localUpdated, newHash, newSalt] = await invoke<[User, string, string]>(
          'auth_setup_username_and_password',
          {
            userId: pendingCredentialUser.id,
            newUsername: cleanUsername,
            newPassword: setupPasswordInput,
          }
        );

        const importedLocal = await invoke<User>('auth_import_user', {
          id: localUpdated.id,
          username: cleanUsername,
          email: pendingCredentialUser.email || localUpdated.email || null,
          passwordHash: newHash,
          salt: newSalt,
          displayName: cleanDisplayName,
          avatar: pendingCredentialUser.avatar || localUpdated.avatar || null,
        }).catch(() => ({
          ...localUpdated,
          username: cleanUsername,
          display_name: cleanDisplayName,
          email: pendingCredentialUser.email || localUpdated.email || null,
        }));

        finalUser = { ...importedLocal, display_name: cleanDisplayName, username: cleanUsername };
        if (isSupabaseConfigured()) {
          finalUser = await cloudSetupUsernameAndPassword(
            finalUser,
            cleanUsername,
            newHash,
            newSalt,
            cleanDisplayName,
            setupPasswordInput
          );
        }
        rememberedPwd = setupPasswordInput;
      } else {
        const existingCreds = await invoke<[string, string] | null>('auth_get_credentials', {
          userId: pendingCredentialUser.id,
        }).catch(() => null);

        if (isSupabaseConfigured()) {
          finalUser = await cloudUpdateProfileIdentity(pendingCredentialUser, cleanUsername, cleanDisplayName);
        } else {
          finalUser = { ...pendingCredentialUser, username: cleanUsername, display_name: cleanDisplayName };
        }

        if (existingCreds) {
          const importedLocal = await invoke<User>('auth_import_user', {
            id: pendingCredentialUser.id,
            username: cleanUsername,
            email: pendingCredentialUser.email || null,
            passwordHash: existingCreds[0],
            salt: existingCreds[1],
            displayName: cleanDisplayName,
            avatar: pendingCredentialUser.avatar || null,
          }).catch(() => finalUser);
          finalUser = { ...importedLocal, display_name: cleanDisplayName, username: cleanUsername };
        }
      }

      try {
        localStorage.setItem(`spytify_user_display_name_${finalUser.id}`, cleanDisplayName);
        localStorage.setItem(`spytify_terms_accepted_${finalUser.id}`, ACCOUNT_POLICY_VERSION);
      } catch {}

      saveAccountProfileToStorage(finalUser, rememberedPwd, pendingSetupNeedsPassword ? setupRememberPassword : false);
      setPendingCredentialUser(null);
      setSetupDisplayNameInput('');
      setSetupPasswordInput('');
      setSetupConfirmPasswordInput('');

      if (onCredentialsCompleted) {
        onCredentialsCompleted(finalUser);
      } else {
        onSuccess(finalUser);
        onClose();
      }
    } catch (err: any) {
      setError(err?.message || (typeof err === 'string' ? err : 'Không thể hoàn tất thiết lập hồ sơ.'));
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[135] flex items-center justify-center bg-black/80 backdrop-blur-md p-4 animate-in fade-in duration-200">
      <div className="w-full max-w-[420px] bg-[#0e0e0e] border border-white/[0.08] rounded-2xl p-5 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative transition-all duration-200 max-h-[92vh] overflow-y-auto no-scrollbar">
        {/* Close Button (hidden when mandatory setup/Google link is active) */}
        {!pendingCredentialUser && !pendingLinkGoogleUser && (
          <button
            onClick={handleModalClose}
            aria-label="Close"
            className="absolute top-3.5 right-3.5 w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        )}

        {/* Brand Header */}
        <div className="flex items-center justify-center gap-2 mb-4">
          <SpytifyBrandLogo
            accentColor={effectiveAccent}
            themeMode={themeMode}
            className="w-7 h-7 rounded-lg shrink-0"
          />
          <h2 className="text-[15px] font-semibold tracking-tight text-white">
            {isSpyJamOnly ? 'Welcome to Spy Jam' : 'Welcome to Spytify'}
          </h2>
        </div>

        {/* 0A. MÀN HÌNH BẮT BUỘC HOÀN THIỆN HỒ SƠ (Email/Google, Tên hiển thị, @Username, Mật khẩu) */}
        {pendingCredentialUser ? (() => {
          const setupNeedsEmail = !hasValidEmail(pendingCredentialUser.email);
          const setupPwdEval = evaluatePasswordStrength(setupPasswordInput, language);
          const setupUsernameValid = isValidUsername(setupUsernameInput, pendingCredentialUser.email);
          const setupDisplayNameValid = isValidDisplayName(setupDisplayNameInput);
          const canAdvanceStep1 =
            !loading &&
            !googleLoading &&
            !setupNeedsEmail &&
            setupDisplayNameValid &&
            setupUsernameValid &&
            (!pendingSetupNeedsPassword ||
              (setupPwdEval.isValid && setupPasswordInput === setupConfirmPasswordInput));
          const setupPolicyCopy = language === 'vi' ? ACCOUNT_POLICY_COPY.vi : ACCOUNT_POLICY_COPY.en;

          return (
            <div className="space-y-3 animate-in fade-in duration-200">
              <div className="p-2.5 bg-[#111111] rounded-xl border border-white/[0.08] space-y-2">
                <div className="flex items-center gap-2.5 min-w-0">
                  <div className="w-8 h-8 rounded-full overflow-hidden bg-zinc-800 border border-white/15 flex items-center justify-center text-zinc-200 text-xs font-bold shrink-0 relative">
                    <span>{(pendingCredentialUser.display_name || pendingCredentialUser.username || 'U').charAt(0).toUpperCase()}</span>
                    {pendingCredentialUser.avatar && (
                      <img
                        src={pendingCredentialUser.avatar}
                        alt="avatar"
                        referrerPolicy="no-referrer"
                        onError={(e) => { (e.currentTarget as HTMLImageElement).style.display = 'none'; }}
                        className="absolute inset-0 w-full h-full object-cover"
                      />
                    )}
                  </div>
                  <div className="min-w-0 flex-1">
                    <h3 className="text-xs font-semibold text-white truncate">
                      {language === 'vi' ? 'Hoàn tất tài khoản' : 'Account setup'}
                    </h3>
                    {!setupNeedsEmail && (
                      <div className="flex items-center gap-1 text-[11px] text-emerald-400 truncate mt-0.5">
                        <CheckCircle2 className="w-3 h-3 shrink-0" />
                        <span className="truncate">{pendingCredentialUser.email}</span>
                      </div>
                    )}
                  </div>
                </div>

                <div className="grid grid-cols-2 gap-1.5 text-[11px] text-center">
                  <div
                    className={`py-1 px-2 rounded-lg border font-medium transition-colors ${
                      setupStep === 1
                        ? 'bg-white/[0.1] border-white/25 text-white'
                        : 'bg-emerald-500/10 border-emerald-500/25 text-emerald-400'
                    }`}
                  >
                    1. {language === 'vi' ? 'Thông tin' : 'Info'}
                  </div>
                  <div
                    className={`py-1 px-2 rounded-lg border font-medium transition-colors ${
                      setupStep === 2
                        ? 'bg-white/[0.1] border-white/25 text-white'
                        : 'bg-white/[0.02] border-white/[0.06] text-zinc-500'
                    }`}
                  >
                    2. {language === 'vi' ? 'Điều khoản' : 'Terms'}
                  </div>
                </div>
              </div>

              {setupStep === 1 && setupNeedsEmail && (
                <div className="p-3.5 rounded-xl bg-[#151310] border border-amber-500/30 space-y-2.5">
                  <div className="space-y-1">
                    <p className="text-xs font-semibold text-amber-300">
                      {language === 'vi' ? 'Chưa liên kết Email / Google' : 'Email / Google not linked'}
                    </p>
                    <p className="text-[11px] text-zinc-400 leading-relaxed">
                      {language === 'vi'
                        ? 'Tài khoản này chưa có email xác thực. Hãy liên kết tài khoản Google để bảo vệ hồ sơ và mở khóa đăng nhập.'
                        : 'This account has no verified email yet. Link a Google account to continue.'}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={handleLinkGoogleInsideSetup}
                    disabled={googleLoading || loading}
                    className="w-full py-2.5 px-3 bg-white hover:bg-zinc-100 text-black font-semibold text-xs rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-60"
                  >
                    {googleLoading ? <Loader2 className="w-4 h-4 animate-spin text-black" /> : (
                      <svg className="w-4 h-4 flex-shrink-0" viewBox="0 0 24 24">
                        <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" />
                        <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" />
                        <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z" />
                        <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z" />
                      </svg>
                    )}
                    <span>{googleLoading ? 'Đang chờ Google...' : 'Liên kết Google để xác thực Email'}</span>
                  </button>
                </div>
              )}

              {error && (
                <div className="p-2.5 rounded-lg bg-red-500/10 border border-red-500/30 text-red-400 text-xs flex items-start gap-1.5">
                  <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                  <span>{error}</span>
                </div>
              )}

              {successMsg && (
                <div className="p-2.5 rounded-lg bg-emerald-500/10 border border-emerald-500/30 text-emerald-300 text-xs flex items-start gap-1.5">
                  <CheckCircle2 className="w-4 h-4 flex-shrink-0 mt-0.5" />
                  <span>{successMsg}</span>
                </div>
              )}

              {setupStep === 1 ? (
                <form onSubmit={handleAdvanceSetupToPolicy} className="space-y-2.5">
                  <div className="grid grid-cols-2 gap-2.5">
                    <div>
                      <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                        {language === 'vi' ? 'Tên hiển thị' : 'Display name'}
                      </label>
                      <input
                        type="text"
                        required
                        minLength={2}
                        maxLength={DISPLAY_NAME_MAX_LENGTH}
                        value={setupDisplayNameInput}
                        onChange={(e) => setSetupDisplayNameInput(e.target.value.slice(0, DISPLAY_NAME_MAX_LENGTH))}
                        placeholder={language === 'vi' ? 'VD: Minh Triết' : 'e.g. Alex'}
                        className="w-full px-3 py-2 bg-[#09090c] text-white text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                      />
                    </div>

                    <div>
                      <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                        Username
                      </label>
                      <div className="relative flex items-center">
                        <span className="text-zinc-500 text-xs absolute left-3 pointer-events-none">@</span>
                        <input
                          type="text"
                          required
                          minLength={3}
                          maxLength={USERNAME_MAX_LENGTH}
                          value={setupUsernameInput}
                          onChange={(e) => setSetupUsernameInput(sanitizeUsernameInput(e.target.value))}
                          placeholder="username"
                          className="w-full pl-7 pr-3 py-2 bg-[#09090c] text-white text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                        />
                      </div>
                    </div>
                  </div>

                  {pendingSetupNeedsPassword && (
                    <>
                      <div>
                        <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                          {language === 'vi' ? 'Mật khẩu' : 'Password'}
                        </label>
                        <div className="relative flex items-center">
                          <Lock className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                          <input
                            type={showSetupPassword ? 'text' : 'password'}
                            required
                            minLength={8}
                            maxLength={64}
                            value={setupPasswordInput}
                            onChange={(e) => setSetupPasswordInput(e.target.value)}
                            placeholder={language === 'vi' ? 'Tối thiểu 8 ký tự (chữ & số)...' : 'Minimum 8 chars (letters & numbers)...'}
                            className="w-full pl-9 pr-9 py-2 bg-[#09090c] text-white text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                          />
                          <button
                            type="button"
                            onClick={() => setShowSetupPassword(p => !p)}
                            className="absolute right-2.5 text-zinc-500 hover:text-white cursor-pointer"
                            title={showSetupPassword ? 'Ẩn mật khẩu' : 'Xem mật khẩu'}
                          >
                            {showSetupPassword ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                          </button>
                        </div>
                        <PasswordStrengthMeter password={setupPasswordInput} language={language} compact />
                      </div>

                      <div>
                        <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                          {language === 'vi' ? 'Xác nhận mật khẩu' : 'Confirm password'}
                        </label>
                        <div className="relative flex items-center">
                          <Lock className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                          <input
                            type={showSetupPassword ? 'text' : 'password'}
                            required
                            minLength={8}
                            maxLength={64}
                            value={setupConfirmPasswordInput}
                            onChange={(e) => setSetupConfirmPasswordInput(e.target.value)}
                            placeholder={language === 'vi' ? 'Nhập lại mật khẩu...' : 'Re-enter password...'}
                            className="w-full pl-9 pr-3 py-2 bg-[#09090c] text-white text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                          />
                        </div>
                      </div>

                      <label className="flex items-center gap-2 cursor-pointer select-none group">
                        <input
                          type="checkbox"
                          checked={setupRememberPassword}
                          onChange={(e) => setSetupRememberPassword(e.target.checked)}
                          className="w-3.5 h-3.5 rounded border border-white/20 bg-[#121218] focus:ring-0 cursor-pointer accent-white"
                        />
                        <span className="text-[11px] text-zinc-400 group-hover:text-white transition-colors">
                          {language === 'vi' ? 'Lưu mật khẩu trên máy' : 'Remember password'}
                        </span>
                      </label>
                    </>
                  )}

                  <button
                    type="submit"
                    disabled={!canAdvanceStep1}
                    className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed"
                  >
                    <span>
                      {language === 'vi' ? 'Tiếp tục' : 'Continue'}
                    </span>
                    <ChevronRight className="w-4 h-4" />
                  </button>

                  {(onLogoutForcedSetup || !setupCredentialsUser) && (
                    <button
                      type="button"
                      disabled={loading}
                      onClick={() => {
                        setPendingCredentialUser(null);
                        setSetupStep(1);
                        setError(null);
                        if (onLogoutForcedSetup) {
                          onLogoutForcedSetup();
                        }
                      }}
                      className="w-full py-1.5 rounded-xl text-[11px] text-zinc-400 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer flex items-center justify-center gap-1.5"
                    >
                      <LogOut className="w-3.5 h-3.5" />
                      <span>{language === 'vi' ? 'Dùng tài khoản khác' : 'Use another account'}</span>
                    </button>
                  )}
                </form>
              ) : (
                <form onSubmit={handleCompleteCredentialSetup} className="space-y-3 animate-in fade-in duration-150">
                  <div className="flex items-center justify-between gap-2">
                    <button
                      type="button"
                      disabled={loading}
                      onClick={() => {
                        setSetupStep(1);
                        setError(null);
                      }}
                      className="text-xs text-zinc-400 hover:text-white flex items-center gap-1 cursor-pointer transition-colors"
                    >
                      <ArrowLeft className="w-3.5 h-3.5" />
                      <span>{language === 'vi' ? 'Quay lại' : 'Back'}</span>
                    </button>
                    <span className="text-[11px] text-zinc-500">{setupPolicyCopy.updatedAt}</span>
                  </div>

                  <div
                    ref={setupPolicyScrollRef}
                    onScroll={(e) => {
                      if (isScrolledToBottom(e.currentTarget)) {
                        setHasScrolledSetupPolicyToEnd(true);
                        setAcceptedTerms(true);
                        setError(null);
                      }
                    }}
                    className="max-h-[260px] overflow-y-auto pr-2 space-y-3.5 rounded-xl bg-white/[0.025] border border-white/[0.08] p-3.5 text-xs text-zinc-300 leading-relaxed"
                  >
                    <div>
                      <h4 className="text-[13px] font-semibold text-white">{setupPolicyCopy.title}</h4>
                      <p className="text-[11px] text-zinc-400 mt-1">{setupPolicyCopy.intro}</p>
                    </div>
                    {setupPolicyCopy.sections.map((section) => (
                      <div key={section.title} className="space-y-1">
                        <h5 className="text-xs font-semibold text-white">{section.title}</h5>
                        <ul className="list-disc pl-4 space-y-1 text-[11px] text-zinc-400">
                          {section.items.map((item, idx) => (
                            <li key={idx}>{item}</li>
                          ))}
                        </ul>
                      </div>
                    ))}
                  </div>

                  <p className={`text-[11px] flex items-center gap-1.5 ${hasScrolledSetupPolicyToEnd ? 'text-emerald-400' : 'text-amber-300'}`}>
                    {hasScrolledSetupPolicyToEnd ? (
                      <>
                        <CheckCircle2 className="w-3.5 h-3.5 shrink-0" />
                        <span>
                          {language === 'vi'
                            ? 'Đã đọc hết điều khoản.'
                            : 'Finished reading terms.'}
                        </span>
                      </>
                    ) : (
                      <span>
                        {language === 'vi'
                          ? 'Lướt xuống cuối để đồng ý và lưu.'
                          : 'Scroll to bottom to unlock saving.'}
                      </span>
                    )}
                  </p>

                  <button
                    type="submit"
                    disabled={!hasScrolledSetupPolicyToEnd || loading || googleLoading}
                    className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed"
                  >
                    {loading ? (
                      <Loader2 className="w-4 h-4 animate-spin" />
                    ) : (
                      <span>
                        {language === 'vi' ? 'Đồng ý & Lưu' : 'Agree & Save'}
                      </span>
                    )}
                  </button>
                </form>
              )}
            </div>
          );
        })() : pendingLinkGoogleUser ? (
          /* 0B. BẮT BUỘC LIÊN KẾT GOOGLE CHO TÀI KHOẢN CŨ CHƯA GẮN GOOGLE */
          <div className="space-y-4 animate-in fade-in duration-200">
            <div className="p-4 bg-white/[0.03] rounded-xl border border-amber-500/30 text-center space-y-2">
              <div className="w-10 h-10 rounded-full bg-amber-500/10 border border-amber-500/25 flex items-center justify-center mx-auto text-amber-400">
                <Mail className="w-5 h-5" />
              </div>
              <h3 className="text-sm font-semibold text-white tracking-tight">
                Bắt buộc liên kết tài khoản Google
              </h3>
              <p className="text-xs text-zinc-400 leading-relaxed">
                Tài khoản <strong className="text-white">@{pendingLinkGoogleUser.username}</strong> chưa gắn tài khoản Google. Mỗi tài khoản Spytify cần liên kết 1 Google để bảo mật & khôi phục/xem lại mật khẩu khi cần.
              </p>
            </div>

            {error && (
              <div className="p-2.5 rounded-xl bg-red-500/10 border border-red-500/25 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            <button
              type="button"
              onClick={handleLinkGoogleToLegacyUser}
              disabled={googleLoading}
              className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-2.5 cursor-pointer disabled:opacity-60"
            >
              {googleLoading ? <Loader2 className="w-4 h-4 animate-spin text-black" /> : (
                <svg className="w-4 h-4 flex-shrink-0" viewBox="0 0 24 24">
                  <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" />
                  <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" />
                  <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z" />
                  <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z" />
                </svg>
              )}
              <span>{googleLoading ? 'Đang chờ xác thực Google...' : 'Liên kết tài khoản Google ngay'}</span>
            </button>

            <button
              type="button"
              onClick={() => {
                setPendingLinkGoogleUser(null);
                setPendingLinkGooglePassword('');
                setError(null);
              }}
              className="w-full py-2 rounded-xl text-xs text-zinc-400 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer flex items-center justify-center gap-1.5"
            >
              <ArrowLeft className="w-3.5 h-3.5" />
              <span>Quay lại đăng nhập</span>
            </button>
          </div>
        ) : is2FaStep && pending2FaUser ? (
          <div className="space-y-4 animate-in fade-in duration-200">
            <div className="p-4 bg-white/[0.03] rounded-xl border border-white/[0.08] text-center space-y-1.5">
              <div className="w-10 h-10 rounded-full bg-white/[0.06] border border-white/[0.1] flex items-center justify-center mx-auto text-zinc-200">
                <ShieldCheck className="w-5 h-5" />
              </div>
              <h3 className="text-sm font-semibold text-white tracking-tight">
                Xác thực 2 bước (2FA)
              </h3>
              <p className="text-xs text-zinc-400 leading-relaxed">
                Mở ứng dụng <strong className="text-white">Google Authenticator</strong> trên điện thoại và nhập mã 6 chữ số cho tài khoản <strong className="text-white">@{pending2FaUser.username}</strong>
              </p>
            </div>

            <form onSubmit={handleVerify2FaLogin} className="space-y-3.5">
              <div>
                <input
                  type="text"
                  inputMode="numeric"
                  maxLength={6}
                  placeholder="000000"
                  value={twoFactorCodeInput}
                  onChange={(e) => setTwoFactorCodeInput(e.target.value.replace(/\D/g, '').slice(0, 6))}
                  className="w-full py-2.5 px-3 text-center text-xl font-mono tracking-[0.3em] font-bold rounded-xl bg-[#09090c] border border-white/[0.1] text-white outline-none focus:border-white/35 transition-colors"
                  autoFocus
                />
              </div>

              {error && (
                <div className="p-2.5 rounded-xl bg-red-500/10 border border-red-500/25 text-red-400 text-xs flex items-center gap-1.5 animate-in fade-in">
                  <AlertTriangle className="w-3.5 h-3.5 flex-shrink-0" />
                  <span>{error}</span>
                </div>
              )}

              <button
                type="submit"
                disabled={twoFactorCodeInput.length !== 6 || loading}
                className="w-full py-2.5 rounded-xl bg-white hover:bg-zinc-200 disabled:opacity-40 disabled:cursor-not-allowed text-[#09090b] font-semibold text-[13px] transition-colors cursor-pointer flex items-center justify-center gap-2"
              >
                {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <ShieldCheck className="w-4 h-4" />}
                <span>Xác nhận & Đăng nhập</span>
              </button>

              <button
                type="button"
                onClick={() => {
                  setIs2FaStep(false);
                  setPending2FaUser(null);
                  setTwoFactorCodeInput('');
                  setError(null);
                }}
                className="w-full py-2 rounded-xl text-xs text-zinc-400 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer flex items-center justify-center gap-1.5"
              >
                <ArrowLeft className="w-3.5 h-3.5" />
                <span>Quay lại đăng nhập</span>
              </button>
            </form>
          </div>
        ) : activeTab === 'register' ? (
          /* 2A. TẠO TÀI KHOẢN MỚI BẰNG EMAIL + MÃ OTP (KHÔNG BẮT BUỘC GOOGLE) */
          <div className="space-y-3 animate-in fade-in duration-200">
            <div className="flex items-center justify-between gap-2 border-b border-white/[0.07] pb-2.5">
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  onClick={() => {
                    setError(null);
                    setSuccessMsg(null);
                    if (registerStep === 'otp') {
                      setRegisterStep('policy');
                      setRegisterOtpInput('');
                    } else if (registerStep === 'policy') {
                      setRegisterStep('form');
                    } else {
                      setActiveTab('login');
                    }
                  }}
                  className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
                  title={language === 'vi' ? 'Quay lại' : 'Back'}
                >
                  <ArrowLeft className="w-4 h-4" />
                </button>
                <h3 className="text-[13px] font-semibold text-white">
                  {language === 'vi' ? 'Tạo tài khoản' : 'Create account'}
                </h3>
              </div>
              <span className="text-[11px] font-medium text-zinc-500">
                {registerStep === 'form'
                  ? (language === 'vi' ? 'Bước 1/3' : 'Step 1/3')
                  : registerStep === 'policy'
                  ? (language === 'vi' ? 'Bước 2/3' : 'Step 2/3')
                  : (language === 'vi' ? 'Bước 3/3' : 'Step 3/3')}
              </span>
            </div>

            {error && (
              <div className="p-2.5 rounded-xl bg-red-500/10 border border-red-500/25 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            {successMsg && (
              <div className="p-2.5 rounded-xl bg-emerald-500/10 border border-emerald-500/25 text-emerald-400 text-xs flex items-start gap-1.5">
                <CheckCircle2 className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{successMsg}</span>
              </div>
            )}

            {registerStep === 'form' ? (
              <form onSubmit={handleAdvanceRegisterToPolicy} className="space-y-2.5">
                <div>
                  <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                    Email
                  </label>
                  <div className="relative flex items-center">
                    <Mail className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                    <input
                      type="email"
                      required
                      value={registerEmail}
                      onChange={(e) => setRegisterEmail(e.target.value)}
                      placeholder="name@example.com"
                      autoFocus
                      className="w-full pl-9 pr-3 py-2 bg-[#09090c] text-white placeholder:text-zinc-500 text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors font-sans"
                    />
                  </div>
                </div>

                <div className="grid grid-cols-2 gap-2.5">
                  <div>
                    <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                      {language === 'vi' ? 'Tên hiển thị' : 'Display name'}
                    </label>
                    <input
                      type="text"
                      required
                      maxLength={DISPLAY_NAME_MAX_LENGTH}
                      value={registerDisplayName}
                      onChange={(e) => setRegisterDisplayName(e.target.value)}
                      placeholder={language === 'vi' ? 'VD: Minh Triết' : 'e.g. Alex'}
                      className="w-full px-3 py-2 bg-[#09090c] text-white placeholder:text-zinc-500 text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                    />
                  </div>

                  <div>
                    <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                      Username
                    </label>
                    <div className="relative flex items-center">
                      <span className="text-zinc-500 text-xs font-mono absolute left-3 pointer-events-none">@</span>
                      <input
                        type="text"
                        required
                        maxLength={USERNAME_MAX_LENGTH}
                        value={registerUsername}
                        onChange={(e) => setRegisterUsername(sanitizeUsernameInput(e.target.value))}
                        placeholder="username"
                        className="w-full pl-7 pr-3 py-2 bg-[#09090c] text-white placeholder:text-zinc-500 text-xs font-mono rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                      />
                    </div>
                  </div>
                </div>

                <div>
                  <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                    {language === 'vi' ? 'Mật khẩu' : 'Password'}
                  </label>
                  <div className="relative flex items-center">
                    <Lock className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                    <input
                      type={showRegisterPassword ? 'text' : 'password'}
                      required
                      minLength={8}
                      maxLength={64}
                      value={registerPassword}
                      onChange={(e) => setRegisterPassword(e.target.value)}
                      placeholder={language === 'vi' ? 'Tối thiểu 8 ký tự (chữ & số)...' : 'Minimum 8 chars (letters & numbers)...'}
                      className="w-full pl-9 pr-9 py-2 bg-[#09090c] text-white placeholder:text-zinc-500 text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                    />
                    <button
                      type="button"
                      onClick={() => setShowRegisterPassword(p => !p)}
                      className="absolute right-2.5 text-zinc-500 hover:text-white cursor-pointer"
                      title={showRegisterPassword ? 'Ẩn mật khẩu' : 'Xem mật khẩu'}
                    >
                      {showRegisterPassword ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                    </button>
                  </div>
                  <PasswordStrengthMeter password={registerPassword} language={language} compact />
                </div>

                <div>
                  <label className="block text-[11px] font-semibold text-zinc-400 mb-1">
                    {language === 'vi' ? 'Xác nhận mật khẩu' : 'Confirm password'}
                  </label>
                  <div className="relative flex items-center">
                    <Lock className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                    <input
                      type={showRegisterPassword ? 'text' : 'password'}
                      required
                      minLength={8}
                      maxLength={64}
                      value={registerConfirmPassword}
                      onChange={(e) => setRegisterConfirmPassword(e.target.value)}
                      placeholder={language === 'vi' ? 'Nhập lại mật khẩu...' : 'Re-enter password...'}
                      className="w-full pl-9 pr-3 py-2 bg-[#09090c] text-white placeholder:text-zinc-500 text-xs rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                    />
                  </div>
                </div>

                <label className="flex items-center gap-2 cursor-pointer select-none group">
                  <input
                    type="checkbox"
                    checked={registerRememberPassword}
                    onChange={(e) => setRegisterRememberPassword(e.target.checked)}
                    className="w-3.5 h-3.5 rounded border border-white/20 bg-[#121218] focus:ring-0 cursor-pointer accent-white"
                  />
                  <span className="text-[11px] text-zinc-400 group-hover:text-white transition-colors">
                    {language === 'vi' ? 'Lưu mật khẩu trên máy' : 'Remember password'}
                  </span>
                </label>

                <button
                  type="submit"
                  disabled={loading}
                  className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-50"
                >
                  {loading ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : (
                    <>
                      <span>{language === 'vi' ? 'Tiếp tục' : 'Continue'}</span>
                      <ChevronRight className="w-4 h-4" />
                    </>
                  )}
                </button>
              </form>
            ) : registerStep === 'policy' ? (() => {
              const regPolicyCopy = language === 'vi' ? ACCOUNT_POLICY_COPY.vi : ACCOUNT_POLICY_COPY.en;
              return (
                <form onSubmit={handleSendRegisterOtp} className="space-y-3 animate-in fade-in duration-150">
                  <div
                    ref={registerPolicyScrollRef}
                    onScroll={(e) => {
                      if (isScrolledToBottom(e.currentTarget)) {
                        setHasScrolledRegisterPolicyToEnd(true);
                        setRegisterAcceptedTerms(true);
                        setError(null);
                      }
                    }}
                    className="max-h-[260px] overflow-y-auto pr-2 space-y-3.5 rounded-xl bg-white/[0.025] border border-white/[0.08] p-3.5 text-xs text-zinc-300 leading-relaxed"
                  >
                    <div>
                      <h4 className="text-[13px] font-semibold text-white">{regPolicyCopy.title}</h4>
                      <p className="text-[11px] text-zinc-400 mt-1">{regPolicyCopy.intro}</p>
                    </div>
                    {regPolicyCopy.sections.map((section) => (
                      <div key={section.title} className="space-y-1">
                        <h5 className="text-xs font-semibold text-white">{section.title}</h5>
                        <ul className="list-disc pl-4 space-y-1 text-[11px] text-zinc-400">
                          {section.items.map((item, idx) => (
                            <li key={idx}>{item}</li>
                          ))}
                        </ul>
                      </div>
                    ))}
                  </div>

                  <p className={`text-[11px] flex items-center gap-1.5 ${hasScrolledRegisterPolicyToEnd ? 'text-emerald-400' : 'text-amber-300'}`}>
                    {hasScrolledRegisterPolicyToEnd ? (
                      <>
                        <CheckCircle2 className="w-3.5 h-3.5 shrink-0" />
                        <span>
                          {language === 'vi'
                            ? 'Đã đọc hết điều khoản.'
                            : 'Finished reading terms.'}
                        </span>
                      </>
                    ) : (
                      <span>
                        {language === 'vi'
                          ? 'Lướt xuống cuối để nhận mã OTP.'
                          : 'Scroll to bottom to request your OTP.'}
                      </span>
                    )}
                  </p>

                  <button
                    type="submit"
                    disabled={!hasScrolledRegisterPolicyToEnd || loading}
                    className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed"
                  >
                    {loading ? (
                      <Loader2 className="w-4 h-4 animate-spin" />
                    ) : (
                      <span>{language === 'vi' ? 'Đồng ý & Gửi OTP' : 'Agree & Send OTP'}</span>
                    )}
                  </button>
                </form>
              );
            })() : (
              <form onSubmit={handleConfirmRegisterOtp} className="space-y-3">
                <div className="p-3.5 rounded-xl bg-white/[0.03] border border-white/[0.08] text-zinc-200 text-xs space-y-2">
                  <div className="flex items-center justify-between">
                    <span className="font-semibold flex items-center gap-1.5 text-emerald-400">
                      <Mail className="w-4 h-4 text-emerald-400" />
                      <span>{language === 'vi' ? 'Xác thực Email' : 'Verify Email'}</span>
                    </span>
                    <span className="text-[10px] font-medium text-emerald-400/90 bg-emerald-500/10 px-2 py-0.5 rounded-md border border-emerald-500/20">
                      Email OTP
                    </span>
                  </div>
                  <p className="text-[11px] text-zinc-300 leading-relaxed">
                    {language === 'vi' ? 'Mã xác thực đã được gửi tới ' : 'A verification code was sent to '}
                    <strong className="text-white">{registerEmail.trim().toLowerCase()}</strong>
                    {language === 'vi'
                      ? ' cho tài khoản '
                      : ' for account '}
                    <strong className="text-white">@{sanitizeUsernameInput(registerUsername)}</strong>.
                  </p>
                  <div className="pt-2 flex flex-wrap items-center justify-between gap-2 border-t border-white/[0.07]">
                    <button
                      type="button"
                      disabled={loading}
                      onClick={async () => {
                        setError(null);
                        setSuccessMsg(null);
                        setLoading(true);
                        try {
                          await sendEmailRecoveryOtp(registerEmail.trim().toLowerCase());
                          setSuccessMsg(t('resetCodeSent'));
                        } catch (err: any) {
                          setError(err?.message || (language === 'vi' ? 'Không thể gửi lại mã OTP.' : 'Failed to resend OTP.'));
                        } finally {
                          setLoading(false);
                        }
                      }}
                      className="text-[11px] text-emerald-400 hover:text-emerald-300 font-medium cursor-pointer transition-colors disabled:opacity-50"
                    >
                  {otpCooldown > 0 ? ((language === 'vi' ? 'Gửi lại sau ' : 'Resend in ') + otpCooldown + 's') : (language === 'vi' ? 'Gửi lại mã OTP' : 'Resend OTP')}
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        setRegisterStep('form');
                        setRegisterOtpInput('');
                        setError(null);
                        setSuccessMsg(null);
                      }}
                      className="text-[11px] text-zinc-400 hover:text-white cursor-pointer transition-colors"
                    >
                      ← {language === 'vi' ? 'Đổi email' : 'Change email'}
                    </button>
                  </div>
                </div>

                <div>
                  <label className="block text-xs font-medium text-zinc-400 mb-1.5">
                    {t('enterResetCode')}
                  </label>
                  <input
                    type="text"
                    required
                    inputMode="numeric"
                    maxLength={8}
                    value={registerOtpInput}
                    onChange={(e) => setRegisterOtpInput(e.target.value.replace(/\D/g, '').slice(0, 8))}
                    placeholder="000000"
                    autoFocus
                    className="w-full py-2.5 px-3 text-center tracking-[0.3em] font-mono font-bold text-lg bg-[#09090c] text-white rounded-xl border border-white/[0.1] focus:border-white/35 outline-none transition-colors"
                  />
                </div>

                <button
                  type="submit"
                  disabled={loading || registerOtpInput.trim().length < 6}
                  className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed"
                >
                  {loading ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : (
                    <span>{language === 'vi' ? 'Xác minh & Tạo tài khoản' : 'Verify & Create Account'}</span>
                  )}
                </button>
              </form>
            )}
          </div>
        ) : activeTab === 'forgot_password' ? (
          /* 2. MÀN HÌNH QUÊN MẬT KHẨU (Tài khoản Email cũ) */
          <div className="space-y-4 animate-in fade-in duration-200">
            <div className="flex items-center gap-2.5 border-b border-white/[0.07] pb-3">
              <button
                type="button"
                onClick={() => {
                  if (codeSentStep) {
                    setCodeSentStep(false);
                    setResetCodeInput('');
                    setNewPasswordInput('');
                    setResetUserHas2Fa(false);
                    setError(null);
                    setSuccessMsg(null);
                  } else {
                    setActiveTab('login');
                    setError(null);
                    setSuccessMsg(null);
                    setCodeSentStep(false);
                    setTargetResetUser(null);
                    setResetCodeInput('');
                    setNewPasswordInput('');
                    setResetUserHas2Fa(false);
                  }
                }}
                className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
                title="Quay lại"
              >
                <ArrowLeft className="w-4 h-4" />
              </button>
              <div>
                <h3 className="text-[13px] font-semibold text-white flex items-center gap-1.5">
                  <KeyRound className="w-3.5 h-3.5 text-zinc-300" />
                  <span>{t('forgotPasswordTitle')}</span>
                </h3>
                <p className="text-[11px] text-zinc-500">{t('forgotPasswordDesc')}</p>
              </div>
            </div>

            {error && (
              <div className="p-2.5 rounded-xl bg-red-500/10 border border-red-500/25 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            {successMsg && (
              <div className="p-2.5 rounded-xl bg-emerald-500/10 border border-emerald-500/25 text-emerald-400 text-xs flex items-start gap-1.5">
                <CheckCircle2 className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{successMsg}</span>
              </div>
            )}

            {!codeSentStep ? (
              <div className="space-y-3">
                {/* Cách khôi phục nhanh nhất: Đăng nhập lại bằng Google để vào app đổi mật khẩu */}
                <div className="p-3.5 rounded-xl bg-white/[0.03] border border-white/[0.08] space-y-2.5">
                  <p className="text-[11px] text-zinc-300 leading-relaxed">
                    <strong className="text-white">Khuyên dùng:</strong> Đăng nhập lại bằng <strong className="text-white">Google</strong> đã liên kết để vào thẳng app, sau đó mở <span className="text-white font-medium">Hồ sơ → Bảo mật</span> để <strong>đổi mật khẩu mới</strong>.
                  </p>
                  <button
                    type="button"
                    onClick={() => {
                      setActiveTab('login');
                      handleGoogleOAuthLogin();
                    }}
                    disabled={googleLoading || loading}
                    className="w-full py-2.5 px-3 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-xs rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-60"
                  >
                    <svg className="w-3.5 h-3.5 flex-shrink-0" viewBox="0 0 24 24">
                      <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" />
                      <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" />
                      <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z" />
                      <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z" />
                    </svg>
                    <span>Đăng nhập bằng Google để đổi mật khẩu</span>
                  </button>
                </div>

                <form onSubmit={handleSendRecoveryCode} className="space-y-3 pt-2 border-t border-white/[0.07]">
                  <div>
                    <label className="block text-xs font-medium text-zinc-400 mb-1.5">
                      {language === 'vi' ? 'Hoặc đặt lại qua Email / 2FA' : 'Or reset via Email / 2FA'}
                    </label>
                    <div className="relative flex items-center">
                      <Mail className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                      <input
                        type="text"
                        required
                        value={forgotEmail}
                        onChange={(e) => setForgotEmail(e.target.value)}
                        placeholder={language === 'vi' ? 'Username hoặc email...' : 'Username or email...'}
                        className="w-full pl-9 pr-3 py-2.5 bg-[#09090c] text-white placeholder:text-zinc-500 text-[13px] rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors font-sans"
                      />
                    </div>
                  </div>

                  <button
                    type="submit"
                    disabled={loading}
                    className="w-full py-2.5 px-4 bg-white/[0.09] hover:bg-white/[0.15] border border-white/[0.1] text-white font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50"
                  >
                    {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <span>{t('sendResetCode')}</span>}
                  </button>
                </form>
              </div>
            ) : (
              <form onSubmit={handleConfirmResetPassword} className="space-y-3">
                {resetUserHas2Fa ? (
                  <div className="p-3.5 rounded-xl bg-white/[0.03] border border-white/[0.08] text-zinc-200 text-xs space-y-2">
                    <div className="flex items-center justify-between">
                      <span className="font-semibold flex items-center gap-1.5 text-white">
                        <ShieldCheck className="w-4 h-4 text-zinc-300" />
                        <span>Xác minh 2 lớp (2FA)</span>
                      </span>
                      <span className="text-[10px] font-medium text-zinc-400 bg-white/[0.06] px-2 py-0.5 rounded-md border border-white/[0.08]">
                        Google Authenticator
                      </span>
                    </div>
                    <p className="text-[11px] text-zinc-400 leading-relaxed">
                      Tài khoản của bạn đã bật bảo mật 2 lớp. Vui lòng mở ứng dụng <strong className="text-zinc-200">Google Authenticator</strong> hoặc <strong className="text-zinc-200">Microsoft Authenticator</strong> trên điện thoại và nhập mã xác thực 6 chữ số đang chạy.
                    </p>
                    {targetResetUser?.email && (
                      <div className="pt-2 flex items-center justify-between border-t border-white/[0.07]">
                        <button
                          type="button"
                          disabled={loading}
                          onClick={async () => {
                            if (!targetResetUser?.email) return;
                            setError(null);
                            setSuccessMsg(null);
                            setLoading(true);
                            try {
                              await sendEmailRecoveryOtp(targetResetUser.email.toLowerCase());
                              setResetUserHas2Fa(false);
                              setResetCodeInput('');
                              setSuccessMsg(t('resetCodeSent'));
                            } catch (err: any) {
                              setError(err?.message || 'Không thể gửi email OTP.');
                            } finally {
                              setLoading(false);
                            }
                          }}
                          className="text-[11px] text-zinc-300 hover:text-white flex items-center gap-1 cursor-pointer transition-colors disabled:opacity-50"
                        >
                          <Mail className="w-3 h-3" />
                          <span>Chuyển sang xác nhận bằng Email</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            setCodeSentStep(false);
                            setResetCodeInput('');
                            setNewPasswordInput('');
                            setResetUserHas2Fa(false);
                            setError(null);
                            setSuccessMsg(null);
                          }}
                          className="text-[11px] text-zinc-400 hover:text-white cursor-pointer transition-colors"
                        >
                          ← Đổi tài khoản
                        </button>
                      </div>
                    )}
                  </div>
                ) : (
                  <div className="p-3.5 rounded-xl bg-emerald-500/[0.06] border border-emerald-500/20 text-zinc-200 text-xs space-y-2">
                    <div className="flex items-center justify-between">
                      <span className="font-semibold flex items-center gap-1.5 text-emerald-400">
                        <Mail className="w-4 h-4 text-emerald-400" />
                        <span>Xác thực qua Email</span>
                      </span>
                      <span className="text-[10px] font-medium text-emerald-400/90 bg-emerald-500/10 px-2 py-0.5 rounded-md border border-emerald-500/20">
                        Email OTP
                      </span>
                    </div>
                    <p className="text-[11px] text-zinc-300 leading-relaxed">
                      Mã xác nhận OTP đã được gửi tới email <strong className="text-white">{targetResetUser?.email}</strong>{targetResetUser?.username ? <> (Tài khoản: <strong className="text-white">@{targetResetUser.username}</strong>)</> : null}. Vui lòng kiểm tra hộp thư đến (và thư mục Spam/Rác) để lấy mã.
                    </p>
                    <div className="pt-2 flex flex-wrap items-center justify-between gap-2 border-t border-white/[0.07]">
                      <div className="flex items-center gap-3">
                        <button
                          type="button"
                          disabled={loading || !targetResetUser?.email}
                          onClick={async () => {
                            if (!targetResetUser?.email) return;
                            setError(null);
                            setSuccessMsg(null);
                            setLoading(true);
                            try {
                              await sendEmailRecoveryOtp(targetResetUser.email.toLowerCase());
                              setSuccessMsg(t('resetCodeSent'));
                            } catch (err: any) {
                              setError(err?.message || 'Không thể gửi lại mã OTP.');
                            } finally {
                              setLoading(false);
                            }
                          }}
                          className="text-[11px] text-emerald-400 hover:text-emerald-300 font-medium cursor-pointer transition-colors disabled:opacity-50"
                        >
                    {otpCooldown > 0 ? ((language === 'vi' ? 'Gửi lại sau ' : 'Resend in ') + otpCooldown + 's') : (language === 'vi' ? 'Gửi lại mã' : 'Resend code')}
                        </button>
                        {targetResetUser?.two_factor_secret && (
                          <button
                            type="button"
                            onClick={() => {
                              setResetUserHas2Fa(true);
                              setResetCodeInput('');
                              setError(null);
                            }}
                            className="text-[11px] text-zinc-300 hover:text-white flex items-center gap-1 cursor-pointer transition-colors"
                          >
                            <ShieldCheck className="w-3 h-3" />
                            <span>Dùng Google Authenticator</span>
                          </button>
                        )}
                      </div>
                      <button
                        type="button"
                        onClick={() => {
                          setCodeSentStep(false);
                          setResetCodeInput('');
                          setNewPasswordInput('');
                          setResetUserHas2Fa(false);
                          setError(null);
                          setSuccessMsg(null);
                        }}
                        className="text-[11px] text-zinc-400 hover:text-white cursor-pointer transition-colors"
                      >
                        ← Đổi tài khoản
                      </button>
                    </div>
                  </div>
                )}

                <div>
                  <label className="block text-xs font-medium text-zinc-400 mb-1.5">
                    {resetUserHas2Fa ? 'Mã 2FA Google Authenticator (6 chữ số)' : t('enterResetCode')}
                  </label>
                  <input
                    type="text"
                    required
                    inputMode="numeric"
                    maxLength={resetUserHas2Fa ? 6 : 8}
                    value={resetCodeInput}
                    onChange={(e) => setResetCodeInput(e.target.value.replace(/\D/g, '').slice(0, resetUserHas2Fa ? 6 : 8))}
                    placeholder="000000"
                    autoFocus
                    className="w-full py-2.5 px-3 text-center tracking-[0.3em] font-mono font-bold text-lg bg-[#09090c] text-white rounded-xl border border-white/[0.1] focus:border-white/35 outline-none transition-colors"
                  />
                </div>

                <div>
                  <label className="block text-xs font-medium text-zinc-400 mb-1.5">
                    {t('newPassword')}
                  </label>
                  <div className="relative flex items-center">
                    <Lock className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                    <input
                      type="password"
                      required
                      minLength={8}
                      maxLength={64}
                      value={newPasswordInput}
                      onChange={(e) => setNewPasswordInput(e.target.value)}
                      placeholder="Nhập mật khẩu mới (8+ ký tự, chữ & số)..."
                      className="w-full pl-9 pr-3 py-2.5 bg-[#09090c] text-white placeholder:text-zinc-500 text-[13px] rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                    />
                  </div>
                  <PasswordStrengthMeter password={newPasswordInput} language={language} />
                </div>

                <button
                  type="submit"
                  disabled={loading || !evaluatePasswordStrength(newPasswordInput, language).isValid}
                  className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed"
                >
                  {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <span>{t('confirmReset')}</span>}
                </button>
              </form>
            )}
          </div>
        ) : (
          /* 3. MÀN HÌNH CHÍNH: 2 TAB (1. TÀI KHOẢN LƯU TRÊN MÁY | 2. ĐĂNG NHẬP TÀI KHOẢN KHÁC - GOOGLE Ở TRÊN) */
          <div className="space-y-4">
            {/* 2-Tab Navigation */}
            <div className="grid grid-cols-2 p-1 rounded-xl bg-white/[0.04] border border-white/[0.06] gap-1">
              <button
                type="button"
                onClick={() => {
                  setLoginModeTab('saved');
                  setError(null);
                }}
                className={`py-2 px-2.5 rounded-lg text-xs transition-all cursor-pointer flex items-center justify-center gap-1.5 min-w-0 border ${
                  loginModeTab === 'saved'
                    ? 'bg-white/[0.11] text-white font-semibold border-white/[0.08] shadow-sm'
                    : 'text-zinc-400 hover:text-zinc-200 font-medium border-transparent hover:bg-white/[0.04]'
                }`}
              >
                <span className="truncate">{language === 'vi' ? 'Tài khoản trên máy' : 'Saved accounts'}</span>
                <span className="px-1.5 py-0.5 rounded-md text-[10px] font-medium bg-white/[0.08] text-zinc-300 shrink-0">
                  {savedAccounts.length}
                </span>
              </button>
              <button
                type="button"
                onClick={() => {
                  setLoginModeTab('other');
                  if (selectedSavedAccount) {
                    setSelectedSavedAccount(null);
                    setIdentifier('');
                    setPassword('');
                  }
                  setError(null);
                }}
                className={`py-2 px-2.5 rounded-lg text-xs transition-all cursor-pointer truncate border ${
                  loginModeTab === 'other'
                    ? 'bg-white/[0.11] text-white font-semibold border-white/[0.08] shadow-sm'
                    : 'text-zinc-400 hover:text-zinc-200 font-medium border-transparent hover:bg-white/[0.04]'
                }`}
              >
                {language === 'vi' ? 'Tài khoản khác' : 'Other account'}
              </button>
            </div>

            {/* Error Alert */}
            {error && (
              <div className="p-2.5 rounded-xl bg-red-500/10 border border-red-500/25 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            {loginModeTab === 'saved' ? (
              /* TAB 1: ĐĂNG NHẬP NHANH CÁC TÀI KHOẢN ĐÃ LƯU TRÊN MÁY */
              savedAccounts.length > 0 ? (
                <div className="space-y-3 animate-in fade-in duration-150">
                  <div className="flex items-center justify-between px-0.5">
                    <span className="text-xs font-medium text-zinc-400">
                      {t('savedAccounts')} ({savedAccounts.length})
                    </span>
                    <button
                      type="button"
                      onClick={handleUseOtherAccount}
                      className="text-xs text-zinc-400 hover:text-white transition-colors cursor-pointer"
                    >
                      {language === 'vi' ? '+ Tài khoản khác' : '+ Other account'}
                    </button>
                  </div>

                  <div className="rounded-xl bg-white/[0.025] border border-white/[0.07] p-1.5 space-y-1 max-h-[252px] overflow-y-auto no-scrollbar">
                    {savedAccounts.map(acc => {
                      const isSelected = selectedSavedAccount?.id === acc.id;
                      return (
                        <div
                          key={acc.id}
                          onClick={() => handlePickSavedAccount(acc)}
                          className={`p-2 rounded-lg border flex items-center justify-between gap-2.5 transition-colors cursor-pointer ${
                            isSelected
                              ? 'bg-white/[0.08] border-white/[0.2] text-white'
                              : 'bg-transparent border-transparent hover:bg-white/[0.04] text-zinc-300'
                          }`}
                        >
                          <div className="flex items-center gap-2.5 min-w-0">
                            <div className="w-9 h-9 rounded-full overflow-hidden bg-zinc-800 border border-white/10 flex items-center justify-center font-semibold text-xs flex-shrink-0 text-zinc-200 relative">
                              <span>{(acc.displayName || acc.username || 'U').charAt(0).toUpperCase()}</span>
                              {acc.avatar && (
                                <img
                                  src={acc.avatar}
                                  alt="avatar"
                                  referrerPolicy="no-referrer"
                                  onError={(e) => { (e.currentTarget as HTMLImageElement).style.display = 'none'; }}
                                  className="absolute inset-0 w-full h-full object-cover"
                                />
                              )}
                            </div>
                            <div className="min-w-0">
                              <div className="flex items-center gap-1.5">
                                <p className="text-[13px] font-semibold truncate leading-tight text-white">
                                  {acc.displayName || acc.username}
                                </p>
                                {acc.savedPassword ? (
                                  <button
                                    type="button"
                                    onClick={(e) => handleForgetSavedPassword(e, acc.id)}
                                    className="text-[10px] font-medium text-emerald-400/90 bg-emerald-500/10 hover:bg-red-500/15 hover:text-red-300 px-1.5 py-0.5 rounded-md border border-emerald-500/20 hover:border-red-500/30 flex items-center gap-0.5 cursor-pointer transition-colors shrink-0"
                                    title="Đã lưu mật khẩu — nhấn để bỏ lưu mật khẩu (tăng bảo mật)"
                                  >
                                    <Lock className="w-2.5 h-2.5" />
                                  </button>
                                ) : (
                                  <span
                                    className="text-[10px] font-medium text-zinc-400 bg-white/[0.05] px-1.5 py-0.5 rounded-md border border-white/[0.08] shrink-0"
                                    title="Chưa lưu mật khẩu — cần nhập mật khẩu khi đăng nhập"
                                  >
                                    Cần mật khẩu
                                  </span>
                                )}
                              </div>
                              <p className="text-[11px] font-sans text-zinc-500 truncate mt-0.5">
                                @{acc.username}{acc.email ? ` • ${acc.email}` : ''}
                              </p>
                            </div>
                          </div>

                          <div className="flex items-center gap-1 shrink-0">
                            {isSelected && (
                              <span className="w-4 h-4 rounded-full bg-white text-black flex items-center justify-center">
                                <Check className="w-2.5 h-2.5 stroke-[3]" />
                              </span>
                            )}
                            <button
                              type="button"
                              onClick={(e) => handleRemoveSavedAccount(e, acc.id)}
                              className="p-1.5 rounded-lg text-zinc-600 hover:text-red-400 hover:bg-red-500/10 cursor-pointer transition-colors"
                              title={t('removeSavedAccount')}
                            >
                              <Trash2 className="w-3.5 h-3.5" />
                            </button>
                          </div>
                        </div>
                      );
                    })}
                  </div>

                  {/* Khu vực xác nhận đăng nhập: nếu đã lưu mật khẩu -> 1 chạm; nếu chưa lưu -> BẮT BUỘC nhập mật khẩu */}
                  {selectedSavedAccount && (
                    selectedSavedAccount.savedPassword ? (
                      <button
                        type="button"
                        onClick={() => handleConfirmQuickLogin()}
                        disabled={loading || googleLoading}
                        className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 active:scale-[0.99] text-[#09090b] font-semibold text-[13px] rounded-xl transition-all flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-50"
                      >
                        {loading ? (
                          <Loader2 className="w-4 h-4 animate-spin text-black" />
                        ) : (
                          <>
                            <span className="truncate">
                              {language === 'vi'
                                ? `Tiếp tục với @${selectedSavedAccount.username}`
                                : `Continue as @${selectedSavedAccount.username}`}
                            </span>
                            <ChevronRight className="w-4 h-4 shrink-0" />
                          </>
                        )}
                      </button>
                    ) : (
                      <form onSubmit={handleConfirmQuickLogin} className="pt-3 border-t border-white/[0.07] space-y-2.5 animate-in fade-in duration-150">
                        <div className="flex items-center justify-between gap-2">
                          <span className="text-xs font-sans text-zinc-300 flex items-center gap-1.5 truncate">
                            <Lock className="w-3.5 h-3.5 text-zinc-400 shrink-0" />
                            <span className="truncate">Nhập mật khẩu để vào @{selectedSavedAccount.username}</span>
                          </span>
                          <button
                            type="button"
                            onClick={handleOpenForgotPassword}
                            className="text-xs text-zinc-400 hover:text-white transition-colors cursor-pointer shrink-0"
                          >
                            Quên mật khẩu?
                          </button>
                        </div>

                        <div className="relative flex items-center">
                          <Lock className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                          <input
                            ref={quickPasswordInputRef}
                            type={showQuickPassword ? 'text' : 'password'}
                            required
                            value={quickPasswordInput}
                            onChange={(e) => setQuickPasswordInput(e.target.value)}
                            placeholder={`Mật khẩu cho @${selectedSavedAccount.username}...`}
                            className="w-full pl-9 pr-9 py-2.5 bg-[#09090c] text-white placeholder:text-zinc-500 text-[13px] rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                          />
                          <button
                            type="button"
                            onClick={() => setShowQuickPassword(p => !p)}
                            className="absolute right-2.5 text-zinc-500 hover:text-white cursor-pointer"
                            title={showQuickPassword ? 'Ẩn mật khẩu' : 'Xem mật khẩu'}
                          >
                            {showQuickPassword ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                          </button>
                        </div>

                        <label className="flex items-center gap-2 cursor-pointer select-none group">
                          <input
                            type="checkbox"
                            checked={quickRememberPassword}
                            onChange={(e) => setQuickRememberPassword(e.target.checked)}
                            className="w-3.5 h-3.5 rounded border border-white/20 bg-[#121218] focus:ring-0 cursor-pointer accent-white"
                          />
                          <span className="text-[11px] text-zinc-400 group-hover:text-white transition-colors">
                            Lưu mật khẩu cho lần đăng nhập sau
                          </span>
                        </label>

                        <button
                          type="submit"
                          disabled={loading || googleLoading || !quickPasswordInput}
                          className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 active:scale-[0.99] text-[#09090b] font-semibold text-[13px] rounded-xl transition-all flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed"
                        >
                          {loading ? (
                            <Loader2 className="w-4 h-4 animate-spin text-black" />
                          ) : (
                            <>
                              <Lock className="w-3.5 h-3.5" />
                              <span>Xác nhận mật khẩu & Đăng nhập</span>
                            </>
                          )}
                        </button>
                      </form>
                    )
                  )}
                </div>
              ) : (
                <div className="p-5 rounded-xl bg-white/[0.025] border border-white/[0.07] text-center space-y-3">
                  <p className="text-xs text-zinc-400">Chưa có tài khoản nào được lưu trên thiết bị này.</p>
                  <div className="flex flex-col sm:flex-row items-center justify-center gap-2">
                    <button
                      type="button"
                      onClick={() => setLoginModeTab('other')}
                      className="px-4 py-2 rounded-xl bg-white text-[#09090b] text-xs font-semibold cursor-pointer hover:bg-zinc-200 transition-colors"
                    >
                      Đăng nhập bằng tài khoản khác
                    </button>
                    <button
                      type="button"
                      onClick={handleOpenRegister}
                      className="px-3.5 py-2 rounded-xl bg-white/[0.06] hover:bg-white/[0.12] border border-white/[0.08] text-white text-xs font-medium cursor-pointer transition-colors"
                    >
                      {language === 'vi' ? 'Tạo tài khoản bằng Email' : 'Create account with Email'}
                    </button>
                  </div>
                </div>
              )
            ) : (
              /* TAB 2: ĐĂNG NHẬP BẰNG TÀI KHOẢN KHÁC (GOOGLE Ở TRÊN + USERNAME & MẬT KHẨU BÊN DƯỚI) */
              <div className="space-y-3.5 animate-in fade-in duration-150">
                {/* GOOGLE OAUTH2 ĐẶT LÊN TRÊN */}
                <button
                  type="button"
                  onClick={handleGoogleOAuthLogin}
                  disabled={googleLoading || loading}
                  className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 active:scale-[0.99] text-[#09090b] font-semibold text-[13px] rounded-xl transition-all flex items-center justify-center gap-2.5 cursor-pointer disabled:opacity-60 disabled:cursor-wait"
                >
                  {googleLoading ? (
                    <Loader2 className="w-4 h-4 animate-spin text-black" />
                  ) : (
                    <svg className="w-4 h-4 flex-shrink-0" viewBox="0 0 24 24">
                      <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" />
                      <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" />
                      <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z" />
                      <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z" />
                    </svg>
                  )}
                  <span>
                    {googleLoading
                      ? (language === 'vi' ? 'Đang chờ Google...' : 'Waiting for Google...')
                      : t('googleLogin')}
                  </span>
                </button>

                {/* ĐƯỜNG PHÂN CÁCH */}
                <div className="flex items-center gap-3 text-[11px] font-sans text-zinc-500">
                  <div className="flex-1 h-px bg-white/[0.07]" />
                  <span>{language === 'vi' ? 'hoặc' : 'or'}</span>
                  <div className="flex-1 h-px bg-white/[0.07]" />
                </div>

                {/* ĐĂNG NHẬP BẰNG USERNAME & MẬT KHẨU */}
                <form onSubmit={handleSubmit} className="p-3.5 rounded-xl bg-white/[0.025] border border-white/[0.07] space-y-2.5">
                  <div className="flex items-center justify-between">
                    <span className="text-xs font-medium text-zinc-300 flex items-center gap-1.5">
                      <UserIcon className="w-3.5 h-3.5 text-zinc-400" />
                      <span>{language === 'vi' ? 'Đăng nhập' : 'Sign in'}</span>
                    </span>
                    <button
                      type="button"
                      onClick={handleOpenForgotPassword}
                      className="text-xs text-zinc-400 hover:text-white transition-colors cursor-pointer"
                    >
                      Quên mật khẩu?
                    </button>
                  </div>

                  <div>
                    <div className="relative flex items-center">
                      <UserIcon className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                      <input
                        type="text"
                        required
                        value={identifier}
                        onChange={(e) => {
                          setIdentifier(e.target.value);
                          if (
                            selectedSavedAccount &&
                            e.target.value.trim().replace(/^@+/, '').toLowerCase() !== selectedSavedAccount.username.toLowerCase() &&
                            e.target.value.trim().toLowerCase() !== (selectedSavedAccount.email || '').toLowerCase()
                          ) {
                            setSelectedSavedAccount(null);
                          }
                        }}
                        placeholder={language === 'vi' ? 'Username hoặc email...' : 'Username or email...'}
                        className="w-full pl-9 pr-3 py-2.5 bg-[#09090c] text-white placeholder:text-zinc-500 text-[13px] rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                      />
                    </div>
                  </div>

                  <div>
                    <div className="relative flex items-center">
                      <Lock className="w-4 h-4 text-zinc-500 absolute left-3 pointer-events-none" />
                      <input
                        ref={passwordInputRef}
                        type={showLoginPassword ? 'text' : 'password'}
                        required
                        value={password}
                        onChange={(e) => setPassword(e.target.value)}
                        placeholder={t('passwordPlaceholder')}
                        className="w-full pl-9 pr-9 py-2.5 bg-[#09090c] text-white placeholder:text-zinc-500 text-[13px] rounded-xl border border-white/[0.08] focus:border-white/30 outline-none transition-colors"
                      />
                      <button
                        type="button"
                        onClick={() => setShowLoginPassword(p => !p)}
                        className="absolute right-2.5 text-zinc-500 hover:text-white cursor-pointer"
                        title={showLoginPassword ? 'Ẩn mật khẩu' : 'Xem mật khẩu'}
                      >
                        {showLoginPassword ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                      </button>
                    </div>

                    {/* Ô tick Lưu mật khẩu */}
                    <div className="flex items-center justify-between mt-2.5 select-none">
                      <label className="flex items-center gap-2 cursor-pointer group">
                        <input
                          type="checkbox"
                          checked={rememberPassword}
                          onChange={(e) => setRememberPassword(e.target.checked)}
                          className="w-3.5 h-3.5 rounded border border-white/20 bg-[#121218] focus:ring-0 cursor-pointer accent-white"
                        />
                        <span className="text-[11px] text-zinc-400 group-hover:text-white transition-colors">
                          {t('rememberPassword')}
                        </span>
                      </label>
                    </div>
                  </div>

                  <button
                    type="submit"
                    disabled={loading || googleLoading}
                    className="w-full py-2.5 px-4 bg-white/[0.09] hover:bg-white/[0.15] border border-white/[0.1] text-white font-semibold text-[13px] rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50"
                  >
                    {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <span>{language === 'vi' ? 'Đăng nhập' : 'Sign in'}</span>}
                  </button>

                  <div className="pt-2 border-t border-white/[0.07] flex items-center justify-center gap-1.5 text-xs text-zinc-400">
                    <span>{language === 'vi' ? 'Chưa có tài khoản?' : "Don't have an account?"}</span>
                    <button
                      type="button"
                      onClick={handleOpenRegister}
                      className="text-white font-semibold underline underline-offset-2 decoration-zinc-500 hover:decoration-white cursor-pointer transition-colors"
                    >
                      {language === 'vi' ? 'Tạo tài khoản' : 'Sign up'}
                    </button>
                  </div>
                </form>
              </div>
            )}
          </div>
        )}

        {isSpyJamOnly && !pendingCredentialUser && !pendingLinkGoogleUser && (
          <button
            type="button"
            onClick={() => {
              if (typeof window !== 'undefined') {
                window.location.href = '/';
              }
            }}
            className="w-full mt-3 py-2.5 px-3 rounded-xl border border-white/[0.08] bg-white/[0.03] hover:bg-white/[0.07] text-zinc-300 hover:text-white text-xs font-medium flex items-center justify-center gap-1.5 transition-colors cursor-pointer"
          >
            <Home className="w-3.5 h-3.5" />
            <span>{language === 'vi' ? 'Quay lại trang chủ' : 'Back to Home'}</span>
          </button>
        )}

        <div className="mt-3.5 text-center">
          <button
            type="button"
            onClick={() => setShowPolicyModal(true)}
            className="text-[11px] text-zinc-400 hover:text-white underline decoration-zinc-600 hover:decoration-white transition-colors cursor-pointer"
          >
            {language === 'vi'
              ? 'Điều khoản & Chính sách'
              : 'Terms & Policy'}
          </button>
        </div>
      </div>

      {showPolicyModal && (() => {
        const policy = language === 'vi' ? ACCOUNT_POLICY_COPY.vi : ACCOUNT_POLICY_COPY.en;
        return (
          <div
            className="fixed inset-0 z-[150] flex items-center justify-center bg-black/80 backdrop-blur-sm p-4"
            onClick={() => setShowPolicyModal(false)}
          >
            <div
              className="w-full max-w-[460px] bg-[#111114] border border-white/[0.1] rounded-2xl shadow-2xl overflow-hidden flex flex-col max-h-[82vh]"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="px-5 py-4 border-b border-white/[0.08] flex items-center justify-between gap-3">
                <div>
                  <h3 className="text-sm font-semibold text-white">{policy.title}</h3>
                  <p className="text-[11px] text-zinc-500 mt-0.5">{policy.updatedAt}</p>
                </div>
                <button
                  type="button"
                  onClick={() => setShowPolicyModal(false)}
                  aria-label="Close policy"
                  className="w-7 h-7 rounded-lg flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/[0.06] cursor-pointer transition-colors"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>

              <div className="px-5 py-4 overflow-y-auto space-y-4 text-xs text-zinc-300 leading-relaxed max-h-[65vh]">
                <p className="text-zinc-400">{policy.intro}</p>
                {policy.sections.map((section) => (
                  <div key={section.title} className="space-y-1.5">
                    <h4 className="text-[13px] font-semibold text-white">{section.title}</h4>
                    <ul className="space-y-1.5 pl-4 list-disc text-zinc-300">
                      {section.items.map((item, idx) => (
                        <li key={idx}>{item}</li>
                      ))}
                    </ul>
                  </div>
                ))}
              </div>

              <div className="px-5 py-3.5 border-t border-white/[0.08] flex items-center justify-end gap-2 bg-[#0d0d10]">
                {pendingCredentialUser ? (
                  <button
                    type="button"
                    onClick={() => {
                      setAcceptedTerms(true);
                      setError(null);
                      setShowPolicyModal(false);
                    }}
                    className="w-full py-2.5 px-4 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-xs rounded-xl transition-colors cursor-pointer"
                  >
                    {language === 'vi' ? 'Tôi đồng ý & Đóng' : 'Agree & Close'}
                  </button>
                ) : (
                  <button
                    type="button"
                    onClick={() => setShowPolicyModal(false)}
                    className="px-4 py-2 bg-white hover:bg-zinc-200 text-[#09090b] font-semibold text-xs rounded-xl transition-colors cursor-pointer"
                  >
                    {language === 'vi' ? 'Đóng' : 'Close'}
                  </button>
                )}
              </div>
            </div>
          </div>
        );
      })()}
    </div>
  );
};
