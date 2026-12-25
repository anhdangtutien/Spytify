import { invoke } from '@tauri-apps/api/core';
import {
  fetchLatestRemoteConfig,
  getLatestRemoteConfig,
  type RemoteConfigPayload,
} from './remoteConfigListener';

declare const __SPYTIFY_BUILD_DATE__: string | undefined;

export interface UpdateInfo {
  version: string;
  name: string;
  publishedAt: string;
  notes: string;
  downloadUrl: string;
  releaseUrl: string;
  patchId?: string;
  isHotfix?: boolean;
  isRepair?: boolean;
}

export interface UpdatePolicyResult {
  hasUpdate: boolean;
  isMandatory: boolean;
  info: UpdateInfo;
  source: 'remote_config' | 'github';
}

// Baseline build timestamp for the current installed client
export const CURRENT_BUILD_DATE =
  typeof __SPYTIFY_BUILD_DATE__ !== 'undefined' && typeof __SPYTIFY_BUILD_DATE__ === 'string' && __SPYTIFY_BUILD_DATE__
    ? __SPYTIFY_BUILD_DATE__
    : '2026-12-11T01:30:00Z';
export const CURRENT_VERSION = '1.5.9';

function isMacOSPlatform(): boolean {
  if (typeof navigator === 'undefined') return false;
  const ua = `${navigator.userAgent || ''} ${navigator.platform || ''}`.toLowerCase();
  return ua.includes('mac') && !ua.includes('iphone') && !ua.includes('ipad');
}

export function isTrustedReleaseDownloadUrl(rawUrl?: string): boolean {
  if (!rawUrl || typeof rawUrl !== 'string') return false;
  const trimmed = rawUrl.trim();
  if (!trimmed || trimmed.includes('..') || trimmed.includes('\\') || /\s/.test(trimmed)) {
    return false;
  }
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol !== 'https:' || parsed.hostname.toLowerCase() !== 'github.com') {
      return false;
    }
    if (!parsed.pathname.startsWith('/anhdangtutien/Spytify/releases/download/')) {
      return false;
    }
    const lowerPath = parsed.pathname.toLowerCase();
    return lowerPath.endsWith('.exe') || lowerPath.endsWith('.msi') || lowerPath.endsWith('.dmg');
  } catch {
    return false;
  }
}

export function resolveDirectInstallerUrl(rawUrl: string | undefined, version: string): string {
  const cleanVer = (version || CURRENT_VERSION).replace(/^v/, '').trim();
  const isMac = isMacOSPlatform();
  const fallbackUrl = isMac
    ? `https://github.com/anhdangtutien/Spytify/releases/download/v${cleanVer}/Spytify_${cleanVer}_universal.dmg`
    : `https://github.com/anhdangtutien/Spytify/releases/download/v${cleanVer}/Spytify_${cleanVer}_x64-setup.exe`;
  if (!rawUrl || !rawUrl.trim()) return fallbackUrl;
  const trimmed = rawUrl.trim();
  if (!isTrustedReleaseDownloadUrl(trimmed)) {
    return fallbackUrl;
  }
  const lower = trimmed.toLowerCase();

  // If rawUrl explicitly points to a different version, enforce the target version installer
  if (cleanVer) {
    const versionMatch = trimmed.match(/\/releases\/download\/v?(\d+\.\d+\.\d+)\//i) || trimmed.match(/_(\d+\.\d+\.\d+)[_\.]/i);
    if (versionMatch && versionMatch[1] !== cleanVer) {
      return fallbackUrl;
    }
  }

  if (isMac && lower.endsWith('.dmg')) {
    return trimmed;
  }
  if (!isMac && (lower.endsWith('.exe') || lower.endsWith('.msi'))) {
    return trimmed;
  }
  return fallbackUrl;
}

export function compareSemver(v1: string, v2: string): number {
  const parse = (v: string) =>
    v.replace(/^v/, '').split(/[-+]/)[0].split('.').map(n => parseInt(n, 10) || 0);
  const p1 = parse(v1);
  const p2 = parse(v2);
  const len = Math.max(p1.length, p2.length);
  for (let i = 0; i < len; i++) {
    const n1 = p1[i] || 0;
    const n2 = p2[i] || 0;
    if (n1 > n2) return 1;
    if (n1 < n2) return -1;
  }
  return 0;
}

export async function checkGitHubUpdate(force = false): Promise<{ hasUpdate: boolean; info?: UpdateInfo; error?: string }> {
  // 1. Try native Rust command first (immune to CORS, webview network restrictions, and sets proper User-Agent)
  try {
    const raw = await invoke<any>('check_for_updates', { currentBuildDate: CURRENT_BUILD_DATE });
    if (raw) {
      const info: UpdateInfo = {
        version: raw.latest_version || `v${CURRENT_VERSION}`,
        name: raw.release_name || `Spytify ${raw.latest_version || ''}`,
        publishedAt: raw.published_at || '',
        notes: raw.release_notes || '',
        downloadUrl: raw.download_url,
        releaseUrl: raw.release_url,
      };

      if (!raw.has_update) {
        return { hasUpdate: false, info };
      }

      // Nếu phiên bản trên GitHub nhỏ hơn hoặc bằng phiên bản hiện tại -> đã là bản mới nhất
      if (compareSemver(info.version, CURRENT_VERSION) <= 0) {
        return { hasUpdate: false, info };
      }

      if (!force) {
        const dismissedVer = localStorage.getItem('spytify_dismissed_update_version');
        const dismissedTime = localStorage.getItem('spytify_dismissed_update_time');
        if (dismissedVer && dismissedVer === info.version) {
          return { hasUpdate: false, info };
        }
        if (dismissedTime && dismissedTime === raw.published_at) {
          return { hasUpdate: false, info };
        }
      }

      return { hasUpdate: true, info };
    }
  } catch (rustErr) {
    console.warn('Rust update check fallback to web fetch:', rustErr);
  }

  // 2. Fallback to standard web fetch
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 6000);

    const res = await fetch('https://api.github.com/repos/anhdangtutien/Spytify/releases/latest', {
      signal: controller.signal,
      headers: {
        Accept: 'application/vnd.github.v3+json',
      },
    });
    clearTimeout(timer);

    if (!res.ok) {
      return { hasUpdate: false, error: `GitHub API trả về HTTP ${res.status}` };
    }

    const data = await res.json();
    const publishedAt = data.published_at || '';
    const rawTag = data.tag_name || '';
    const isMac = isMacOSPlatform();
    const targetAsset = isMac
      ? data.assets?.find((a: any) => (a.name || '').toLowerCase().endsWith('.dmg'))
      : (data.assets?.find((a: any) => (a.name || '').toLowerCase().endsWith('-setup.exe'))
          || data.assets?.find((a: any) => (a.name || '').toLowerCase().endsWith('.exe')));
    const downloadUrl = targetAsset?.browser_download_url || data.html_url || 'https://github.com/anhdangtutien/Spytify/releases';
    const effectiveRemoteDate = targetAsset?.updated_at || targetAsset?.created_at || publishedAt;

    const info: UpdateInfo = {
      version: rawTag || `v${CURRENT_VERSION}`,
      name: data.name || `Spytify ${rawTag || ''}`,
      publishedAt: effectiveRemoteDate,
      notes: data.body || '',
      downloadUrl,
      releaseUrl: data.html_url || 'https://github.com/anhdangtutien/Spytify/releases',
    };

    const isNewerVersion = compareSemver(info.version, CURRENT_VERSION) > 0;
    if (!isNewerVersion || !targetAsset) {
      return { hasUpdate: false, info };
    }

    if (!force) {
      if (compareSemver(info.version, CURRENT_VERSION) <= 0) {
        return { hasUpdate: false, info };
      }

      const dismissedVer = localStorage.getItem('spytify_dismissed_update_version');
      const dismissedTime = localStorage.getItem('spytify_dismissed_update_time');
      if (dismissedVer && dismissedVer === info.version) {
        return { hasUpdate: false, info };
      }
      if (dismissedTime && dismissedTime === effectiveRemoteDate) {
        return { hasUpdate: false, info };
      }
    }

    return { hasUpdate: true, info };
  } catch (err: any) {
    console.debug('Failed to check for Spytify updates:', err);
    return { hasUpdate: false, error: err?.message || String(err) };
  }
}

const sessionDismissedVersions = new Set<string>();
const sessionDismissedPatchIds = new Set<string>();

function normalizeVersionKey(version?: string | null): string {
  return (version || '').replace(/^v/i, '').trim();
}

export function clearSessionDismissedUpdates(): void {
  sessionDismissedVersions.clear();
  sessionDismissedPatchIds.clear();
}

export function dismissUpdateForSession(info: Pick<UpdateInfo, 'version' | 'patchId'>): void {
  const cleanVer = normalizeVersionKey(info.version);
  if (cleanVer) {
    sessionDismissedVersions.add(cleanVer);
  }
  if (info.patchId) {
    sessionDismissedPatchIds.add(info.patchId);
  }
}

export function isUpdateDismissedForSession(info: Pick<UpdateInfo, 'version' | 'patchId'>): boolean {
  if (info.patchId && sessionDismissedPatchIds.has(info.patchId)) {
    return true;
  }
  const cleanVer = normalizeVersionKey(info.version);
  return Boolean(cleanVer && sessionDismissedVersions.has(cleanVer));
}

export function clearDismissedUpdatePreference(): void {
  clearSessionDismissedUpdates();
  try {
    localStorage.removeItem('spytify_dismissed_update_version');
    localStorage.removeItem('spytify_dismissed_update_time');
    localStorage.removeItem('spytify_dismissed_patch_id');
  } catch {}
}

export function dismissUpdate(infoOrTime: string | UpdateInfo) {
  const now = new Date().toISOString();
  if (typeof infoOrTime === 'string') {
    localStorage.setItem('spytify_dismissed_update_time', infoOrTime);
    localStorage.setItem('spytify_applied_patch_time', infoOrTime);
  } else {
    if (infoOrTime.version) {
      localStorage.setItem('spytify_dismissed_update_version', infoOrTime.version);
    }
    if (infoOrTime.patchId) {
      localStorage.setItem('spytify_dismissed_patch_id', infoOrTime.patchId);
      localStorage.setItem('spytify_applied_patch_id', infoOrTime.patchId);
    }
    const pTime = infoOrTime.publishedAt || now;
    localStorage.setItem('spytify_dismissed_update_time', pTime);
    localStorage.setItem('spytify_applied_patch_time', pTime);
  }
}

function getOrInitVersionInstallTime(version = CURRENT_VERSION): number {
  const cleanVer = (version || CURRENT_VERSION).replace(/^v/i, '').trim();
  const key = `spytify_installed_at_${cleanVer}`;
  const now = Date.now();
  try {
    const raw = localStorage.getItem(key);
    const parsed = raw ? Number(raw) : NaN;
    if (Number.isFinite(parsed) && parsed > 0) {
      return parsed;
    }
    localStorage.setItem(key, String(now));
    localStorage.setItem('spytify_last_installed_version', cleanVer);
    return now;
  } catch {
    return now;
  }
}

function extractHotfixTimestampMs(cfg: Partial<RemoteConfigPayload> | null | undefined): number {
  if (!cfg) return 0;
  let best = 0;
  if (cfg.updatedAt) {
    const parsed = Date.parse(cfg.updatedAt);
    if (Number.isFinite(parsed) && parsed > best) {
      best = parsed;
    }
  }
  if (cfg.patchId) {
    const match = String(cfg.patchId).match(/(\d{13})$/);
    if (match) {
      const patchTs = Number(match[1]);
      if (Number.isFinite(patchTs) && patchTs > best) {
        best = patchTs;
      }
    }
  }
  return best;
}

/**
 * Shared policy evaluator combining Remote Config and optional GitHub Release info.
 * Prevents stale hotfix configs from flagging newer clients or freshly installed binaries.
 */
export function evaluateUpdatePolicy(
  cfg: Partial<RemoteConfigPayload> | null | undefined,
  ghInfo?: UpdateInfo | null,
  options?: { force?: boolean; currentVersion?: string; buildDate?: string }
): UpdatePolicyResult | null {
  const curVer = options?.currentVersion || CURRENT_VERSION;
  const force = Boolean(options?.force);

  let targetVersion = cfg?.version || ghInfo?.version;
  if (cfg?.version && ghInfo?.version && compareSemver(ghInfo.version, cfg.version) > 0) {
    targetVersion = ghInfo.version;
  }

  if (!targetVersion) return null;

  const semverDiff = compareSemver(targetVersion, curVer);
  const isNewerThanCurrent = semverDiff > 0;

  let appliedPatchId: string | null = null;
  let dismissedPatchId: string | null = null;
  let dismissedVer: string | null = null;
  try {
    appliedPatchId = localStorage.getItem('spytify_applied_patch_id');
    dismissedPatchId = localStorage.getItem('spytify_dismissed_patch_id');
    dismissedVer = localStorage.getItem('spytify_dismissed_update_version');
  } catch {}

  const isSameVersionCfg = Boolean(cfg?.version && compareSemver(cfg.version, curVer) === 0);

  let isHotfix = Boolean(
    !isNewerThanCurrent &&
    isSameVersionCfg &&
    cfg?.isHotfix &&
    cfg?.patchId &&
    cfg.patchId !== appliedPatchId &&
    cfg.patchId !== dismissedPatchId
  );

  if (isHotfix && cfg?.patchId) {
    const buildTs = Date.parse(options?.buildDate || CURRENT_BUILD_DATE) || 0;
    const installedAtTs = getOrInitVersionInstallTime(curVer);
    const hotfixTs = extractHotfixTimestampMs(cfg);

    // If the hotfix was created at/before this binary was built or installed on this machine, treat it as already included
    if (hotfixTs > 0 && ((buildTs > 0 && hotfixTs <= buildTs) || (installedAtTs > 0 && hotfixTs <= installedAtTs + 60_000))) {
      try {
        localStorage.setItem('spytify_applied_patch_id', cfg.patchId);
      } catch {}
      isHotfix = false;
    }

    // A same-version binary hotfix MUST be backed by a verified GitHub Release asset
    // that is genuinely newer than both this binary's build window and local install time.
    if (isHotfix) {
      const hasMatchingGhAsset = Boolean(
        ghInfo?.version &&
        compareSemver(ghInfo.version, curVer) === 0 &&
        ghInfo.publishedAt
      );
      if (!hasMatchingGhAsset) {
        isHotfix = false;
      } else {
        const ghAssetTs = Date.parse(ghInfo!.publishedAt) || 0;
        const sameBuildWindow = ghAssetTs > 0 && buildTs > 0 && ghAssetTs <= buildTs + 20 * 60 * 1000;
        const alreadyInstalledAfterAsset = ghAssetTs > 0 && installedAtTs > 0 && ghAssetTs <= installedAtTs + 60_000;
        if (!ghAssetTs || sameBuildWindow || alreadyInstalledAfterAsset) {
          try {
            localStorage.setItem('spytify_applied_patch_id', cfg.patchId);
          } catch {}
          isHotfix = false;
        }
      }
    }
  } else {
    // Ensure install timestamp baseline is still initialized for the current version on startup
    getOrInitVersionInstallTime(curVer);
  }

  const isBelowMin = cfg?.minSupportedVersion
    ? compareSemver(curVer, cfg.minSupportedVersion) < 0
    : false;
  const isForceLocked = Boolean(cfg?.forceUpdate && (isNewerThanCurrent || isHotfix));
  const isMandatory = Boolean(isBelowMin || isForceLocked);

  if (!isNewerThanCurrent && !isHotfix && !isBelowMin) {
    return null;
  }

  const targetVerClean = targetVersion.replace(/^v/i, '').trim();
  const isCfgMatchingTarget = Boolean(cfg?.version && compareSemver(cfg.version, targetVerClean) === 0);

  if (!force && !isMandatory) {
    if (isUpdateDismissedForSession({ version: targetVerClean, patchId: cfg?.patchId })) {
      return null;
    }
    const cleanDismissedVer = dismissedVer ? dismissedVer.replace(/^v/i, '').trim() : '';
    if (cleanDismissedVer && cleanDismissedVer === targetVerClean) {
      if (!isHotfix || !cfg?.patchId || dismissedPatchId === cfg.patchId) {
        return null;
      }
    }
    if (!isNewerThanCurrent && isCfgMatchingTarget && cfg?.patchId && (appliedPatchId === cfg.patchId || dismissedPatchId === cfg.patchId)) {
      return null;
    }
  }

  const remotePatchTime = cfg?.updatedAt || ghInfo?.publishedAt || '';
  const effectivePatchId = isCfgMatchingTarget
    ? (cfg?.patchId || (isHotfix ? `patch_${remotePatchTime}` : undefined))
    : undefined;

  const preferredDownloadUrl = isCfgMatchingTarget
    ? (cfg?.downloadUrl || ghInfo?.downloadUrl)
    : (ghInfo?.downloadUrl || cfg?.downloadUrl);

  const info: UpdateInfo = {
    version: targetVersion.startsWith('v') ? targetVersion : `v${targetVersion}`,
    name: isHotfix
      ? `Spytify ${targetVersion} (Bản vá lỗi mới)`
      : (ghInfo?.name || `Spytify ${targetVersion}`),
    publishedAt: remotePatchTime || new Date().toISOString(),
    notes:
      (isCfgMatchingTarget ? cfg?.releaseNotes : ghInfo?.notes) ||
      ghInfo?.notes ||
      cfg?.releaseNotes ||
      (isHotfix
        ? 'Bản vá sửa chữa các lỗi phát sinh gần đây và tối ưu độ ổn định cho phiên bản hiện tại.'
        : 'Bản cập nhật tối ưu hóa hiệu năng, cải tiến giao diện người dùng và bảo mật hệ thống.'),
    downloadUrl: resolveDirectInstallerUrl(preferredDownloadUrl, targetVersion),
    releaseUrl: (isCfgMatchingTarget ? cfg?.releaseUrl : ghInfo?.releaseUrl) || ghInfo?.releaseUrl || cfg?.releaseUrl || 'https://github.com/anhdangtutien/Spytify/releases',
    patchId: effectivePatchId,
    isHotfix,
  };

  return {
    hasUpdate: true,
    isMandatory,
    info,
    source: cfg?.version ? 'remote_config' : 'github',
  };
}

/**
 * Build an UpdateInfo payload for forced app repair / reinstall.
 * Targets the highest SemVer among remote config, GitHub release, and currentVersion,
 * never downgrades below currentVersion, and always resolves to a direct platform installer.
 */
export function buildRepairUpdateInfo(
  cfg?: Partial<RemoteConfigPayload> | null,
  ghInfo?: UpdateInfo | null,
  currentVersion = CURRENT_VERSION
): UpdateInfo {
  const cleanCurrent = (currentVersion || CURRENT_VERSION).replace(/^v/i, '').trim();
  const candidates = [cleanCurrent, cfg?.version, ghInfo?.version]
    .map(v => (v ? String(v).replace(/^v/i, '').trim() : ''))
    .filter(Boolean);

  let targetClean = cleanCurrent;
  for (const candidate of candidates) {
    if (compareSemver(candidate, targetClean) > 0) {
      targetClean = candidate;
    }
  }

  const targetTag = `v${targetClean}`;
  const isGhMatchingTarget = Boolean(ghInfo?.version && compareSemver(ghInfo.version, targetClean) === 0);
  const isCfgMatchingTarget = Boolean(cfg?.version && compareSemver(cfg.version, targetClean) === 0);

  const preferredDownloadUrl = isGhMatchingTarget
    ? (ghInfo?.downloadUrl || cfg?.downloadUrl)
    : (isCfgMatchingTarget ? (cfg?.downloadUrl || ghInfo?.downloadUrl) : (ghInfo?.downloadUrl || cfg?.downloadUrl));

  const publishedAt =
    (isGhMatchingTarget ? ghInfo?.publishedAt : undefined) ||
    (isCfgMatchingTarget ? cfg?.updatedAt : undefined) ||
    ghInfo?.publishedAt ||
    cfg?.updatedAt ||
    '';

  const notes =
    (isGhMatchingTarget ? ghInfo?.notes : undefined) ||
    (isCfgMatchingTarget ? cfg?.releaseNotes : undefined) ||
    ghInfo?.notes ||
    cfg?.releaseNotes ||
    '';

  const releaseUrl =
    (isGhMatchingTarget ? ghInfo?.releaseUrl : undefined) ||
    (isCfgMatchingTarget ? cfg?.releaseUrl : undefined) ||
    ghInfo?.releaseUrl ||
    cfg?.releaseUrl ||
    'https://github.com/anhdangtutien/Spytify/releases/latest';

  return {
    version: targetTag,
    name: `Spytify ${targetTag}`,
    publishedAt,
    notes,
    downloadUrl: resolveDirectInstallerUrl(preferredDownloadUrl, targetClean),
    releaseUrl,
    patchId: isCfgMatchingTarget ? cfg?.patchId : undefined,
    isHotfix: false,
    isRepair: true,
  };
}

/**
 * Fetch the latest release metadata (Remote Config + GitHub Releases) for forced repair/reinstall.
 * Falls back cleanly to the current version direct installer if offline or API calls fail.
 */
export async function fetchLatestReleaseForRepair(): Promise<UpdateInfo> {
  try {
    const [remoteCfg, ghResult] = await Promise.allSettled([
      fetchLatestRemoteConfig(),
      checkGitHubUpdate(true),
    ]);

    const cfg = remoteCfg.status === 'fulfilled' ? remoteCfg.value : getLatestRemoteConfig();
    const ghInfo = ghResult.status === 'fulfilled' ? (ghResult.value?.info ?? null) : null;

    return buildRepairUpdateInfo(cfg, ghInfo, CURRENT_VERSION);
  } catch (err) {
    console.warn('[Updater] Repair metadata fetch failed, using fallback installer:', err);
    return buildRepairUpdateInfo(null, null, CURRENT_VERSION);
  }
}

/**
 * Unified check combining Supabase Remote Config and GitHub Releases
 * Evaluates whether an update is available:
 * - Newer version (SemVer > CURRENT_VERSION)
 * - Hotfix patch on the SAME version (SemVer == CURRENT_VERSION with newer patchId or build timestamp)
 * - Mandatory update policy
 */
export async function checkStartupUpdatePolicy(force = false): Promise<UpdatePolicyResult | null> {
  try {
    const [remoteCfg, ghResult] = await Promise.allSettled([
      fetchLatestRemoteConfig(),
      checkGitHubUpdate(true),
    ]);

    const cfg = remoteCfg.status === 'fulfilled' ? remoteCfg.value : getLatestRemoteConfig();
    const gh = ghResult.status === 'fulfilled' ? ghResult.value : null;

    return evaluateUpdatePolicy(cfg, gh?.info, { force });
  } catch (err) {
    console.warn('[Updater] Failed to check startup update policy:', err);
    return null;
  }
}

export const UPDATE_NOTIFY_ON_STARTUP_KEY = 'spytify_notify_update_on_startup';

/**
 * Return whether optional startup/background update popups are enabled (defaults to true).
 */
export function isStartupUpdateNotifyEnabled(): boolean {
  try {
    return localStorage.getItem(UPDATE_NOTIFY_ON_STARTUP_KEY) !== 'false';
  } catch {
    return true;
  }
}

/**
 * Persist user preference for showing update notifications when opening Spytify.
 */
export function setStartupUpdateNotifyEnabled(enabled: boolean): void {
  try {
    localStorage.setItem(UPDATE_NOTIFY_ON_STARTUP_KEY, enabled ? 'true' : 'false');
  } catch {}
  if (enabled) {
    clearDismissedUpdatePreference();
  }
}
