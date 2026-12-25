import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('@tauri-apps/api/core', () => ({ invoke: vi.fn() }));

import { invoke } from '@tauri-apps/api/core';
import {
  peekSecureItem,
  secureCredentialStoreTestUtils,
  secureGetItem,
  secureRemoveItem,
  secureSetItem,
} from './secureCredentialStore';

const invokeMock = vi.mocked(invoke);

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

function installWindow(extra: Record<string, unknown> = {}) {
  (globalThis as any).window = { localStorage: storage, ...extra };
}

function enableNativeStore() {
  installWindow({ __TAURI_INTERNALS__: { invoke: invokeMock } });
}

function disableNativeStore() {
  installWindow();
}

describe('secureCredentialStore', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    secureCredentialStoreTestUtils.resetCache();
    storage = createMemoryStorage();
  });

  afterEach(() => {
    delete (globalThis as any).window;
  });

  it('falls back to localStorage when the desktop secure store is unavailable', async () => {
    disableNativeStore();

    await secureSetItem('session', 'plain-value');

    expect(storage.getItem('session')).toBe('plain-value');
    expect(peekSecureItem('session')).toBe('plain-value');
    await expect(secureGetItem('session')).resolves.toBe('plain-value');
    expect(invokeMock).not.toHaveBeenCalled();

    await secureRemoveItem('session');
    expect(storage.getItem('session')).toBeNull();
    await expect(secureGetItem('session')).resolves.toBeNull();
  });

  it('stores values through the encrypted Rust command and drops the plaintext local copy', async () => {
    enableNativeStore();
    storage.setItem('session', 'legacy-plaintext');
    invokeMock.mockResolvedValue(null);

    await secureSetItem('session', 'encrypted-value');

    expect(invokeMock).toHaveBeenCalledWith('secure_store_set', {
      key: 'session',
      value: 'encrypted-value',
    });
    expect(storage.getItem('session')).toBeNull();
    expect(peekSecureItem('session')).toBe('encrypted-value');
  });

  it('reads the encrypted value without touching localStorage', async () => {
    enableNativeStore();
    invokeMock.mockResolvedValue('decrypted-value');

    await expect(secureGetItem('session')).resolves.toBe('decrypted-value');
    expect(invokeMock).toHaveBeenCalledWith('secure_store_get', { key: 'session' });
    expect(storage.getItem('session')).toBeNull();
  });

  it('migrates a legacy plaintext value into the encrypted store', async () => {
    enableNativeStore();
    storage.setItem('session', 'legacy-value');
    invokeMock.mockImplementation(async (cmd: string) => (cmd === 'secure_store_get' ? null : null));

    await expect(secureGetItem('session')).resolves.toBe('legacy-value');

    expect(invokeMock).toHaveBeenCalledWith('secure_store_set', {
      key: 'session',
      value: 'legacy-value',
    });
    expect(storage.getItem('session')).toBeNull();
  });

  it('never downgrades a credential to plaintext when encryption fails', async () => {
    enableNativeStore();
    invokeMock.mockRejectedValue(new Error('dbapi unavailable'));

    await secureSetItem('session', 'value');
    expect(storage.getItem('session')).toBeNull();
    // The in-memory cache keeps the current session usable.
    await expect(secureGetItem('session')).resolves.toBe('value');
  });

  it('removes values from both backends', async () => {
    enableNativeStore();
    storage.setItem('session', 'legacy-value');
    invokeMock.mockResolvedValue(null);

    await secureRemoveItem('session');

    expect(invokeMock).toHaveBeenCalledWith('secure_store_remove', { key: 'session' });
    expect(storage.getItem('session')).toBeNull();
    expect(peekSecureItem('session')).toBeNull();
  });
});
