import { beforeEach, describe, expect, it, vi } from 'vitest';
import { clearAppCache, isTransientCacheKey } from './cacheCleanup';

function createMemoryStorage() {
  const map = new Map<string, string>();
  return {
    get length() {
      return map.size;
    },
    key: (index: number) => Array.from(map.keys())[index] ?? null,
    getItem: (k: string) => map.get(k) ?? null,
    setItem: (k: string, v: string) => {
      map.set(k, v);
    },
    removeItem: (k: string) => {
      map.delete(k);
    },
    clear: () => map.clear(),
  };
}

describe('cacheCleanup service', () => {
  beforeEach(() => {
    (globalThis as any).localStorage = createMemoryStorage();
    (globalThis as any).sessionStorage = createMemoryStorage();
    delete (globalThis as any).caches;
  });

  it('identifies only transient cache keys and preserves user data and auth guards', () => {
    expect(isTransientCacheKey('spytify_avatar_cache', 'local')).toBe(true);
    expect(isTransientCacheKey('spytify_last_playback_sync', 'local')).toBe(true);
    expect(isTransientCacheKey('spytify_tracks_cache', 'local')).toBe(true);
    expect(isTransientCacheKey('spytify_search_history_tmp', 'local')).toBe(true);
    expect(isTransientCacheKey('spytify_cover_cache_123', 'local')).toBe(true);

    expect(isTransientCacheKey('spytify_saved_account_profiles', 'local')).toBe(false);
    expect(isTransientCacheKey('spytify_user_albums_usr1', 'local')).toBe(false);
    expect(isTransientCacheKey('soundify_favorites', 'local')).toBe(false);
    expect(isTransientCacheKey('spytify_theme_mode', 'local')).toBe(false);
    expect(isTransientCacheKey('spytify_language', 'local')).toBe(false);
    expect(isTransientCacheKey('spytify_read_state_usr1', 'local')).toBe(false);

    expect(isTransientCacheKey('spytify_7c_abc', 'session')).toBe(true);
    expect(isTransientCacheKey('spytify_unblocked_xyz', 'session')).toBe(true);
    expect(isTransientCacheKey('spytify_last_community_server', 'session')).toBe(true);

    expect(isTransientCacheKey('spytify_web_oauth_pending', 'session')).toBe(false);
    expect(isTransientCacheKey('spytify_password_reset_otp_active', 'session')).toBe(false);
  });

  it('clears transient storage keys and browser CacheStorage buckets while leaving protected user keys intact', async () => {
    const ls = (globalThis as any).localStorage as Storage;
    const ss = (globalThis as any).sessionStorage as Storage;

    ls.setItem('spytify_avatar_cache', '{}');
    ls.setItem('spytify_last_playback_sync', '{}');
    ls.setItem('spytify_search_recent', '[]');
    ls.setItem('spytify_saved_account_profiles', '[{"id":"u1"}]');
    ls.setItem('spytify_user_albums_u1', '[{"id":"a1"}]');
    ls.setItem('soundify_favorites', '["t1"]');
    ls.setItem('spytify_theme_mode', 'light');

    ss.setItem('spytify_7c_track1', 'vid1');
    ss.setItem('spytify_unblocked_track2', 'vid2');
    ss.setItem('spytify_web_oauth_pending', '1');
    ss.setItem('spytify_password_reset_otp_active', '1');

    const bucketMap = new Map<string, boolean>([
      ['spytify-images-v1', true],
      ['spytify-api-v1', true],
    ]);
    (globalThis as any).caches = {
      keys: vi.fn(async () => Array.from(bucketMap.keys())),
      delete: vi.fn(async (name: string) => bucketMap.delete(name)),
    };

    const summary = await clearAppCache();

    expect(summary.clearedStorageKeys).toBe(5);
    expect(summary.clearedCacheBuckets).toBe(2);
    expect(summary.clearedDesktopItems).toBe(0);

    expect(ls.getItem('spytify_avatar_cache')).toBeNull();
    expect(ls.getItem('spytify_last_playback_sync')).toBeNull();
    expect(ls.getItem('spytify_search_recent')).toBeNull();

    expect(ls.getItem('spytify_saved_account_profiles')).toBe('[{"id":"u1"}]');
    expect(ls.getItem('spytify_user_albums_u1')).toBe('[{"id":"a1"}]');
    expect(ls.getItem('soundify_favorites')).toBe('["t1"]');
    expect(ls.getItem('spytify_theme_mode')).toBe('light');

    expect(ss.getItem('spytify_7c_track1')).toBeNull();
    expect(ss.getItem('spytify_unblocked_track2')).toBeNull();
    expect(ss.getItem('spytify_web_oauth_pending')).toBe('1');
    expect(ss.getItem('spytify_password_reset_otp_active')).toBe('1');
  });
});
