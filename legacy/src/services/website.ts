import { openSafeExternalUrl, sanitizeExternalUrl } from '../utils/safeExternalUrl';

export const DEFAULT_WEBSITE_URL = 'https://www.spytify.stream';

export function getWebsiteUrl(): string {
  try {
    const custom = localStorage.getItem('spytify_vercel_url');
    if (custom && custom.trim()) {
      return custom.trim();
    }
  } catch {}
  return DEFAULT_WEBSITE_URL;
}

export function setWebsiteUrl(url: string): void {
  try {
    const trimmed = url.trim();
    if (!trimmed || trimmed === DEFAULT_WEBSITE_URL) {
      localStorage.removeItem('spytify_vercel_url');
    } else if (sanitizeExternalUrl(trimmed, { allowHttp: true })) {
      localStorage.setItem('spytify_vercel_url', trimmed);
    }
  } catch {}
}

export async function openWebsite(targetUrl?: string): Promise<void> {
  const url = targetUrl || getWebsiteUrl();
  const safe = sanitizeExternalUrl(url, { allowHttp: true });
  if (!safe) return;
  const opened = await openSafeExternalUrl(safe, { allowHttp: true });
  if (!opened) {
    try {
      window.open(safe, '_blank', 'noopener,noreferrer');
    } catch {}
  }
}
