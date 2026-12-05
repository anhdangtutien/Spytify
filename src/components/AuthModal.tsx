import React, { useState, useEffect, useRef } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { openUrl } from '@tauri-apps/plugin-opener';
import {
  X,
  Lock,
  User as UserIcon,
  Sparkles,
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
import { SpyJamBrandLogo, SpytifyBrandLogo } from './Icons';
import { verifyTotp } from '../services/totp';
import {
  isSupabaseConfigured,
  cloudRegisterUser,
  cloudLoginUser,
  cloudLoginOrLinkGoogleUser,
  cloudSetupUsernameAndPassword,
  cloudLinkGoogleToExistingUser,
  cloudGetAccountSecurityStatus,
  cloudFindUserByUsernameOrEmail,
  cloudResetUserPassword,
  encryptPasswordForUser,
  extractGoogleAvatarFromSessionUser,
  cloudFetchProfilesBasicByIds,
  isRealPasswordHash,
  getSupabaseClient
} from '../services/supabase';
import { getTranslation, LanguageCode } from '../locales/i18n';

interface AuthModalProps {
  isOpen: boolean;
  onClose: () => void;
  onSuccess: (user: User) => void;
  language?: LanguageCode;
  isSpyJamOnly?: boolean;
  accentColor?: string;
  setupCredentialsUser?: User | null;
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
  setupCredentialsUser = null,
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

  // Tabs: 'login' | 'forgot_password'
  const [activeTab, setActiveTab] = useState<'login' | 'forgot_password'>('login');
  const [pendingCredentialUser, setPendingCredentialUser] = useState<User | null>(setupCredentialsUser);
  const [setupUsernameInput, setSetupUsernameInput] = useState(setupCredentialsUser?.username || '');
  const [setupPasswordInput, setSetupPasswordInput] = useState('');
  const [setupConfirmPasswordInput, setSetupConfirmPasswordInput] = useState('');
  const [showSetupPassword, setShowSetupPassword] = useState(false);
  const [setupRememberPassword, setSetupRememberPassword] = useState(false);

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
  const [error, setError] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);

  // Remember password state (default false for privacy unless user explicitly checks it)
  const [rememberPassword, setRememberPassword] = useState<boolean>(false);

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

  // Google Authenticator 2FA Verification States (Login for legacy email accounts)
  const [is2FaStep, setIs2FaStep] = useState(false);
  const [twoFactorCodeInput, setTwoFactorCodeInput] = useState('');
  const [pending2FaUser, setPending2FaUser] = useState<User | null>(null);
  const [pending2FaPassword, setPending2FaPassword] = useState('');

  // Sync forced setupCredentialsUser prop into mandatory credential setup screen
  useEffect(() => {
    if (isOpen && setupCredentialsUser) {
      setPendingCredentialUser(setupCredentialsUser);
      setSetupUsernameInput(setupCredentialsUser.username || '');
      setSetupPasswordInput('');
      setSetupConfirmPasswordInput('');
      setError(null);
      setSuccessMsg(null);
    } else if (!setupCredentialsUser && !isOpen) {
      setPendingCredentialUser(null);
    }
  }, [isOpen, setupCredentialsUser]);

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
    let has2Fa = Boolean(user.two_factor_enabled && user.two_factor_secret);
    let scope = user.two_factor_scope || 'both';
    try {
      const check2fa = await invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: user.id });
      if (check2fa && check2fa[0] && check2fa[1]) {
        has2Fa = true;
        user.two_factor_enabled = true;
        user.two_factor_secret = check2fa[1];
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
    if (!pending2FaUser || !pending2FaUser.two_factor_secret) return;
    setLoading(true);
    setError(null);
    try {
      const isValid = await verifyTotp(twoFactorCodeInput, pending2FaUser.two_factor_secret);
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
        // Fallback kiểm tra savedAccounts hoặc SQLite
        const matchedSaved = savedAccounts.find(a => 
          a.email?.toLowerCase() === cleanInput.toLowerCase() ||
          a.username.toLowerCase() === cleanInput.toLowerCase()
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
              u.email?.toLowerCase() === cleanInput.toLowerCase() ||
              u.username.toLowerCase() === cleanInput.toLowerCase()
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
        // Tài khoản không yêu cầu 2FA cho đặt lại mật khẩu: Tạo mã OTP bảo mật gửi qua Email
        const code = Math.floor(100000 + Math.random() * 900000).toString();

        // Gửi email qua Supabase Auth
        const client = getSupabaseClient();
        if (client) {
          try {
            await client.auth.resetPasswordForEmail(cleanMail);
          } catch {}
        }

        // Lưu tạm mã OTP vào sessionStorage cục bộ (hết hạn sau 15 phút)
        const expiry = Date.now() + 15 * 60 * 1000;
        sessionStorage.setItem(`spytify_otp_${cleanMail}`, JSON.stringify({ code, expiry, userId: foundUser.id }));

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
    if (newPasswordInput.length < 6) {
      setError(t('passwordPlaceholder'));
      return;
    }

    const cleanMail = targetResetUser.email.toLowerCase();
    let valid = false;

    // 1. Nếu tài khoản yêu cầu 2FA khi đặt lại mật khẩu, xác minh bằng mã Google Authenticator (TOTP)
    if (resetUserHas2Fa) {
      try {
        const check2fa = await invoke<[boolean, string | null, string | null]>('auth_get_user_2fa', { userId: targetResetUser.id });
        if (check2fa && check2fa[0] && check2fa[1]) {
          const isValidTotp = await verifyTotp(resetCodeInput.trim(), check2fa[1]);
          if (isValidTotp) {
            valid = true;
          }
        }
      } catch {}
    } else {
      // 2. Nếu không yêu cầu 2FA khi đặt lại mật khẩu, xác minh bằng mã OTP đã gửi qua Email
      const storedOtpRaw = sessionStorage.getItem(`spytify_otp_${cleanMail}`);
      if (storedOtpRaw) {
        try {
          const stored = JSON.parse(storedOtpRaw);
          if (stored.code === resetCodeInput.trim() && Date.now() < stored.expiry) {
            valid = true;
          }
        } catch {}
      }
    }

    if (!valid) {
      setError(
        resetUserHas2Fa
          ? (language === 'vi' ? 'Mã xác thực 2FA (Google Authenticator) không đúng hoặc đã hết hạn.' : 'Invalid or expired 2FA Authenticator code.')
          : t('invalidCode')
      );
      return;
    }

    setLoading(true);
    try {
      // 1. Cập nhật mật khẩu trong SQLite nội bộ bằng Rust
      const [newHash, newSalt] = await invoke<[string, string]>('auth_update_password', {
        userId: targetResetUser.id,
        newPassword: newPasswordInput,
      });

      // 2. Đồng bộ mật khẩu mới + cipher xem lại lên Supabase Cloud
      if (isSupabaseConfigured()) {
        const cipher = await encryptPasswordForUser(targetResetUser.id, newSalt, newPasswordInput);
        await cloudResetUserPassword(targetResetUser.id, newHash, newSalt, cipher);
      }

      sessionStorage.removeItem(`spytify_otp_${cleanMail}`);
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
      setError(typeof err === 'string' ? err : 'Không thể cập nhật mật khẩu.');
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
      if (pendingLinkUserId) {
        try { sessionStorage.setItem('spytify_pending_link_google_uid', pendingLinkUserId); } catch {}
      }
      const { error: oauthErr } = await client.auth.signInWithOAuth({
        provider: 'google',
        options: {
          redirectTo: window.location.origin,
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
        setPendingCredentialUser(user);
        setSetupUsernameInput(user.username || '');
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

  const handleCompleteCredentialSetup = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!pendingCredentialUser) return;
    setError(null);

    const cleanUsername = setupUsernameInput.trim().replace(/^@+/, '').toLowerCase();
    if (cleanUsername.length < 3 || cleanUsername.length > 24 || !/^[a-z0-9_.-]+$/.test(cleanUsername)) {
      setError('Username phải từ 3–24 ký tự (chữ thường, số, ., -, _)');
      return;
    }
    if (setupPasswordInput.length < 6) {
      setError('Mật khẩu tài khoản phải từ 6 ký tự trở lên.');
      return;
    }
    if (setupPasswordInput !== setupConfirmPasswordInput) {
      setError('Xác nhận mật khẩu chưa khớp.');
      return;
    }

    setLoading(true);
    try {
      const [localUpdated, newHash, newSalt, passwordCipher] = await invoke<[User, string, string, string]>(
        'auth_setup_username_and_password',
        {
          userId: pendingCredentialUser.id,
          newUsername: cleanUsername,
          newPassword: setupPasswordInput,
        }
      );

      let finalUser = localUpdated;
      if (isSupabaseConfigured()) {
        finalUser = await cloudSetupUsernameAndPassword(
          localUpdated,
          cleanUsername,
          newHash,
          newSalt,
          passwordCipher
        );
      }

      saveAccountProfileToStorage(finalUser, setupPasswordInput, setupRememberPassword);
      setPendingCredentialUser(null);
      setSetupPasswordInput('');
      setSetupConfirmPasswordInput('');

      if (onCredentialsCompleted) {
        onCredentialsCompleted(finalUser);
      } else {
        onSuccess(finalUser);
        onClose();
      }
    } catch (err: any) {
      setError(err?.message || (typeof err === 'string' ? err : 'Không thể thiết lập Username & Mật khẩu.'));
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[135] flex items-center justify-center bg-black/85 backdrop-blur-md p-4 animate-in fade-in duration-200">
      <div className="w-full max-w-md bg-[#080808] border border-[#1e1e1e] rounded-2xl p-6 shadow-2xl relative transition-all duration-200 max-h-[92vh] overflow-y-auto no-scrollbar">
        {/* Close Button (hidden when mandatory setup/Google link is active) */}
        {!pendingCredentialUser && !pendingLinkGoogleUser && (
          <button
            onClick={handleModalClose}
            className="absolute top-4 right-4 p-1.5 rounded-full text-[#666] hover:text-white hover:bg-[#181818] transition-colors cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        )}

        {/* Brand Header */}
        <div className="text-center mb-5">
          {isSpyJamOnly ? (
            <SpyJamBrandLogo className="w-16 h-16 rounded-2xl mx-auto mb-2.5 shadow-xl border border-white/15" />
          ) : (
            <SpytifyBrandLogo
              accentColor={effectiveAccent}
              className="w-12 h-12 rounded-2xl mx-auto mb-2.5"
            />
          )}
          <h2 className="text-base font-black tracking-tight text-white uppercase flex items-center justify-center gap-1.5">
            {isSpyJamOnly ? 'SPY JAM ACCOUNT' : 'SPYTIFY ACCOUNT'}
          </h2>
          <p className="text-[11px] text-[#888] font-mono">{t('sqliteStatus')}</p>
        </div>

        {/* 0A. MÀN HÌNH BẮT BUỘC THIẾT LẬP USERNAME & MẬT KHẨU (Google lần đầu hoặc tài khoản chưa tạo đủ thông tin) */}
        {pendingCredentialUser ? (
          <div className="space-y-4 animate-in fade-in duration-200">
            <div className="p-3.5 bg-[#0e0e14] rounded-xl border border-cyan-500/35 text-center space-y-1.5">
              <div className="w-11 h-11 rounded-full overflow-hidden bg-zinc-800 border border-cyan-500/40 flex items-center justify-center mx-auto text-cyan-400 font-bold relative">
                <span>{(pendingCredentialUser.display_name || 'U').charAt(0).toUpperCase()}</span>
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
              <h3 className="text-xs font-bold text-white uppercase tracking-wider font-mono">
                {language === 'vi' ? 'Đăng ký Username & Mật khẩu' : 'Set Up Username & Password'}
              </h3>
              <p className="text-[11px] text-zinc-400 leading-relaxed">
                {language === 'vi'
                  ? `Tài khoản ${pendingCredentialUser.email || pendingCredentialUser.display_name} cần có @username và mật khẩu riêng để đăng nhập bằng Cách 1 & đồng bộ bạn bè.`
                  : `Your account needs a @username and password so you can also sign in directly.`}
              </p>
              {pendingCredentialUser.email && (
                <div className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-emerald-500/10 border border-emerald-500/30 text-[10px] font-mono text-emerald-300">
                  <CheckCircle2 className="w-3 h-3" />
                  <span>Google: {pendingCredentialUser.email}</span>
                </div>
              )}
            </div>

            {error && (
              <div className="p-2.5 rounded-lg bg-red-500/10 border border-red-500/30 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            <form onSubmit={handleCompleteCredentialSetup} className="space-y-3">
              <div>
                <label className="block text-[11px] font-semibold uppercase tracking-wider text-[#888] mb-1 font-mono">
                  Username (có thể đổi nếu trước đó theo Google)
                </label>
                <div className="relative flex items-center">
                  <span className="text-zinc-500 text-xs font-mono absolute left-3 pointer-events-none">@</span>
                  <input
                    type="text"
                    required
                    minLength={3}
                    maxLength={24}
                    value={setupUsernameInput}
                    onChange={(e) => setSetupUsernameInput(e.target.value.toLowerCase().replace(/[^a-z0-9_.-]/g, ''))}
                    placeholder="anhdangtutien"
                    autoFocus
                    className="w-full pl-7 pr-3 py-2 bg-[#0f0f0f] text-white text-xs font-mono rounded-lg border border-[#242432] focus:border-cyan-400 outline-none transition-colors"
                  />
                </div>
              </div>

              <div>
                <label className="block text-[11px] font-semibold uppercase tracking-wider text-[#888] mb-1 font-mono">
                  Mật khẩu tài khoản (tối thiểu 6 ký tự)
                </label>
                <div className="relative flex items-center">
                  <Lock className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                  <input
                    type={showSetupPassword ? 'text' : 'password'}
                    required
                    minLength={6}
                    value={setupPasswordInput}
                    onChange={(e) => setSetupPasswordInput(e.target.value)}
                    placeholder="Nhập mật khẩu mới..."
                    className="w-full pl-9 pr-9 py-2 bg-[#0f0f0f] text-white text-xs rounded-lg border border-[#242432] focus:border-cyan-400 outline-none transition-colors"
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
              </div>

              <div>
                <label className="block text-[11px] font-semibold uppercase tracking-wider text-[#888] mb-1 font-mono">
                  Xác nhận mật khẩu
                </label>
                <div className="relative flex items-center">
                  <Lock className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                  <input
                    type={showSetupPassword ? 'text' : 'password'}
                    required
                    minLength={6}
                    value={setupConfirmPasswordInput}
                    onChange={(e) => setSetupConfirmPasswordInput(e.target.value)}
                    placeholder="Nhập lại mật khẩu..."
                    className="w-full pl-9 pr-3 py-2 bg-[#0f0f0f] text-white text-xs rounded-lg border border-[#242432] focus:border-cyan-400 outline-none transition-colors"
                  />
                </div>
              </div>

              <label className="flex items-center gap-2 cursor-pointer select-none group">
                <input
                  type="checkbox"
                  checked={setupRememberPassword}
                  onChange={(e) => setSetupRememberPassword(e.target.checked)}
                  className="w-3.5 h-3.5 rounded border border-[#333] bg-[#121218] text-[#ff2a55] focus:ring-0 cursor-pointer accent-[#ff2a55]"
                />
                <span className="text-[11px] text-[#888] group-hover:text-white transition-colors">
                  Lưu mật khẩu trên thiết bị này để đăng nhập nhanh (tùy chọn)
                </span>
              </label>

              <button
                type="submit"
                disabled={loading || setupUsernameInput.trim().length < 3 || setupPasswordInput.length < 6}
                className="w-full py-2.5 px-4 bg-white hover:bg-zinc-100 text-black font-bold text-xs uppercase tracking-wider rounded-xl transition-all flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50"
              >
                {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <span>Lưu Username & Mật khẩu — Vào ứng dụng</span>}
              </button>

              {(onLogoutForcedSetup || !setupCredentialsUser) && (
                <button
                  type="button"
                  disabled={loading}
                  onClick={() => {
                    setPendingCredentialUser(null);
                    setError(null);
                    if (onLogoutForcedSetup) {
                      onLogoutForcedSetup();
                    }
                  }}
                  className="w-full py-2 rounded-xl text-[11px] text-zinc-400 hover:text-white hover:bg-white/5 transition-colors cursor-pointer font-mono flex items-center justify-center gap-1.5"
                >
                  <LogOut className="w-3.5 h-3.5" />
                  <span>Đăng xuất / Dùng tài khoản khác</span>
                </button>
              )}
            </form>
          </div>
        ) : pendingLinkGoogleUser ? (
          /* 0B. BẮT BUỘC LIÊN KẾT GOOGLE CHO TÀI KHOẢN CŨ CHƯA GẮN GOOGLE */
          <div className="space-y-4 animate-in fade-in duration-200">
            <div className="p-4 bg-[#0e0e14] rounded-xl border border-amber-500/40 text-center space-y-2">
              <div className="w-10 h-10 rounded-full bg-amber-500/10 border border-amber-500/30 flex items-center justify-center mx-auto text-amber-400">
                <Mail className="w-5 h-5" />
              </div>
              <h3 className="text-xs font-bold text-white uppercase tracking-wider font-mono">
                Bắt buộc liên kết tài khoản Google
              </h3>
              <p className="text-[11px] text-zinc-300 leading-relaxed">
                Tài khoản <strong className="text-cyan-400">@{pendingLinkGoogleUser.username}</strong> chưa gắn tài khoản Google. Mỗi tài khoản Spytify cần liên kết 1 Google để bảo mật & khôi phục/xem lại mật khẩu khi cần.
              </p>
            </div>

            {error && (
              <div className="p-2.5 rounded-lg bg-red-500/10 border border-red-500/30 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            <button
              type="button"
              onClick={handleLinkGoogleToLegacyUser}
              disabled={googleLoading}
              className="w-full py-3 px-4 bg-white hover:bg-zinc-100 text-black font-bold text-xs rounded-xl transition-all flex items-center justify-center gap-2.5 cursor-pointer disabled:opacity-60"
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
              className="w-full py-2 rounded-xl text-xs text-zinc-400 hover:text-white hover:bg-white/5 transition-colors cursor-pointer flex items-center justify-center gap-1.5"
            >
              <ArrowLeft className="w-3.5 h-3.5" />
              <span>Quay lại đăng nhập</span>
            </button>
          </div>
        ) : is2FaStep && pending2FaUser ? (
          <div className="space-y-4 animate-in fade-in duration-200">
            <div className="p-3.5 bg-[#0e0e14] rounded-xl border border-cyan-500/30 text-center space-y-1.5">
              <div className="w-10 h-10 rounded-full bg-cyan-500/10 border border-cyan-500/30 flex items-center justify-center mx-auto text-cyan-400">
                <ShieldCheck className="w-5 h-5" />
              </div>
              <h3 className="text-xs font-bold text-white uppercase tracking-wider font-mono">
                Xác thực 2 bước (2FA)
              </h3>
              <p className="text-[11px] text-zinc-400 leading-relaxed">
                Mở ứng dụng <strong className="text-white">Google Authenticator</strong> trên điện thoại và nhập mã 6 chữ số cho tài khoản <strong className="text-cyan-400">@{pending2FaUser.username}</strong>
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
                  className="w-full py-2.5 px-3 text-center text-xl font-mono tracking-[0.3em] font-black rounded-xl bg-[#0e0e12] border border-cyan-500/50 text-cyan-300 outline-none focus:border-cyan-400 focus:ring-1 focus:ring-cyan-500/40"
                  autoFocus
                />
              </div>

              {error && (
                <div className="p-2.5 rounded-lg bg-red-900/20 border border-red-500/30 text-red-400 text-[11px] font-mono flex items-center gap-1.5 animate-in fade-in">
                  <AlertTriangle className="w-3.5 h-3.5 flex-shrink-0" />
                  <span>{error}</span>
                </div>
              )}

              <button
                type="submit"
                disabled={twoFactorCodeInput.length !== 6 || loading}
                className="w-full py-2.5 rounded-xl bg-cyan-400 hover:bg-cyan-300 disabled:opacity-40 disabled:cursor-not-allowed text-black font-bold text-xs uppercase tracking-wider transition-all cursor-pointer shadow-lg shadow-cyan-500/20 flex items-center justify-center gap-2"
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
                className="w-full py-2 rounded-xl text-xs text-zinc-400 hover:text-white hover:bg-white/5 transition-colors cursor-pointer flex items-center justify-center gap-1.5"
              >
                <ArrowLeft className="w-3.5 h-3.5" />
                <span>Quay lại đăng nhập</span>
              </button>
            </form>
          </div>
        ) : activeTab === 'forgot_password' ? (
          /* 2. MÀN HÌNH QUÊN MẬT KHẨU (Tài khoản Email cũ) */
          <div className="space-y-4 animate-in fade-in duration-200">
            <div className="flex items-center gap-2 border-b border-[#181818] pb-3">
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
                className="p-1 rounded text-[#777] hover:text-white cursor-pointer transition-colors"
                title="Quay lại"
              >
                <ArrowLeft className="w-4 h-4" />
              </button>
              <div>
                <h3 className="text-xs font-bold text-white flex items-center gap-1.5">
                  <KeyRound className="w-3.5 h-3.5 text-cyan-400" />
                  <span>{t('forgotPasswordTitle')}</span>
                </h3>
                <p className="text-[10px] text-[#777]">{t('forgotPasswordDesc')}</p>
              </div>
            </div>

            {error && (
              <div className="p-2.5 rounded bg-red-500/10 border border-red-500/30 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            {successMsg && (
              <div className="p-2.5 rounded bg-emerald-500/10 border border-emerald-500/30 text-emerald-400 text-xs flex items-start gap-1.5">
                <CheckCircle2 className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{successMsg}</span>
              </div>
            )}

            {!codeSentStep ? (
              <div className="space-y-3">
                {/* Cách khôi phục nhanh nhất: Đăng nhập lại bằng Google để vào app xem hoặc đổi mật khẩu */}
                <div className="p-3 rounded-xl bg-white/[0.04] border border-white/15 space-y-2">
                  <p className="text-[11px] text-zinc-200 leading-relaxed">
                    <strong className="text-white">Khuyên dùng:</strong> Đăng nhập lại bằng <strong className="text-cyan-300">Google</strong> đã liên kết để vào thẳng app, sau đó mở <span className="font-mono text-white">Hồ sơ → Bảo mật</span> để <strong>xem mật khẩu</strong> hoặc <strong>đổi mật khẩu mới</strong>.
                  </p>
                  <button
                    type="button"
                    onClick={() => {
                      setActiveTab('login');
                      handleGoogleOAuthLogin();
                    }}
                    disabled={googleLoading || loading}
                    className="w-full py-2 px-3 bg-white hover:bg-zinc-100 text-black font-bold text-xs rounded-lg transition-all flex items-center justify-center gap-2 cursor-pointer disabled:opacity-60"
                  >
                    <svg className="w-3.5 h-3.5 flex-shrink-0" viewBox="0 0 24 24">
                      <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" />
                      <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" />
                      <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z" />
                      <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z" />
                    </svg>
                    <span>Đăng nhập bằng Google để xem / đổi mật khẩu</span>
                  </button>
                </div>

                <form onSubmit={handleSendRecoveryCode} className="space-y-3 pt-1 border-t border-[#181818]">
                  <div>
                    <label className="block text-[11px] font-semibold uppercase text-[#777] mb-1 font-mono">
                      {language === 'vi' ? 'Hoặc đặt lại qua Email / 2FA' : 'Or reset via Email / 2FA'}
                    </label>
                    <div className="relative flex items-center">
                      <Mail className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                      <input
                        type="text"
                        required
                        value={forgotEmail}
                        onChange={(e) => setForgotEmail(e.target.value)}
                        placeholder={selectedSavedAccount?.username ? `${selectedSavedAccount.username} hoặc email...` : 'anhdangtutien hoặc email...'}
                        className="w-full pl-9 pr-3 py-2 bg-[#0f0f0f] text-white text-xs rounded-lg border border-[#222] focus:border-cyan-400 outline-none transition-colors font-sans"
                      />
                    </div>
                  </div>

                  <button
                    type="submit"
                    disabled={loading}
                    className="w-full py-2.5 px-4 bg-cyan-500 hover:bg-cyan-400 text-black font-bold text-xs uppercase rounded-lg transition-all flex items-center justify-center gap-2 cursor-pointer shadow-md disabled:opacity-50"
                  >
                    {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <span>{t('sendResetCode')}</span>}
                  </button>
                </form>
              </div>
            ) : (
              <form onSubmit={handleConfirmResetPassword} className="space-y-3">
                {resetUserHas2Fa ? (
                  <div className="p-3.5 rounded-xl bg-[#091520] border border-cyan-500/40 text-cyan-200 text-xs space-y-2 shadow-lg">
                    <div className="flex items-center justify-between">
                      <span className="font-bold flex items-center gap-1.5 text-cyan-300">
                        <ShieldCheck className="w-4 h-4 text-cyan-400" />
                        <span>Xác minh 2 lớp (2FA)</span>
                      </span>
                      <span className="text-[9px] font-mono text-cyan-400/80 bg-cyan-950/60 px-2 py-0.5 rounded border border-cyan-500/30">
                        Google Authenticator
                      </span>
                    </div>
                    <p className="text-[11px] text-zinc-300 leading-relaxed">
                      Tài khoản của bạn đã bật bảo mật 2 lớp. Vui lòng mở ứng dụng <strong>Google Authenticator</strong> hoặc <strong>Microsoft Authenticator</strong> trên điện thoại và nhập mã xác thực 6 chữ số đang chạy.
                    </p>
                    {targetResetUser?.email && (
                      <div className="pt-1 flex items-center justify-between border-t border-cyan-500/20">
                        <button
                          type="button"
                          onClick={() => {
                            setResetUserHas2Fa(false);
                            setError(null);
                          }}
                          className="text-[10px] text-cyan-400 hover:text-cyan-300 font-mono flex items-center gap-1 cursor-pointer"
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
                          className="text-[10px] text-zinc-400 hover:text-white cursor-pointer font-mono"
                        >
                          ← Đổi tài khoản
                        </button>
                      </div>
                    )}
                  </div>
                ) : (
                  <div className="p-3.5 rounded-xl bg-emerald-950/25 border border-emerald-500/30 text-emerald-200 text-xs space-y-2 shadow-lg">
                    <div className="flex items-center justify-between">
                      <span className="font-bold flex items-center gap-1.5 text-emerald-400">
                        <Mail className="w-4 h-4 text-emerald-400" />
                        <span>Xác thực qua Email</span>
                      </span>
                      <span className="text-[9px] font-mono text-emerald-400/80 bg-emerald-950/60 px-2 py-0.5 rounded border border-emerald-500/30">
                        OTP 15 min
                      </span>
                    </div>
                    <p className="text-[11px] text-zinc-300 leading-relaxed">
                      Mã xác nhận 6 chữ số đã được gửi tới email <strong>{targetResetUser?.email}</strong>{targetResetUser?.username ? <> (Tài khoản: <strong className="text-cyan-400">@{targetResetUser.username}</strong>)</> : null}. Vui lòng kiểm tra hộp thư đến (và thư mục Spam/Rác) để lấy mã xác nhận.
                    </p>
                    <div className="pt-1 flex items-center justify-between border-t border-white/5">
                      {targetResetUser?.two_factor_secret ? (
                        <button
                          type="button"
                          onClick={() => {
                            setResetUserHas2Fa(true);
                            setError(null);
                          }}
                          className="text-[10px] text-cyan-400 hover:text-cyan-300 font-mono flex items-center gap-1 cursor-pointer"
                        >
                          <ShieldCheck className="w-3 h-3" />
                          <span>Dùng Google Authenticator (Xác thực tức thì)</span>
                        </button>
                      ) : <span />}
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
                        className="text-[10px] text-zinc-400 hover:text-white cursor-pointer font-mono"
                      >
                        ← Đổi tài khoản
                      </button>
                    </div>
                  </div>
                )}

                <div>
                  <label className="block text-[11px] font-semibold uppercase text-[#777] mb-1 font-mono">
                    {resetUserHas2Fa ? 'Mã 2FA Google Authenticator (6 chữ số)' : t('enterResetCode')}
                  </label>
                  <input
                    type="text"
                    required
                    inputMode="numeric"
                    maxLength={6}
                    value={resetCodeInput}
                    onChange={(e) => setResetCodeInput(e.target.value.replace(/\D/g, '').slice(0, 6))}
                    placeholder="000000"
                    autoFocus
                    className="w-full py-2.5 px-3 text-center tracking-[0.3em] font-mono font-bold text-lg bg-[#0f0f0f] text-cyan-300 rounded-lg border border-[#222] focus:border-cyan-400 outline-none"
                  />
                </div>

                <div>
                  <label className="block text-[11px] font-semibold uppercase text-[#777] mb-1 font-mono">
                    {t('newPassword')}
                  </label>
                  <div className="relative flex items-center">
                    <Lock className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                    <input
                      type="password"
                      required
                      value={newPasswordInput}
                      onChange={(e) => setNewPasswordInput(e.target.value)}
                      placeholder={t('passwordPlaceholder')}
                      className="w-full pl-9 pr-3 py-2 bg-[#0f0f0f] text-white text-xs rounded-lg border border-[#222] focus:border-cyan-400 outline-none transition-colors"
                    />
                  </div>
                </div>

                <button
                  type="submit"
                  disabled={loading}
                  className="w-full py-2.5 px-4 bg-emerald-500 hover:bg-emerald-400 text-black font-bold text-xs uppercase rounded-lg transition-all flex items-center justify-center gap-2 cursor-pointer shadow-md disabled:opacity-50"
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
            <div className="grid grid-cols-2 p-1 rounded-xl bg-[#0e0e14] border border-[#1f1f2b] gap-1">
              <button
                type="button"
                onClick={() => {
                  setLoginModeTab('saved');
                  setError(null);
                }}
                className={`py-2 px-2.5 rounded-lg text-[11px] font-bold transition-all cursor-pointer truncate ${
                  loginModeTab === 'saved'
                    ? 'bg-white text-black shadow-md'
                    : 'text-zinc-400 hover:text-white hover:bg-white/5'
                }`}
              >
                {language === 'vi' ? `Tài khoản trên máy (${savedAccounts.length})` : `Saved (${savedAccounts.length})`}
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
                className={`py-2 px-2.5 rounded-lg text-[11px] font-bold transition-all cursor-pointer truncate ${
                  loginModeTab === 'other'
                    ? 'bg-white text-black shadow-md'
                    : 'text-zinc-400 hover:text-white hover:bg-white/5'
                }`}
              >
                {language === 'vi' ? 'Tài khoản khác' : 'Other Account'}
              </button>
            </div>

            {/* Error Alert */}
            {error && (
              <div className="p-2.5 rounded-lg bg-red-500/10 border border-red-500/30 text-red-400 text-xs flex items-start gap-1.5">
                <AlertTriangle className="w-4 h-4 flex-shrink-0 mt-0.5" />
                <span>{error}</span>
              </div>
            )}

            {loginModeTab === 'saved' ? (
              /* TAB 1: ĐĂNG NHẬP NHANH CÁC TÀI KHOẢN ĐÃ LƯU TRÊN MÁY */
              savedAccounts.length > 0 ? (
                <div className="p-3 rounded-xl bg-[#0e0e14] border border-[#222230] space-y-3 animate-in fade-in duration-150">
                  <div className="flex items-center justify-between">
                    <span className="text-[10px] font-mono font-bold uppercase tracking-wider text-zinc-400">
                      {t('savedAccounts')} ({savedAccounts.length})
                    </span>
                    <button
                      type="button"
                      onClick={handleUseOtherAccount}
                      className="text-[10px] text-cyan-400 hover:text-cyan-300 font-mono cursor-pointer"
                    >
                      + Đăng nhập tài khoản khác
                    </button>
                  </div>

                  <div className="space-y-1.5 max-h-60 overflow-y-auto no-scrollbar">
                    {savedAccounts.map(acc => {
                      const isSelected = selectedSavedAccount?.id === acc.id;
                      return (
                        <div
                          key={acc.id}
                          onClick={() => handlePickSavedAccount(acc)}
                          className={`p-2 rounded-lg border flex items-center justify-between gap-2.5 transition-all cursor-pointer ${
                            isSelected
                              ? 'bg-cyan-500/15 border-cyan-500/60 text-white'
                              : 'bg-black/40 border-white/5 hover:bg-white/5 text-zinc-300'
                          }`}
                        >
                          <div className="flex items-center gap-2 min-w-0">
                            <div className="w-8 h-8 rounded-lg overflow-hidden bg-zinc-800 border border-white/10 flex items-center justify-center font-bold text-xs flex-shrink-0 text-cyan-400 relative">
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
                            <div className="truncate">
                              <div className="flex items-center gap-1.5">
                                <p className="text-xs font-bold truncate leading-tight">{acc.displayName || acc.username}</p>
                                {acc.savedPassword ? (
                                  <button
                                    type="button"
                                    onClick={(e) => handleForgetSavedPassword(e, acc.id)}
                                    className="text-[8.5px] font-mono text-emerald-400 bg-emerald-950/60 hover:bg-red-950/60 hover:text-red-300 px-1.5 py-0.5 rounded border border-emerald-500/30 hover:border-red-500/40 flex items-center gap-0.5 cursor-pointer transition-colors"
                                    title="Đã lưu mật khẩu — nhấn để bỏ lưu mật khẩu (tăng bảo mật)"
                                  >
                                    <Lock className="w-2.5 h-2.5" />
                                  </button>
                                ) : (
                                  <span
                                    className="text-[8.5px] font-mono text-zinc-400 bg-white/5 px-1.5 py-0.5 rounded border border-white/10 shrink-0"
                                    title="Chưa lưu mật khẩu — cần nhập mật khẩu khi đăng nhập"
                                  >
                                    Cần mật khẩu
                                  </span>
                                )}
                              </div>
                              <p className="text-[10px] font-mono text-zinc-500 truncate">
                                @{acc.username}{acc.email ? ` • ${acc.email}` : ''}
                              </p>
                            </div>
                          </div>

                          <button
                            type="button"
                            onClick={(e) => handleRemoveSavedAccount(e, acc.id)}
                            className="p-1 rounded text-zinc-600 hover:text-red-400 hover:bg-red-500/10 cursor-pointer transition-colors"
                            title={t('removeSavedAccount')}
                          >
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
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
                        className="w-full py-2.5 px-3 bg-cyan-400 hover:bg-cyan-300 text-black font-bold text-xs rounded-xl transition-all flex items-center justify-center gap-2 cursor-pointer shadow-md shadow-cyan-500/15 disabled:opacity-50"
                      >
                        {loading ? (
                          <Loader2 className="w-4 h-4 animate-spin text-black" />
                        ) : (
                          <>
                            <Sparkles className="w-3.5 h-3.5" />
                            <span>Xác nhận đăng nhập nhanh (@{selectedSavedAccount.username})</span>
                            <ChevronRight className="w-3.5 h-3.5" />
                          </>
                        )}
                      </button>
                    ) : (
                      <form onSubmit={handleConfirmQuickLogin} className="pt-2.5 border-t border-white/10 space-y-2.5 animate-in fade-in duration-150">
                        <div className="flex items-center justify-between">
                          <span className="text-[10px] font-mono text-amber-300 flex items-center gap-1">
                            <Lock className="w-3 h-3" />
                            <span>Nhập mật khẩu để vào @{selectedSavedAccount.username}</span>
                          </span>
                          <button
                            type="button"
                            onClick={handleOpenForgotPassword}
                            className="text-[10px] text-cyan-400 hover:text-cyan-300 font-mono cursor-pointer"
                          >
                            Quên mật khẩu?
                          </button>
                        </div>

                        <div className="relative flex items-center">
                          <Lock className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                          <input
                            ref={quickPasswordInputRef}
                            type={showQuickPassword ? 'text' : 'password'}
                            required
                            value={quickPasswordInput}
                            onChange={(e) => setQuickPasswordInput(e.target.value)}
                            placeholder={`Mật khẩu cho @${selectedSavedAccount.username}...`}
                            className="w-full pl-9 pr-9 py-2 bg-[#07070a] text-white text-xs rounded-lg border border-[#2a2a38] focus:border-cyan-400 outline-none transition-colors"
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
                            className="w-3.5 h-3.5 rounded border border-[#333] bg-[#121218] text-[#ff2a55] focus:ring-0 cursor-pointer accent-[#ff2a55]"
                          />
                          <span className="text-[11px] text-[#888] group-hover:text-white transition-colors">
                            Lưu mật khẩu cho lần đăng nhập sau
                          </span>
                        </label>

                        <button
                          type="submit"
                          disabled={loading || googleLoading || !quickPasswordInput}
                          className="w-full py-2.5 px-3 bg-cyan-400 hover:bg-cyan-300 text-black font-bold text-xs rounded-xl transition-all flex items-center justify-center gap-2 cursor-pointer shadow-md shadow-cyan-500/15 disabled:opacity-50 disabled:cursor-not-allowed"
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
                <div className="p-5 rounded-xl bg-[#0e0e14] border border-[#222230] text-center space-y-3">
                  <p className="text-xs text-zinc-400">Chưa có tài khoản nào được lưu trên thiết bị này.</p>
                  <button
                    type="button"
                    onClick={() => setLoginModeTab('other')}
                    className="px-4 py-2 rounded-lg bg-white text-black text-xs font-bold cursor-pointer hover:bg-zinc-200 transition-colors"
                  >
                    Đăng nhập bằng tài khoản khác
                  </button>
                </div>
              )
            ) : (
              /* TAB 2: ĐĂNG NHẬP BẰNG TÀI KHOẢN KHÁC (GOOGLE Ở TRÊN + USERNAME & MẬT KHẨU BÊN DƯỚI) */
              <div className="space-y-3.5 animate-in fade-in duration-150">
                {/* GOOGLE OAUTH2 ĐẶT LÊN TRÊN */}
                <div className="space-y-2">
                  <button
                    type="button"
                    onClick={handleGoogleOAuthLogin}
                    disabled={googleLoading || loading}
                    className="w-full py-3 px-4 bg-white hover:bg-zinc-100 text-black font-bold text-xs rounded-xl border border-white/20 transition-all flex items-center justify-center gap-2.5 cursor-pointer shadow-[0_0_20px_rgba(255,255,255,0.12)] disabled:opacity-60 disabled:cursor-wait"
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
                        ? (language === 'vi' ? 'Đang chờ xác thực trên trình duyệt...' : 'Waiting for browser sign-in...')
                        : t('googleLogin')}
                    </span>
                  </button>

                  <p className="text-[10px] text-[#777] text-center leading-relaxed">
                    Mỗi tài khoản bắt buộc gắn Google. Lần đầu đăng nhập sẽ đặt Username & Mật khẩu; quên mật khẩu có thể đăng nhập lại Google để xem hoặc đổi.
                  </p>
                </div>

                {/* ĐƯỜNG PHÂN CÁCH */}
                <div className="flex items-center gap-2 text-[10px] font-mono uppercase tracking-wider text-zinc-500">
                  <div className="flex-1 h-px bg-[#1f1f26]" />
                  <span>Hoặc Username & Mật khẩu</span>
                  <div className="flex-1 h-px bg-[#1f1f26]" />
                </div>

                {/* ĐĂNG NHẬP BẰNG USERNAME & MẬT KHẨU */}
                <form onSubmit={handleSubmit} className="p-3.5 rounded-xl bg-[#0d0d11] border border-[#1e1e26] space-y-3">
                  <div className="flex items-center justify-between">
                    <span className="text-[10px] font-mono font-bold uppercase tracking-wider text-zinc-300 flex items-center gap-1.5">
                      <UserIcon className="w-3.5 h-3.5 text-cyan-400" />
                      <span>Username & Mật khẩu</span>
                    </span>
                    <button
                      type="button"
                      onClick={handleOpenForgotPassword}
                      className="text-[10px] text-cyan-400 hover:text-cyan-300 font-mono cursor-pointer"
                    >
                      Quên mật khẩu?
                    </button>
                  </div>

                  <div>
                    <div className="relative flex items-center">
                      <UserIcon className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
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
                        placeholder="Nhập @username hoặc Email..."
                        className="w-full pl-9 pr-3 py-2 bg-[#07070a] text-white text-xs rounded-lg border border-[#222] focus:border-cyan-400 outline-none transition-colors"
                      />
                    </div>
                  </div>

                  <div>
                    <div className="relative flex items-center">
                      <Lock className="w-4 h-4 text-[#555] absolute left-3 pointer-events-none" />
                      <input
                        ref={passwordInputRef}
                        type={showLoginPassword ? 'text' : 'password'}
                        required
                        value={password}
                        onChange={(e) => setPassword(e.target.value)}
                        placeholder={t('passwordPlaceholder')}
                        className="w-full pl-9 pr-9 py-2 bg-[#07070a] text-white text-xs rounded-lg border border-[#222] focus:border-cyan-400 outline-none transition-colors"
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
                    <div className="flex items-center justify-between mt-2 select-none">
                      <label className="flex items-center gap-2 cursor-pointer group">
                        <input
                          type="checkbox"
                          checked={rememberPassword}
                          onChange={(e) => setRememberPassword(e.target.checked)}
                          className="w-3.5 h-3.5 rounded border border-[#333] bg-[#121218] text-[#ff2a55] focus:ring-0 cursor-pointer accent-[#ff2a55]"
                        />
                        <span className="text-[11px] text-[#888] group-hover:text-white transition-colors">
                          {t('rememberPassword')}
                        </span>
                      </label>
                    </div>
                  </div>

                  <button
                    type="submit"
                    disabled={loading || googleLoading}
                    className="w-full py-2.5 px-4 bg-[#1c1c24] hover:bg-[#272733] border border-[#323242] text-white font-bold text-xs uppercase tracking-wider rounded-lg transition-all flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50"
                  >
                    {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <span>Đăng nhập bằng Username</span>}
                  </button>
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
            className="w-full mt-3 py-2 px-3 rounded-lg border border-white/10 bg-[#121218] hover:bg-[#1a1a24] text-zinc-300 hover:text-white text-xs font-semibold flex items-center justify-center gap-1.5 transition-colors cursor-pointer"
          >
            <Home className="w-3.5 h-3.5" />
            <span>{language === 'vi' ? 'Quay lại trang chủ' : 'Back to Home'}</span>
          </button>
        )}

        <p className="text-[10px] text-[#444] text-center mt-4">
          {t('sqliteFooter')}
        </p>
      </div>
    </div>
  );
};
