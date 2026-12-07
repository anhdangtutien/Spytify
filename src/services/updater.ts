import { invoke } from '@tauri-apps/api/core';
import { fetchLatestRemoteConfig, getLatestRemoteConfig } from './remoteConfigListener';

export interface UpdateInfo {
  version: string;
  name: string;
  publishedAt: string;
  notes: string;
  downloadUrl: string;
  releaseUrl: string;
  patchId?: string;
  isHotfix?: boolean;
}

export interface UpdatePolicyResult {
  hasUpdate: boolean;
  isMandatory: boolean;
  info: UpdateInfo;
  source: 'remote_config' | 'github';
}

// Baseline build timestamp for the current installed client
export const CURRENT_BUILD_DATE = '2026-12-07T11:00:00Z';
export const CURRENT_VERSION = '1.2.7';

function isMacOSPlatform(): boolean {
  if (typeof navigator === 'undefined') return false;
  const ua = `${navigator.userAgent || ''} ${navigator.platform || ''}`.toLowerCase();
  return ua.includes('mac') && !ua.includes('iphone') && !ua.includes('ipad');
}

export function resolveDirectInstallerUrl(rawUrl: string | undefined, version: string): string {
  const cleanVer = (version || CURRENT_VERSION).replace(/^v/, '').trim();
  const isMac = isMacOSPlatform();
  const fallbackUrl = isMac
    ? `https://github.com/anhdangtutien/Spytify/releases/download/v${cleanVer}/Spytify_${cleanVer}_universal.dmg`
    : `https://github.com/anhdangtutien/Spytify/releases/download/v${cleanVer}/Spytify_${cleanVer}_x64-setup.exe`;
  if (!rawUrl || !rawUrl.trim()) return fallbackUrl;
  const trimmed = rawUrl.trim();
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

    const ghInfo = gh?.info;
    let targetVersion = cfg?.version || ghInfo?.version;
    if (cfg?.version && ghInfo?.version && compareSemver(ghInfo.version, cfg.version) > 0) {
      targetVersion = ghInfo.version;
    }

    if (!targetVersion) return null;

    const semverDiff = compareSemver(targetVersion, CURRENT_VERSION);
    const isNewerThanCurrent = semverDiff > 0;

    // Hotfix check for SAME version (only if cfg matches CURRENT_VERSION and isn't superseded by a newer GitHub Release)
    const appliedPatchId = localStorage.getItem('spytify_applied_patch_id');
    const dismissedPatchId = localStorage.getItem('spytify_dismissed_patch_id');
    const dismissedVer = localStorage.getItem('spytify_dismissed_update_version');

    // If version is not strictly newer, ONLY treat as update if an explicit hotfix patchId exists for CURRENT_VERSION
    const isHotfix = Boolean(
      !isNewerThanCurrent &&
      cfg?.version &&
      compareSemver(cfg.version, CURRENT_VERSION) === 0 &&
      cfg?.isHotfix &&
      cfg?.patchId &&
      cfg.patchId !== appliedPatchId &&
      cfg.patchId !== dismissedPatchId
    );

    const isBelowMin = cfg?.minSupportedVersion
      ? compareSemver(CURRENT_VERSION, cfg.minSupportedVersion) < 0
      : false;
    const isForceLocked = Boolean(cfg?.forceUpdate && (isNewerThanCurrent || isHotfix));
    const isMandatory = Boolean(isBelowMin || isForceLocked);

    // If not a newer version, not an unapplied hotfix, and not below minimum, no update needed
    if (!isNewerThanCurrent && !isHotfix && !isBelowMin) {
      return null;
    }

    const targetVerClean = targetVersion.replace(/^v/i, '').trim();
    const isCfgMatchingTarget = Boolean(cfg?.version && compareSemver(cfg.version, targetVerClean) === 0);

    if (!force) {
      const cleanDismissedVer = dismissedVer ? dismissedVer.replace(/^v/i, '').trim() : '';
      if (cleanDismissedVer && cleanDismissedVer === targetVerClean) {
        if (!isHotfix || !cfg?.patchId || dismissedPatchId === cfg.patchId) {
          return null;
        }
      }
      // Patch ID suppression must ONLY apply to same-version hotfixes matching cfg.version,
      // never to a newer GitHub release when Supabase remote_config_current still holds an old patchId.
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
  } catch (err) {
    console.warn('[Updater] Failed to check startup update policy:', err);
    return null;
  }
}
