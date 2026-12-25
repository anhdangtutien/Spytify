// Thin, crash-safe localStorage façade for Spy Jam.
// Centralising access keeps CommunityView free of hundreds of inline
// try/catch blocks and makes it trivial to swap the backing store later
// (e.g. IndexedDB or a Rust-side cache).

export const storageGet = (key: string): string | null => {
  try {
    return typeof localStorage === 'undefined' ? null : localStorage.getItem(key);
  } catch {
    return null;
  }
};

export const storageSet = (key: string, value: string): void => {
  try {
    if (typeof localStorage !== 'undefined') localStorage.setItem(key, value);
  } catch {}
};

export const storageRemove = (key: string): void => {
  try {
    if (typeof localStorage !== 'undefined') localStorage.removeItem(key);
  } catch {}
};

export const storageGetJSON = <T>(key: string, fallback: T): T => {
  const raw = storageGet(key);
  if (!raw) return fallback;
  try {
    return JSON.parse(raw) as T;
  } catch {
    return fallback;
  }
};

export const storageSetJSON = (key: string, value: unknown): void => {
  try {
    storageSet(key, JSON.stringify(value));
  } catch {}
};

export const storageGetNumber = (key: string, fallback = 0): number => {
  const n = Number(storageGet(key));
  return Number.isFinite(n) && n !== 0 ? n : fallback;
};