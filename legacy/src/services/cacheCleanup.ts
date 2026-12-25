import { invoke } from '@tauri-apps/api/core';

export interface ClearCacheSummary {
  clearedStorageKeys: number;
  clearedCacheBuckets: number;
  clearedDesktopItems: number;
}

const TRANSIENT_LOCAL_CACHE_KEYS = new Set([
  'spytify_avatar_cache',
  'spytify_last_playback_sync',
]);

/**
 * Determine whether a localStorage or sessionStorage key is a transient cache entry
 * safe to clear without touching user accounts, albums, favorites, settings, or auth guards.
 */
export function isTransientCacheKey(key: string, storageArea: 'local' | 'session'): boolean {
  if (!key) return false;
  if (storageArea === 'local') {
    if (TRANSIENT_LOCAL_CACHE_KEYS.has(key)) return true;
    return (
      /^spytify_.*_cache$/i.test(key) ||
      /^spytify_(search|trending|lyrics_cache|cover_cache)_/i.test(key)
    );
  }
  return (
    key.startsWith('spytify_7c_') ||
    key.startsWith('spytify_unblocked_') ||
    key.startsWith('spytify_last_community_')
  );
}

function pruneTransientStorage(storage: Storage | undefined, area: 'local' | 'session'): number {
  if (!storage || typeof storage.length !== 'number' || typeof storage.key !== 'function') {
    return 0;
  }
  const keysToRemove: string[] = [];
  try {
    for (let i = 0; i < storage.length; i += 1) {
      const k = storage.key(i);
      if (k && isTransientCacheKey(k, area)) {
        keysToRemove.push(k);
      }
    }
    for (const key of keysToRemove) {
      storage.removeItem(key);
    }
  } catch {
    return keysToRemove.length;
  }
  return keysToRemove.length;
}

/**
 * Clear transient app/browser/desktop caches while preserving accounts, albums, settings, and offline downloads.
 */
export async function clearAppCache(): Promise<ClearCacheSummary> {
  const g = globalThis as unknown as {
    localStorage?: Storage;
    sessionStorage?: Storage;
    caches?: CacheStorage;
    __TAURI_WEB_SHIM__?: unknown;
  };

  const clearedStorageKeys =
    pruneTransientStorage(g.localStorage, 'local') +
    pruneTransientStorage(g.sessionStorage, 'session');

  let clearedCacheBuckets = 0;
  if (typeof g.caches !== 'undefined' && typeof g.caches.keys === 'function') {
    try {
      const bucketNames = await g.caches.keys();
      for (const name of bucketNames) {
        try {
          if (await g.caches.delete(name)) {
            clearedCacheBuckets += 1;
          }
        } catch {}
      }
    } catch {}
  }

  let clearedDesktopItems = 0;
  const isNativeDesktop =
    typeof window !== 'undefined' && !Boolean((window as any).__TAURI_WEB_SHIM__);
  if (isNativeDesktop) {
    try {
      const count = await invoke<number>('clear_app_cache');
      if (typeof count === 'number' && Number.isFinite(count)) {
        clearedDesktopItems = Math.max(0, count);
      }
    } catch {
      clearedDesktopItems = 0;
    }
  }

  return {
    clearedStorageKeys,
    clearedCacheBuckets,
    clearedDesktopItems,
  };
}
