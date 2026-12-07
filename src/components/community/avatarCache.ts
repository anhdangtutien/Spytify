import {
  ferrumMediaCacheListKind,
  ferrumMediaCachePut,
  isFerrumDesktopRuntime,
} from '../../services/ferrumBridge';

export const AVATAR_PERSISTENT_CACHE = new Map<string, string>();

// Pre-hydrate persistent avatar cache from localStorage for instant first paint (Web PWA & fallback)
if (typeof window !== 'undefined') {
  try {
    const stored = localStorage.getItem('spytify_avatar_cache');
    if (stored) {
      const parsed = JSON.parse(stored);
      Object.entries(parsed).forEach(([k, v]) => {
        if (typeof v === 'string' && v.trim()) {
          AVATAR_PERSISTENT_CACHE.set(k.toLowerCase(), v);
        }
      });
    }
  } catch {}
}

export async function hydrateAvatarCacheFromFerrum(): Promise<void> {
  if (typeof window === 'undefined') return;
  const entries = await ferrumMediaCacheListKind('avatar', 250);
  entries.forEach(([k, v]) => {
    if (k && v && !AVATAR_PERSISTENT_CACHE.has(k.toLowerCase())) {
      AVATAR_PERSISTENT_CACHE.set(k.toLowerCase(), v);
    }
  });
}

if (typeof window !== 'undefined') {
  void hydrateAvatarCacheFromFerrum();
}

export const getCachedAvatar = (key?: string | null): string | null => {
  if (!key) return null;
  return AVATAR_PERSISTENT_CACHE.get(key.toLowerCase()) || null;
};

export const saveAvatarToPersistentCache = (
  key?: string | null,
  avatar?: string | null
): void => {
  if (!key || !avatar || typeof avatar !== 'string' || !avatar.trim()) return;
  const normKey = key.toLowerCase();
  if (AVATAR_PERSISTENT_CACHE.get(normKey) === avatar) return;
  AVATAR_PERSISTENT_CACHE.set(normKey, avatar);
  void ferrumMediaCachePut(normKey, 'avatar', avatar, 250);
  if (isFerrumDesktopRuntime()) return;
  try {
    const obj: Record<string, string> = {};
    let count = 0;
    AVATAR_PERSISTENT_CACHE.forEach((v, k) => {
      if (count++ < 250) obj[k] = v;
    });
    localStorage.setItem('spytify_avatar_cache', JSON.stringify(obj));
  } catch {}
};
