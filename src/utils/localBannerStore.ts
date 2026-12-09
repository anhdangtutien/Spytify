// IndexedDB store for full native-resolution local profile banners.
// Keeps full pixel clarity on the user's own device while localStorage + Supabase sync store the compact cloud copy.

const DB_NAME = 'spytify_local_media';
const DB_VERSION = 1;
const STORE_NAME = 'banners';

export interface LocalHdBannerRecord {
  hdDataUrl: string;
  cloudSignature: string;
  updatedAt: number;
}

function openBannerDb(): Promise<IDBDatabase | null> {
  if (typeof indexedDB === 'undefined') return Promise.resolve(null);
  return new Promise((resolve) => {
    try {
      const req = indexedDB.open(DB_NAME, DB_VERSION);
      req.onupgradeneeded = () => {
        const db = req.result;
        if (!db.objectStoreNames.contains(STORE_NAME)) {
          db.createObjectStore(STORE_NAME);
        }
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => resolve(null);
      req.onblocked = () => resolve(null);
    } catch {
      resolve(null);
    }
  });
}

export async function saveLocalHdBanner(
  userId: string,
  hdDataUrl: string | null,
  cloudSignature?: string | null
): Promise<void> {
  if (!userId) return;
  const db = await openBannerDb();
  if (!db) return;

  await new Promise<void>((resolve) => {
    try {
      const tx = db.transaction(STORE_NAME, 'readwrite');
      const store = tx.objectStore(STORE_NAME);
      if (!hdDataUrl) {
        store.delete(userId);
      } else {
        const record: LocalHdBannerRecord = {
          hdDataUrl,
          cloudSignature: cloudSignature || hdDataUrl,
          updatedAt: Date.now(),
        };
        store.put(record, userId);
      }
      tx.oncomplete = () => resolve();
      tx.onerror = () => resolve();
      tx.onabort = () => resolve();
    } catch {
      resolve();
    } finally {
      try {
        db.close();
      } catch {}
    }
  });
}

export async function loadLocalHdBannerRecord(userId: string): Promise<LocalHdBannerRecord | null> {
  if (!userId) return null;
  const db = await openBannerDb();
  if (!db) return null;

  return new Promise<LocalHdBannerRecord | null>((resolve) => {
    try {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const store = tx.objectStore(STORE_NAME);
      const req = store.get(userId);
      req.onsuccess = () => {
        const val = req.result as LocalHdBannerRecord | undefined;
        resolve(val && typeof val.hdDataUrl === 'string' ? val : null);
      };
      req.onerror = () => resolve(null);
      tx.onabort = () => resolve(null);
    } catch {
      resolve(null);
    } finally {
      try {
        db.close();
      } catch {}
    }
  });
}

/**
 * Pure check deciding whether to upgrade the current displayed banner with the locally cached full-res HD copy.
 * Returns false if the user cleared their banner or synced a newer banner from another device.
 */
export function shouldUseLocalHdBanner(
  currentBanner: string | null | undefined,
  record: LocalHdBannerRecord | null
): boolean {
  if (!currentBanner || !record?.hdDataUrl) return false;
  return currentBanner === record.cloudSignature;
}
