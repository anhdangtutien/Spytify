import { openUrl } from '@tauri-apps/plugin-opener';

export interface SafeExternalUrlOptions {
  /** Allow plain http (local dev servers) in addition to https. */
  allowHttp?: boolean;
  /** Optional host allowlist; when omitted any https host is accepted. */
  allowedHosts?: string[];
}

/**
 * Validates an external URL before it is opened in the system browser or
 * stored as a user-configured target. Blocks javascript:, file:, data: and
 * other unexpected schemes so no UI path can hand the OS an arbitrary URI.
 */
export function sanitizeExternalUrl(
  raw: string | null | undefined,
  options: SafeExternalUrlOptions = {}
): string | null {
  const input = String(raw ?? '').trim();
  if (!input || input.length > 2048) return null;
  try {
    const parsed = new URL(input);
    if (parsed.protocol === 'mailto:') {
      return parsed.toString();
    }
    const allowHttp = options.allowHttp === true;
    if (parsed.protocol !== 'https:' && !(allowHttp && parsed.protocol === 'http:')) {
      return null;
    }
    const hosts = options.allowedHosts;
    if (hosts && hosts.length > 0) {
      const host = parsed.hostname.toLowerCase();
      const allowed = hosts.some(candidate => {
        const clean = candidate.trim().toLowerCase();
        return host === clean || host.endsWith(`.${clean}`);
      });
      if (!allowed) return null;
    }
    return parsed.toString();
  } catch {
    return null;
  }
}

/** Opens an external URL only after it passes {@link sanitizeExternalUrl}. */
export async function openSafeExternalUrl(
  raw: string | null | undefined,
  options: SafeExternalUrlOptions = {}
): Promise<boolean> {
  const safe = sanitizeExternalUrl(raw, options);
  if (!safe) return false;
  try {
    await openUrl(safe);
    return true;
  } catch {
    return false;
  }
}