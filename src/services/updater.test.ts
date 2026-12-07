import { beforeEach, describe, expect, it, vi } from 'vitest';

const { invokeMock, fetchLatestRemoteConfigMock, getLatestRemoteConfigMock } = vi.hoisted(() => ({
  invokeMock: vi.fn(),
  fetchLatestRemoteConfigMock: vi.fn(),
  getLatestRemoteConfigMock: vi.fn(),
}));

vi.mock('@tauri-apps/api/core', () => ({
  invoke: invokeMock,
}));

vi.mock('./remoteConfigListener', () => ({
  fetchLatestRemoteConfig: fetchLatestRemoteConfigMock,
  getLatestRemoteConfig: getLatestRemoteConfigMock,
}));

import {
  CURRENT_VERSION,
  checkStartupUpdatePolicy,
  compareSemver,
  resolveDirectInstallerUrl,
} from './updater';

function setupBrowserGlobals(platform: string, userAgent: string, storageSeed: Record<string, string> = {}) {
  const store = new Map<string, string>(Object.entries(storageSeed));
  const localStorageMock = {
    getItem: (k: string) => (store.has(k) ? store.get(k)! : null),
    setItem: (k: string, v: string) => {
      store.set(k, String(v));
    },
    removeItem: (k: string) => {
      store.delete(k);
    },
    clear: () => {
      store.clear();
    },
  };

  vi.stubGlobal('navigator', { platform, userAgent });
  vi.stubGlobal('localStorage', localStorageMock);
  vi.stubGlobal('window', {
    __TAURI_INTERNALS__: {},
  });
}

describe('updater logic', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)');
  });

  it('compares semver strings accurately including v-prefixes and differing lengths', () => {
    expect(compareSemver('v1.2.7', '1.2.6')).toBe(1);
    expect(compareSemver('1.2.6', 'v1.2.6')).toBe(0);
    expect(compareSemver('1.2.5', '1.2.6')).toBe(-1);
    expect(compareSemver('1.3', '1.2.9')).toBe(1);
    expect(compareSemver('2.0.0', '1.99.99')).toBe(1);
  });

  it('resolves direct installer URLs per platform and rejects stale versions or HTML pages', () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)');
    expect(
      resolveDirectInstallerUrl(
        'https://github.com/anhdangtutien/Spytify/releases/download/v1.1.8/Spytify_1.1.8_x64-setup.exe',
        '1.2.6'
      )
    ).toBe('https://github.com/anhdangtutien/Spytify/releases/download/v1.2.6/Spytify_1.2.6_x64-setup.exe');
    expect(resolveDirectInstallerUrl('https://github.com/anhdangtutien/Spytify/releases', '1.2.6')).toBe(
      'https://github.com/anhdangtutien/Spytify/releases/download/v1.2.6/Spytify_1.2.6_x64-setup.exe'
    );

    setupBrowserGlobals('MacIntel', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)');
    expect(resolveDirectInstallerUrl('', '1.2.6')).toBe(
      'https://github.com/anhdangtutien/Spytify/releases/download/v1.2.6/Spytify_1.2.6_universal.dmg'
    );
    expect(
      resolveDirectInstallerUrl(
        'https://github.com/anhdangtutien/Spytify/releases/download/v1.2.6/Spytify_1.2.6_x64-setup.exe',
        '1.2.6'
      )
    ).toBe('https://github.com/anhdangtutien/Spytify/releases/download/v1.2.6/Spytify_1.2.6_universal.dmg');
    expect(
      resolveDirectInstallerUrl(
        'https://github.com/anhdangtutien/Spytify/releases/download/v1.2.6/Spytify_1.2.6_universal.dmg',
        '1.2.6'
      )
    ).toBe('https://github.com/anhdangtutien/Spytify/releases/download/v1.2.6/Spytify_1.2.6_universal.dmg');
  });

  it('does NOT let an applied old remote_config patchId suppress a newer GitHub release', async () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', {
      spytify_applied_patch_id: 'patch_old_123',
      spytify_dismissed_patch_id: 'patch_old_123',
    });

    fetchLatestRemoteConfigMock.mockResolvedValue({
      version: '1.2.3',
      patchId: 'patch_old_123',
      isHotfix: true,
      forceUpdate: true,
      downloadUrl: 'https://github.com/anhdangtutien/Spytify/releases/download/v1.1.8/Spytify_1.1.8_x64-setup.exe',
    });

    invokeMock.mockResolvedValue({
      has_update: true,
      current_version: `v${CURRENT_VERSION}`,
      latest_version: 'v9.9.9',
      release_name: 'Spytify v9.9.9',
      published_at: '2026-12-08T00:00:00Z',
      release_notes: 'New update',
      download_url: 'https://github.com/anhdangtutien/Spytify/releases/download/v9.9.9/Spytify_9.9.9_x64-setup.exe',
      release_url: 'https://github.com/anhdangtutien/Spytify/releases/tag/v9.9.9',
    });

    const result = await checkStartupUpdatePolicy(false);
    expect(result).not.toBeNull();
    expect(result?.hasUpdate).toBe(true);
    expect(result?.info.version).toBe('v9.9.9');
    expect(result?.info.patchId).toBeUndefined();
    expect(result?.info.downloadUrl).toContain('v9.9.9');
  });

  it('suppresses a same-version hotfix when its patchId was already applied or dismissed', async () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', {
      spytify_applied_patch_id: 'patch_cur_same',
    });

    fetchLatestRemoteConfigMock.mockResolvedValue({
      version: CURRENT_VERSION,
      patchId: 'patch_cur_same',
      isHotfix: true,
      forceUpdate: false,
    });
    invokeMock.mockResolvedValue({
      has_update: false,
      current_version: `v${CURRENT_VERSION}`,
      latest_version: `v${CURRENT_VERSION}`,
      release_name: `Spytify v${CURRENT_VERSION}`,
      published_at: '2026-12-07T00:00:00Z',
      release_notes: '',
      download_url: '',
      release_url: 'https://github.com/anhdangtutien/Spytify/releases',
    });

    const result = await checkStartupUpdatePolicy(false);
    expect(result).toBeNull();
  });

  it('suppresses startup popup if the target version was dismissed regardless of v-prefix', async () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', {
      spytify_dismissed_update_version: '9.9.9',
    });

    fetchLatestRemoteConfigMock.mockResolvedValue(null);
    getLatestRemoteConfigMock.mockReturnValue(null);
    invokeMock.mockResolvedValue({
      has_update: true,
      current_version: `v${CURRENT_VERSION}`,
      latest_version: 'v9.9.9',
      release_name: 'Spytify v9.9.9',
      published_at: '2026-12-08T00:00:00Z',
      release_notes: 'Notes',
      download_url: 'https://github.com/anhdangtutien/Spytify/releases/download/v9.9.9/Spytify_9.9.9_x64-setup.exe',
      release_url: 'https://github.com/anhdangtutien/Spytify/releases/tag/v9.9.9',
    });

    const result = await checkStartupUpdatePolicy(false);
    expect(result).toBeNull();
  });
});
