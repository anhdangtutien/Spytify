export type R2ImageFolder = 'chat' | 'avatars' | 'banners' | 'servers';

const DEFAULT_R2_UPLOAD_ENDPOINT = 'https://www.spytify.stream/api/r2-upload';
const R2_UNAVAILABLE_COOLDOWN_MS = 5 * 60_000;
const R2_REQUEST_TIMEOUT_MS = 12_000;

let r2UnavailableUntil = 0;

export function resetR2AvailabilityForTests(): void {
  r2UnavailableUntil = 0;
}

export function getR2UploadEndpoint(): string {
  const customEndpoint = import.meta.env?.VITE_R2_UPLOAD_URL?.trim();
  if (customEndpoint) {
    return customEndpoint.replace(/\/+$/, '');
  }
  if (
    typeof window !== 'undefined' &&
    (window.location.hostname.includes('spytify.stream') ||
      window.location.hostname.includes('vercel.app'))
  ) {
    return '/api/r2-upload';
  }
  return DEFAULT_R2_UPLOAD_ENDPOINT;
}

/**
 * Uploads a base64 image data URL to Cloudflare R2 via the serverless endpoint.
 * Returns the CDN-cached public URL on success, or null so callers fall back seamlessly.
 */
export async function uploadImageToR2(
  folder: R2ImageFolder,
  scope: string,
  dataUrl: string
): Promise<string | null> {
  if (!dataUrl || !dataUrl.startsWith('data:image/')) {
    return null;
  }
  if (Date.now() < r2UnavailableUntil) {
    return null;
  }

  const endpoint = getR2UploadEndpoint();
  const uploadKey = import.meta.env?.VITE_R2_UPLOAD_KEY?.trim();
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller
    ? setTimeout(() => controller.abort(), R2_REQUEST_TIMEOUT_MS)
    : null;

  try {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
    };
    if (uploadKey) {
      headers['x-spytify-upload-key'] = uploadKey;
    }

    const res = await fetch(endpoint, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        folder,
        scope,
        dataUrl,
      }),
      signal: controller?.signal,
    });

    if (res.status === 503 || res.status === 404) {
      r2UnavailableUntil = Date.now() + R2_UNAVAILABLE_COOLDOWN_MS;
      return null;
    }
    if (!res.ok) {
      return null;
    }

    const json = await res.json().catch(() => null);
    if (typeof json?.url === 'string' && /^https?:\/\//i.test(json.url)) {
      return json.url;
    }
    return null;
  } catch {
    return null;
  } finally {
    if (timeoutId !== null) {
      clearTimeout(timeoutId);
    }
  }
}
