import { LanguageCode } from '../locales/i18n';

export const USERNAME_MIN_LENGTH = 3;
export const USERNAME_MAX_LENGTH = 18;
export const DISPLAY_NAME_MIN_LENGTH = 2;
export const DISPLAY_NAME_MAX_LENGTH = 28;
export const PASSWORD_MIN_LENGTH = 8;
export const PASSWORD_MAX_LENGTH = 64;

export const OFFICIAL_SPYTIFY_EMAIL = 'spytifycorp@gmail.com';
export const OFFICIAL_SPYTIFY_USERNAME = 'spytify';
export const OFFICIAL_SPYTIFY_DISPLAY_NAME = 'Spytify Administration';

export function isOfficialSpytifyEmail(email?: string | null): boolean {
  return String(email || '').trim().toLowerCase() === OFFICIAL_SPYTIFY_EMAIL;
}

export const RESERVED_USERNAMES = new Set([
  'google_user',
  'user',
  'guest',
  'anonymous',
  'unknown',
  'null',
  'undefined',
  'admin',
  'spytify',
  'spyjam',
]);

const RESERVED_DISPLAY_NAMES = new Set([
  'google_user',
  'google user',
  'user',
  'guest',
  'anonymous',
  'unknown',
  'null',
  'undefined',
]);

/** Normalizes live username input to clean lowercase ASCII handles capped at USERNAME_MAX_LENGTH. */
export function sanitizeUsernameInput(raw: string): string {
  return String(raw || '')
    .trim()
    .replace(/^@+/, '')
    .toLowerCase()
    .replace(/[^a-z0-9_.-]/g, '')
    .slice(0, USERNAME_MAX_LENGTH);
}

/** Validates username length, allowed ASCII characters, punctuation edges, and reserved placeholders. */
export function validateUsername(
  raw: string | null | undefined,
  language: LanguageCode = 'vi',
  ownerEmail?: string | null
): string | null {
  const clean = String(raw || '').trim().replace(/^@+/, '');
  if (!clean) {
    return language === 'vi' ? 'Vui lòng nhập @username.' : 'Please enter a @username.';
  }
  if (clean !== clean.toLowerCase() || !/^[a-z0-9_.-]+$/.test(clean)) {
    return language === 'vi'
      ? 'Username chỉ gồm chữ thường không dấu (a–z), số (0–9), dấu ., -, _ và không có khoảng trắng.'
      : 'Username may only use lowercase letters (a-z), numbers, ., -, and _.';
  }
  if (clean.length < USERNAME_MIN_LENGTH || clean.length > USERNAME_MAX_LENGTH) {
    return language === 'vi'
      ? `Username phải từ ${USERNAME_MIN_LENGTH}–${USERNAME_MAX_LENGTH} ký tự.`
      : `Username must be ${USERNAME_MIN_LENGTH}–${USERNAME_MAX_LENGTH} characters.`;
  }
  if (/^[._-]|[._-]$/.test(clean) || clean.includes('..')) {
    return language === 'vi'
      ? 'Username không được bắt đầu/kết thúc bằng dấu ., -, _ hoặc chứa "..".'
      : 'Username cannot start/end with ., -, _ or contain "..".';
  }
  const allowOfficialHandle = clean === OFFICIAL_SPYTIFY_USERNAME && isOfficialSpytifyEmail(ownerEmail);
  if (RESERVED_USERNAMES.has(clean) && !allowOfficialHandle) {
    return language === 'vi'
      ? 'Username mặc định này không hợp lệ, vui lòng đặt @username riêng.'
      : 'This reserved username is not allowed. Please choose your own.';
  }
  return null;
}

export function isValidUsername(raw: string | null | undefined, ownerEmail?: string | null): boolean {
  return validateUsername(raw, 'vi', ownerEmail) === null;
}

/** Validates display name length and rejects system fallback placeholders. */
export function validateDisplayName(
  raw: string | null | undefined,
  language: LanguageCode = 'vi'
): string | null {
  const clean = String(raw || '').trim();
  if (clean.length < DISPLAY_NAME_MIN_LENGTH || clean.length > DISPLAY_NAME_MAX_LENGTH) {
    return language === 'vi'
      ? `Tên hiển thị phải từ ${DISPLAY_NAME_MIN_LENGTH}–${DISPLAY_NAME_MAX_LENGTH} ký tự.`
      : `Display name must be ${DISPLAY_NAME_MIN_LENGTH}–${DISPLAY_NAME_MAX_LENGTH} characters.`;
  }
  if (RESERVED_DISPLAY_NAMES.has(clean.toLowerCase())) {
    return language === 'vi'
      ? 'Vui lòng đặt tên hiển thị thật của bạn (không dùng tên mặc định).'
      : 'Please enter a custom display name.';
  }
  return null;
}

export function isValidDisplayName(raw: string | null | undefined): boolean {
  return validateDisplayName(raw) === null;
}

export function hasValidEmail(raw: string | null | undefined): boolean {
  if (!raw) return false;
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(raw.trim());
}

export interface PasswordStrengthEvaluation {
  isValid: boolean;
  score: 0 | 1 | 2 | 3 | 4;
  label: string;
  colorClass: string;
  textClass: string;
  error: string | null;
  checks: {
    minLength: boolean;
    maxLength: boolean;
    hasLetter: boolean;
    hasNumber: boolean;
    hasSpecial: boolean;
    hasMixedCase: boolean;
  };
}

/** Evaluates password compliance (letters + numbers required, 8–64 chars) and strength tier. */
export function evaluatePasswordStrength(
  password: string,
  language: LanguageCode = 'vi'
): PasswordStrengthEvaluation {
  const pwd = String(password || '');
  const minLength = pwd.length >= PASSWORD_MIN_LENGTH;
  const maxLength = pwd.length <= PASSWORD_MAX_LENGTH;
  const hasLetter = /[a-zA-Z]/.test(pwd);
  const hasNumber = /\d/.test(pwd);
  const hasSpecial = /[^a-zA-Z0-9\s]/.test(pwd);
  const hasMixedCase = /[a-z]/.test(pwd) && /[A-Z]/.test(pwd);

  const isValid = minLength && maxLength && hasLetter && hasNumber;

  let error: string | null = null;
  if (!minLength) {
    error =
      language === 'vi'
        ? `Mật khẩu phải có ít nhất ${PASSWORD_MIN_LENGTH} ký tự.`
        : `Password must be at least ${PASSWORD_MIN_LENGTH} characters.`;
  } else if (!maxLength) {
    error =
      language === 'vi'
        ? `Mật khẩu không được vượt quá ${PASSWORD_MAX_LENGTH} ký tự.`
        : `Password cannot exceed ${PASSWORD_MAX_LENGTH} characters.`;
  } else if (!hasLetter || !hasNumber) {
    error =
      language === 'vi'
        ? 'Mật khẩu bắt buộc phải chứa cả chữ cái và chữ số.'
        : 'Password must include both letters and numbers.';
  }

  let score: 0 | 1 | 2 | 3 | 4 = 0;
  if (pwd.length > 0) {
    if (!isValid) {
      score = 1;
    } else if (hasSpecial && pwd.length >= 10 && (hasMixedCase || pwd.length >= 12)) {
      score = 4;
    } else if (hasSpecial || (hasMixedCase && pwd.length >= 10) || pwd.length >= 12) {
      score = 3;
    } else {
      score = 2;
    }
  }

  const labelMap: Record<0 | 1 | 2 | 3 | 4, { vi: string; en: string; colorClass: string; textClass: string }> = {
    0: { vi: '', en: '', colorClass: 'bg-zinc-700', textClass: 'text-zinc-500' },
    1: { vi: 'Yếu', en: 'Weak', colorClass: 'bg-red-500', textClass: 'text-red-400' },
    2: { vi: 'Trung bình', en: 'Fair', colorClass: 'bg-amber-400', textClass: 'text-amber-300' },
    3: { vi: 'Mạnh', en: 'Strong', colorClass: 'bg-emerald-500', textClass: 'text-emerald-400' },
    4: { vi: 'Rất mạnh', en: 'Very strong', colorClass: 'bg-emerald-400', textClass: 'text-emerald-300' },
  };

  const meta = labelMap[score];

  return {
    isValid,
    score,
    label: language === 'vi' ? meta.vi : meta.en,
    colorClass: meta.colorClass,
    textClass: meta.textClass,
    error,
    checks: {
      minLength,
      maxLength,
      hasLetter,
      hasNumber,
      hasSpecial,
      hasMixedCase,
    },
  };
}
