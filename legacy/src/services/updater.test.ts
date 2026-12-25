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
  UPDATE_NOTIFY_ON_STARTUP_KEY,
  buildRepairUpdateInfo,
  checkStartupUpdatePolicy,
  clearSessionDismissedUpdates,
  compareSemver,
  dismissUpdate,
  dismissUpdateForSession,
  evaluateUpdatePolicy,
  fetchLatestReleaseForRepair,
  isStartupUpdateNotifyEnabled,
  resolveDirectInstallerUrl,
  setStartupUpdateNotifyEnabled,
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
    clearSessionDismissedUpdates();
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

  it('never triggers downgrade or mandatory lock when client version is newer than remote config hotfix', async () => {
    const cfg = {
      version: '1.2.7',
      minSupportedVersion: '1.0.0',
      patchId: 'patch_1796672666199',
      isHotfix: true,
      forceUpdate: true,
      updatedAt: '2026-12-08T12:00:00.000Z',
    };

    expect(evaluateUpdatePolicy(cfg, null, { force: false, currentVersion: '1.2.8' })).toBeNull();

    fetchLatestRemoteConfigMock.mockResolvedValue(cfg);
    invokeMock.mockResolvedValue({
      has_update: false,
      current_version: `v${CURRENT_VERSION}`,
      latest_version: 'v1.2.7',
      release_name: 'Spytify v1.2.7',
      published_at: '2026-12-07T19:44:27Z',
      release_notes: '',
      download_url: '',
      release_url: 'https://github.com/anhdangtutien/Spytify/releases',
    });

    const result = await checkStartupUpdatePolicy(false);
    expect(result).toBeNull();
  });

  it('suppresses a same-version mandatory hotfix on a brand-new fresh install of that version', () => {
    const pastIso = new Date(Date.now() - 10 * 60 * 1000).toISOString();
    const cfg = {
      version: CURRENT_VERSION,
      minSupportedVersion: '1.0.0',
      patchId: `patch_${Date.now() - 10 * 60 * 1000}`,
      isHotfix: true,
      forceUpdate: true,
      updatedAt: pastIso,
    };

    const result = evaluateUpdatePolicy(cfg, null, {
      force: false,
      currentVersion: CURRENT_VERSION,
      buildDate: new Date(Date.now() - 2 * 60 * 60 * 1000).toISOString(),
    });
    expect(result).toBeNull();
    expect(localStorage.getItem('spytify_applied_patch_id')).toBe(cfg.patchId);
  });

  it('prompts mandatory same-version hotfix only for existing older installs when a newer GitHub rebuild exists', () => {
    const now = Date.now();
    const buildDate = new Date(now - 3 * 60 * 60 * 1000).toISOString();
    const installedAt = String(now - 2 * 60 * 60 * 1000);
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', {
      [`spytify_installed_at_${CURRENT_VERSION}`]: installedAt,
    });

    const cfg = {
      version: CURRENT_VERSION,
      minSupportedVersion: '1.0.0',
      patchId: `patch_${now}`,
      isHotfix: true,
      forceUpdate: true,
      updatedAt: new Date(now).toISOString(),
    };
    const ghInfo = {
      version: `v${CURRENT_VERSION}`,
      name: `Spytify v${CURRENT_VERSION}`,
      publishedAt: new Date(now).toISOString(),
      notes: 'Rebuild',
      downloadUrl: `https://github.com/anhdangtutien/Spytify/releases/download/v${CURRENT_VERSION}/Spytify_${CURRENT_VERSION}_x64-setup.exe`,
      releaseUrl: 'https://github.com/anhdangtutien/Spytify/releases',
    };

    const result = evaluateUpdatePolicy(cfg, ghInfo, {
      force: false,
      currentVersion: CURRENT_VERSION,
      buildDate,
    });
    expect(result).not.toBeNull();
    expect(result?.hasUpdate).toBe(true);
    expect(result?.isMandatory).toBe(true);
    expect(result?.info.isHotfix).toBe(true);
  });

  it('prompts mandatory update when an older client version sees a newer release with forceUpdate', () => {
    const cfg = {
      version: '1.2.8',
      minSupportedVersion: '1.0.0',
      isHotfix: false,
      forceUpdate: true,
      updatedAt: '2026-12-08T12:00:00.000Z',
    };

    const result = evaluateUpdatePolicy(cfg, null, {
      force: false,
      currentVersion: '1.2.7',
    });
    expect(result).not.toBeNull();
    expect(result?.hasUpdate).toBe(true);
    expect(result?.isMandatory).toBe(true);
    expect(result?.info.version).toBe('v1.2.8');
  });

  it('defaults startup update notifications to enabled and persists user toggle changes', () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)');
    expect(isStartupUpdateNotifyEnabled()).toBe(true);

    setStartupUpdateNotifyEnabled(false);
    expect((globalThis as any).localStorage.getItem(UPDATE_NOTIFY_ON_STARTUP_KEY)).toBe('false');
    expect(isStartupUpdateNotifyEnabled()).toBe(false);

    setStartupUpdateNotifyEnabled(true);
    expect((globalThis as any).localStorage.getItem(UPDATE_NOTIFY_ON_STARTUP_KEY)).toBe('true');
    expect(isStartupUpdateNotifyEnabled()).toBe(true);
  });

  it('allows skipping an optional update for current session while prompting again on next startup', () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)');
    const cfg = {
      version: '1.4.4',
      minSupportedVersion: '1.4.0',
      forceUpdate: false,
      releaseNotes: 'Optional update',
    };

    const initial = evaluateUpdatePolicy(cfg, null, { force: false, currentVersion: '1.4.3' });
    expect(initial?.hasUpdate).toBe(true);
    expect(initial?.isMandatory).toBe(false);

    // Clicking "Bỏ qua lần này" hides popup for current session without writing permanent skip to localStorage
    dismissUpdateForSession(initial!.info);
    expect(localStorage.getItem('spytify_dismissed_update_version')).toBeNull();
    expect(evaluateUpdatePolicy(cfg, null, { force: false, currentVersion: '1.4.3' })).toBeNull();

    // Next app launch clears in-memory session skips -> reminds again if toggle is ON
    clearSessionDismissedUpdates();
    const nextStartup = evaluateUpdatePolicy(cfg, null, { force: false, currentVersion: '1.4.3' });
    expect(nextStartup?.hasUpdate).toBe(true);
    expect(nextStartup?.isMandatory).toBe(false);

    // Re-enabling startup notifications also clears any permanently dismissed version preference
    dismissUpdate(nextStartup!.info);
    expect(evaluateUpdatePolicy(cfg, null, { force: false, currentVersion: '1.4.3' })).toBeNull();
    setStartupUpdateNotifyEnabled(true);
    expect(localStorage.getItem('spytify_dismissed_update_version')).toBeNull();
    expect(evaluateUpdatePolicy(cfg, null, { force: false, currentVersion: '1.4.3' })?.hasUpdate).toBe(true);
  });

  it('builds repair payload even on same version and preserves GitHub release metadata', async () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)');
    fetchLatestRemoteConfigMock.mockResolvedValue({
      version: CURRENT_VERSION,
      patchId: 'patch_hotfix_136',
      isHotfix: true,
      updatedAt: '2026-12-09T10:00:00Z',
    });
    invokeMock.mockResolvedValue({
      has_update: false,
      current_version: `v${CURRENT_VERSION}`,
      latest_version: `v${CURRENT_VERSION}`,
      release_name: `Spytify v${CURRENT_VERSION}`,
      published_at: '2026-12-09T11:30:00Z',
      release_notes: 'Silent hotfix patch notes',
      download_url: `https://github.com/anhdangtutien/Spytify/releases/download/v${CURRENT_VERSION}/Spytify_${CURRENT_VERSION}_x64-setup.exe`,
      release_url: `https://github.com/anhdangtutien/Spytify/releases/tag/v${CURRENT_VERSION}`,
    });

    const repairInfo = await fetchLatestReleaseForRepair();
    expect(repairInfo.isRepair).toBe(true);
    expect(repairInfo.isHotfix).toBe(false);
    expect(repairInfo.version).toBe(`v${CURRENT_VERSION}`);
    expect(repairInfo.publishedAt).toBe('2026-12-09T11:30:00Z');
    expect(repairInfo.notes).toBe('Silent hotfix patch notes');
    expect(repairInfo.downloadUrl).toBe(
      `https://github.com/anhdangtutien/Spytify/releases/download/v${CURRENT_VERSION}/Spytify_${CURRENT_VERSION}_x64-setup.exe`
    );
  });

  it('picks the highest SemVer and falls back cleanly if remote config & GitHub API fail during repair', async () => {
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)');
    const higher = buildRepairUpdateInfo(
      { version: '1.3.5' },
      {
        version: 'v9.9.9',
        name: 'Spytify v9.9.9',
        publishedAt: '2026-12-09T12:00:00Z',
        notes: 'Major release',
        downloadUrl: 'https://github.com/anhdangtutien/Spytify/releases/download/v9.9.9/Spytify_9.9.9_x64-setup.exe',
        releaseUrl: 'https://github.com/anhdangtutien/Spytify/releases/tag/v9.9.9',
      },
      '1.3.5'
    );
    expect(higher.isRepair).toBe(true);
    expect(higher.version).toBe('v9.9.9');
    expect(higher.downloadUrl).toContain('Spytify_9.9.9_x64-setup.exe');

    fetchLatestRemoteConfigMock.mockRejectedValue(new Error('network error'));
    getLatestRemoteConfigMock.mockReturnValue(null);
    invokeMock.mockRejectedValue(new Error('tauri offline'));
    vi.stubGlobal('fetch', vi.fn().mockRejectedValue(new Error('fetch offline')));

    const fallback = await fetchLatestReleaseForRepair();
    expect(fallback.isRepair).toBe(true);
    expect(fallback.version).toBe(`v${CURRENT_VERSION}`);
    expect(fallback.downloadUrl).toBe(
      `https://github.com/anhdangtutien/Spytify/releases/download/v${CURRENT_VERSION}/Spytify_${CURRENT_VERSION}_x64-setup.exe`
    );
  });

  it('ignores same-version hotfixes without a verified newer GitHub rebuild or within the same build window', () => {
    const now = Date.now();
    const buildDate = new Date(now - 3 * 60 * 60 * 1000).toISOString();
    const installedAt = String(now - 2 * 60 * 60 * 1000);
    setupBrowserGlobals('Win32', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', {
      [`spytify_installed_at_${CURRENT_VERSION}`]: installedAt,
    });

    const cfg = {
      version: CURRENT_VERSION,
      minSupportedVersion: '1.4.0',
      patchId: `patch_${now}`,
      isHotfix: true,
      forceUpdate: false,
      updatedAt: new Date(now).toISOString(),
    };

    // 1. Remote Config alone (ghInfo = null, e.g. real-time Dashboard save) must NOT loop
    expect(evaluateUpdatePolicy(cfg, null, { force: false, currentVersion: CURRENT_VERSION, buildDate })).toBeNull();

    // 2. GitHub Release still serving the same binary build window (<= buildDate + 20m) must NOT loop and marks patchId applied
    const sameBuildGhInfo = {
      version: `v${CURRENT_VERSION}`,
      name: `Spytify v${CURRENT_VERSION}`,
      publishedAt: new Date(Date.parse(buildDate) + 5 * 60 * 1000).toISOString(),
      notes: 'Same build',
      downloadUrl: `https://github.com/anhdangtutien/Spytify/releases/download/v${CURRENT_VERSION}/Spytify_${CURRENT_VERSION}_x64-setup.exe`,
      releaseUrl: 'https://github.com/anhdangtutien/Spytify/releases',
    };
    expect(evaluateUpdatePolicy(cfg, sameBuildGhInfo, { force: false, currentVersion: CURRENT_VERSION, buildDate })).toBeNull();
    expect(localStorage.getItem('spytify_applied_patch_id')).toBe(cfg.patchId);
  });
});
