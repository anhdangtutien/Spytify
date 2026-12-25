import { invoke } from '@tauri-apps/api/core';

/**
 * Credential storage helper.
 *
 * On the desktop build every value is persisted through the Rust
 * `secure_store_*` commands, which encrypt values with Windows DPAPI and keep
 * them in `%APPDATA%\\snutify\\secure-store.json` (see `secure_store_file` in
 * `src-tauri/src/lib.rs`). Plaintext `localStorage` copies are migrated to the
 * encrypted store and removed.
 *
 * In the browser build (including the Tauri web shim) the commands do not
 * exist, so the helper falls back to `localStorage` and keeps a memory cache.
 */

const memoryCache = new Map<string, string>();

export function isNativeSecureStoreAvailable(): boolean {
  if (typeof window === 'undefined') return false;
  const w = window as unknown as {
    __TAURI_INTERNALS__?: unknown;
    __TAURI_WEB_SHIM__?: unknown;
  };
  return Boolean(w.__TAURI_INTERNALS__) && !w.__TAURI_WEB_SHIM__;
}

function readLocalStorage(key: string): string | null {
  if (typeof window === 'undefined') return null;
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}

function writeLocalStorage(key: string, value: string): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(key, value);
  } catch {
    // Ignore QuotaExceededError; the memory cache still keeps the value.
  }
}

function removeLocalStorage(key: string): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.removeItem(key);
  } catch {
    // Ignore storage errors.
  }
}

/** Synchronous view of what is currently cached (memory first, then localStorage). */
export function peekSecureItem(key: string): string | null {
  const cached = memoryCache.get(key);
  if (cached !== undefined) return cached;
  return readLocalStorage(key);
}

/**
 * Reads a credential. When running on desktop this hits the DPAPI-encrypted
 * store and transparently migrates any legacy plaintext `localStorage` value.
 */
export async function secureGetItem(key: string): Promise<string | null> {
  if (!isNativeSecureStoreAvailable()) {
    const cached = memoryCache.get(key);
    if (cached !== undefined) return cached;
    const legacy = readLocalStorage(key);
    if (legacy !== null) memoryCache.set(key, legacy);
    return legacy;
  }

  try {
    const stored = await invoke<string | null>('secure_store_get', { key });
    if (typeof stored === 'string') {
      memoryCache.set(key, stored);
      return stored;
    }
    const legacy = readLocalStorage(key);
    if (legacy !== null) {
      memoryCache.set(key, legacy);
      try {
        await invoke('secure_store_set', { key, value: legacy });
        removeLocalStorage(key);
      } catch {
        // Keep the legacy plaintext copy if encryption failed.
      }
      return legacy;
    }
    return null;
  } catch {
    const fallback = memoryCache.get(key);
    if (fallback !== undefined) return fallback;
    return readLocalStorage(key);
  }
}

/** Persists a credential encrypted on desktop, in `localStorage` on the web build. */
export async function secureSetItem(key: string, value: string): Promise<void> {
  memoryCache.set(key, value);

  if (!isNativeSecureStoreAvailable()) {
    writeLocalStorage(key, value);
    return;
  }

  try {
    await invoke('secure_store_set', { key, value });
    removeLocalStorage(key);
  } catch {
    // Fail closed on desktop: never downgrade a credential to plaintext. The
    // memory cache keeps the current session working; the next successful write
    // (or a restart) retries the encrypted store.
    removeLocalStorage(key);
  }
}

/** Removes a credential from every backend it could live in. */
export async function secureRemoveItem(key: string): Promise<void> {
  memoryCache.delete(key);
  removeLocalStorage(key);

  if (!isNativeSecureStoreAvailable()) return;

  try {
    await invoke('secure_store_remove', { key });
  } catch {
    // Nothing else to clean up.
  }
}

export const secureCredentialStoreTestUtils = {
  resetCache(): void {
    memoryCache.clear();
  },
};
