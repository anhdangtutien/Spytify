import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('@tauri-apps/api/core', () => ({ invoke: vi.fn() }));

import { invoke } from '@tauri-apps/api/core';
import { secureCredentialStoreTestUtils } from '../utils/secureCredentialStore';
import {
  forgetQuickLoginPassword,
  loadQuickLoginProfiles,
  QUICK_LOGIN_STORAGE_KEY,
  readQuickLoginProfilesSync,
  removeQuickLoginProfile,
  saveQuickLoginProfiles,
  updateQuickLoginPassword,
  type QuickLoginProfile,
} from './quickLoginVault';

const invokeMock = vi.mocked(invoke);

// Must stay in sync with the private key in quickLoginVault.ts.
const VAULT_KEY = 'spytify_quick_login_profiles_v1';

const ALICE: QuickLoginProfile = {
  id: 'usr_alice',
  username: 'alice',
  displayName: 'Alice',
  email: 'alice@example.com',
  avatar: null,
  lastLogin: 1700000000000,
  savedPassword: 's3cret-alice',
};

function createMemoryStorage() {
  const map = new Map<string, string>();
  return {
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

let storage: ReturnType<typeof createMemoryStorage>;
let secureStore: Map<string, string>;

function installWindow(extra: Record<string, unknown> = {}) {
  (globalThis as any).window = { localStorage: storage, ...extra };
}

/** Browser build: no Tauri internals, credential store falls back to localStorage. */
function disableNativeStore() {
  installWindow();
}

/** Desktop build: in-memory stand-in for the Rust DPAPI store. */
function enableNativeStore() {
  secureStore = new Map();
  installWindow({ __TAURI_INTERNALS__: { invoke: invokeMock } });
  invokeMock.mockImplementation(async (cmd: string, args?: any) => {
    const { key, value } = (args ?? {}) as { key?: string; value?: string };
    switch (cmd) {
      case 'secure_store_get':
        return key ? secureStore.get(key) ?? null : null;
      case 'secure_store_set':
        if (key && typeof value === 'string') secureStore.set(key, value);
        return null;
      case 'secure_store_remove':
        if (key) secureStore.delete(key);
        return null;
      default:
        return null;
    }
  });
}

describe('quickLoginVault', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    secureCredentialStoreTestUtils.resetCache();
    storage = createMemoryStorage();
    secureStore = new Map();
  });

  afterEach(() => {
    delete (globalThis as any).window;
  });

  it('round-trips the full list through localStorage on the web build', async () => {
    disableNativeStore();

    await saveQuickLoginProfiles([ALICE]);

    expect(JSON.parse(storage.getItem(QUICK_LOGIN_STORAGE_KEY) || '[]')).toEqual([ALICE]);
    await expect(loadQuickLoginProfiles()).resolves.toEqual([ALICE]);
    expect(readQuickLoginProfilesSync()).toEqual([ALICE]);
    expect(invokeMock).not.toHaveBeenCalled();
  });

  it('encrypts the full list on desktop and leaves no password in the localStorage mirror', async () => {
    enableNativeStore();

    await saveQuickLoginProfiles([ALICE]);

    expect(invokeMock).toHaveBeenCalledWith('secure_store_set', {
      key: VAULT_KEY,
      value: JSON.stringify([ALICE]),
    });
    expect(JSON.parse(secureStore.get(VAULT_KEY) || '[]')).toEqual([ALICE]);

    const mirrorRaw = storage.getItem(QUICK_LOGIN_STORAGE_KEY) || '';
    expect(mirrorRaw).not.toContain('s3cret-alice');
    const { savedPassword: _omitted, ...safeAlice } = ALICE;
    expect(JSON.parse(mirrorRaw)).toEqual([safeAlice]);
  });

  it('migrates a legacy plaintext list into the encrypted store on desktop', async () => {
    enableNativeStore();
    storage.setItem(QUICK_LOGIN_STORAGE_KEY, JSON.stringify([ALICE]));

    await expect(loadQuickLoginProfiles()).resolves.toEqual([ALICE]);

    expect(invokeMock).toHaveBeenCalledWith('secure_store_set', {
      key: VAULT_KEY,
      value: JSON.stringify([ALICE]),
    });
    expect(JSON.parse(secureStore.get(VAULT_KEY) || '[]')).toEqual([ALICE]);
    const mirrorRaw = storage.getItem(QUICK_LOGIN_STORAGE_KEY) || '';
    expect(mirrorRaw).not.toContain('s3cret-alice');

    // Subsequent reads come from the encrypted vault.
    await expect(loadQuickLoginProfiles()).resolves.toEqual([ALICE]);
  });

  it('forgets the saved password for a single account without dropping the profile', async () => {
    enableNativeStore();
    const bob: QuickLoginProfile = {
      ...ALICE,
      id: 'usr_bob',
      username: 'bob',
      displayName: 'Bob',
      savedPassword: 'bob-secret',
    };
    await saveQuickLoginProfiles([ALICE, bob]);

    const updated = await forgetQuickLoginPassword('usr_alice');

    expect(updated[0].savedPassword).toBeUndefined();
    expect(updated[1].savedPassword).toBe('bob-secret');
    expect(JSON.parse(secureStore.get(VAULT_KEY) || '[]')[0].savedPassword).toBeUndefined();
    expect(JSON.parse(storage.getItem(QUICK_LOGIN_STORAGE_KEY) || '[]')[0].savedPassword).toBeUndefined();
    await expect(loadQuickLoginProfiles()).resolves.toEqual([updated[0], updated[1]]);
  });

  it('updates the saved password only for accounts that already opted in', async () => {
    enableNativeStore();
    const bob: QuickLoginProfile = {
      ...ALICE,
      id: 'usr_bob',
      username: 'bob',
      displayName: 'Bob',
      savedPassword: undefined,
    };
    await saveQuickLoginProfiles([ALICE, bob]);

    await updateQuickLoginPassword('usr_alice', 'new-secret');
    await updateQuickLoginPassword('usr_bob', 'should-not-stick');

    const loaded = await loadQuickLoginProfiles();
    expect(loaded[0].savedPassword).toBe('new-secret');
    expect(loaded[1].savedPassword).toBeUndefined();
  });

  it('removes an account from the list entirely', async () => {
    enableNativeStore();
    const bob: QuickLoginProfile = { ...ALICE, id: 'usr_bob', username: 'bob', displayName: 'Bob' };
    await saveQuickLoginProfiles([ALICE, bob]);

    await removeQuickLoginProfile('usr_alice');

    await expect(loadQuickLoginProfiles()).resolves.toEqual([bob]);
    const { savedPassword: _removedPassword, ...bobWithoutPassword } = bob;
    expect(JSON.parse(storage.getItem(QUICK_LOGIN_STORAGE_KEY) || '[]')).toEqual([bobWithoutPassword]);
  });

  it('returns [] when the stored JSON is corrupted or not an array', async () => {
    disableNativeStore();
    storage.setItem(QUICK_LOGIN_STORAGE_KEY, '{not-json');

    await expect(loadQuickLoginProfiles()).resolves.toEqual([]);
    expect(readQuickLoginProfilesSync()).toEqual([]);

    storage.setItem(QUICK_LOGIN_STORAGE_KEY, JSON.stringify({ id: 'usr_alice' }));
    await expect(loadQuickLoginProfiles()).resolves.toEqual([]);
    expect(readQuickLoginProfilesSync()).toEqual([]);
  });

  it('reads the password-free mirror synchronously on desktop', () => {
    enableNativeStore();
    storage.setItem(QUICK_LOGIN_STORAGE_KEY, JSON.stringify([ALICE]));

    const [mirrored] = readQuickLoginProfilesSync();

    expect(mirrored.id).toBe(ALICE.id);
    expect(mirrored.username).toBe(ALICE.username);
    expect(mirrored.savedPassword).toBeUndefined();
    expect(invokeMock).not.toHaveBeenCalled();
  });

  it('sanitizes invalid entries and caps the list at 50 profiles', async () => {
    disableNativeStore();
    const many = Array.from({ length: 60 }, (_, index) => ({
      id: `usr_${index}`,
      username: `user_${index}`,
      displayName: `User ${index}`,
      lastLogin: index,
    }));

    await saveQuickLoginProfiles([
      ...many,
      { id: '', username: 'missing-id', displayName: 'Bad', lastLogin: 0 },
      { id: 'usr_no_username', username: '   ', displayName: 'Bad', lastLogin: 0 },
      null,
    ] as any);

    const loaded = await loadQuickLoginProfiles();
    expect(loaded).toHaveLength(50);
    expect(loaded[0].username).toBe('user_0');
    expect(loaded[49].username).toBe('user_49');
  });
});
