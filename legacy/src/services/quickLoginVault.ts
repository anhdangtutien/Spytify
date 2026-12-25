import {
  isNativeSecureStoreAvailable,
  secureGetItem,
  secureRemoveItem,
  secureSetItem,
} from '../utils/secureCredentialStore';

/**
 * Quick-login saved-account vault.
 *
 * On the desktop build the full profile list (including `savedPassword`) lives
 * in the DPAPI-encrypted credential store. `localStorage` only keeps a
 * password-free mirror so the modal can render instantly and older builds /
 * cache cleanup routines still see the expected key.
 *
 * In the browser build nothing changes: the full list stays in `localStorage`.
 */

export interface QuickLoginProfile {
  id: string;
  username: string;
  displayName: string;
  email?: string | null;
  avatar?: string | null;
  lastLogin: number;
  savedPassword?: string;
}

export const QUICK_LOGIN_STORAGE_KEY = 'spytify_saved_account_profiles';

// Encrypted-store key holding the full list (desktop only).
const QUICK_LOGIN_VAULT_KEY = 'spytify_quick_login_profiles_v1';
const MAX_QUICK_LOGIN_PROFILES = 50;

function readLocalStorageValue(key: string): string | null {
  if (typeof window === 'undefined') return null;
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}

function writeLocalStorageValue(key: string, value: string): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(key, value);
  } catch {
    // Ignore quota / private-mode storage errors; the encrypted store still has the data.
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isNonEmptyString(value: unknown): value is string {
  return typeof value === 'string' && value.trim().length > 0;
}

/** Filters untrusted input down to well-formed profiles (never throws). */
function sanitizeQuickLoginProfiles(value: unknown): QuickLoginProfile[] {
  if (!Array.isArray(value)) return [];

  const sanitized: QuickLoginProfile[] = [];
  for (const entry of value) {
    if (!isRecord(entry)) continue;
    if (!isNonEmptyString(entry.id) || !isNonEmptyString(entry.username)) continue;

    const profile: QuickLoginProfile = {
      id: entry.id,
      username: entry.username,
      displayName: isNonEmptyString(entry.displayName) ? entry.displayName : entry.username,
      email: typeof entry.email === 'string' ? entry.email : null,
      avatar: typeof entry.avatar === 'string' ? entry.avatar : null,
      lastLogin:
        typeof entry.lastLogin === 'number' && Number.isFinite(entry.lastLogin)
          ? entry.lastLogin
          : Date.now(),
    };
    // Keep the exact password (whitespace is significant); only '' is treated as absent.
    if (typeof entry.savedPassword === 'string' && entry.savedPassword.length > 0) {
      profile.savedPassword = entry.savedPassword;
    }

    sanitized.push(profile);
    if (sanitized.length >= MAX_QUICK_LOGIN_PROFILES) break;
  }
  return sanitized;
}

/** Parses a localStorage-style JSON string into profiles; errors become `[]`. */
function parseProfiles(raw: string | null): QuickLoginProfile[] {
  if (!raw) return [];
  try {
    return sanitizeQuickLoginProfiles(JSON.parse(raw));
  } catch {
    return [];
  }
}

/** Parses a JSON string but returns `null` when it is not a JSON array at all. */
function parseProfilesArray(raw: string | null): QuickLoginProfile[] | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return null;
    return sanitizeQuickLoginProfiles(parsed);
  } catch {
    return null;
  }
}

function stripPasswords(profiles: QuickLoginProfile[]): Array<Omit<QuickLoginProfile, 'savedPassword'>> {
  return profiles.map(({ savedPassword: _savedPassword, ...rest }) => rest);
}

/**
 * Fast, synchronous view of the saved accounts.
 *
 * On desktop this is the password-free `localStorage` mirror; on the web build
 * it is the full list (passwords included, exactly like before).
 */
export function readQuickLoginProfilesSync(): QuickLoginProfile[] {
  const profiles = parseProfiles(readLocalStorageValue(QUICK_LOGIN_STORAGE_KEY));
  if (!isNativeSecureStoreAvailable()) return profiles;
  return stripPasswords(profiles);
}

/**
 * Loads the full list. On desktop this decrypts the vault and migrates a legacy
 * plaintext `localStorage` list into the encrypted store on first run.
 */
export async function loadQuickLoginProfiles(): Promise<QuickLoginProfile[]> {
  const legacyProfiles = parseProfiles(readLocalStorageValue(QUICK_LOGIN_STORAGE_KEY));

  if (!isNativeSecureStoreAvailable()) return legacyProfiles;

  try {
    const stored = await secureGetItem(QUICK_LOGIN_VAULT_KEY);
    const encryptedProfiles = parseProfilesArray(stored);
    if (encryptedProfiles !== null) return encryptedProfiles;
  } catch {
    return legacyProfiles;
  }

  // No encrypted array yet: migrate the legacy plaintext list (if any).
  if (legacyProfiles.length > 0) {
    await saveQuickLoginProfiles(legacyProfiles);
  }
  return legacyProfiles;
}

/** Persists the list, encrypting it on desktop and keeping only a safe mirror locally. */
export async function saveQuickLoginProfiles(profiles: QuickLoginProfile[]): Promise<void> {
  const sanitized = sanitizeQuickLoginProfiles(profiles);

  try {
    if (!isNativeSecureStoreAvailable()) {
      writeLocalStorageValue(QUICK_LOGIN_STORAGE_KEY, JSON.stringify(sanitized));
      return;
    }

    // Write the password-free mirror first so even a failed encryption never
    // leaves the full list in the legacy plaintext key.
    writeLocalStorageValue(QUICK_LOGIN_STORAGE_KEY, JSON.stringify(stripPasswords(sanitized)));

    if (sanitized.length === 0) {
      await secureRemoveItem(QUICK_LOGIN_VAULT_KEY);
      return;
    }

    await secureSetItem(QUICK_LOGIN_VAULT_KEY, JSON.stringify(sanitized));
  } catch {
    // Quick login is best-effort persistence; storage errors must never surface.
  }
}

/** Drops the stored password for one account while keeping the profile itself. */
export async function forgetQuickLoginPassword(accountId: string): Promise<QuickLoginProfile[]> {
  const profiles = await loadQuickLoginProfiles();
  const updated = profiles.map(profile => {
    if (profile.id !== accountId) return profile;
    const { savedPassword: _removed, ...rest } = profile;
    return rest;
  });
  await saveQuickLoginProfiles(updated);
  return updated;
}

/** Updates the stored password, but only for accounts that already opted in to saving it. */
export async function updateQuickLoginPassword(accountId: string, newPassword: string): Promise<void> {
  if (!newPassword) return;
  const profiles = await loadQuickLoginProfiles();
  const updated = profiles.map(profile =>
    profile.id === accountId && profile.savedPassword
      ? { ...profile, savedPassword: newPassword }
      : profile
  );
  await saveQuickLoginProfiles(updated);
}

/** Removes an account from the saved list entirely. */
export async function removeQuickLoginProfile(accountId: string): Promise<void> {
  if (!accountId) return;
  const profiles = await loadQuickLoginProfiles();
  await saveQuickLoginProfiles(profiles.filter(profile => profile.id !== accountId));
}
