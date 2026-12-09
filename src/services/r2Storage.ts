import { getApiAuthToken, resolveApiEndpoint } from './apiAuth';

export type R2ImageFolder = 'chat' | 'avatars' | 'banners' | 'servers';
export type R2MediaFolder = R2ImageFolder | 'files';

const DEFAULT_R2_UPLOAD_ENDPOINT = 'https://www.spytify.stream/api/r2-upload';
const R2_UNAVAILABLE_COOLDOWN_MS = 5 * 60_000;
const R2_REQUEST_TIMEOUT_MS = 12_000;
const R2_FILE_REQUEST_TIMEOUT_MS = 20_000;

let r2UnavailableUntil = 0;

export function resetR2AvailabilityForTests(): void {
  r2UnavailableUntil = 0;
}

export function getR2UploadEndpoint(): string {
  return resolveApiEndpoint(
    import.meta.env?.VITE_R2_UPLOAD_URL,
    '/api/r2-upload',
    DEFAULT_R2_UPLOAD_ENDPOINT
  );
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
  const authToken = await getApiAuthToken().catch(() => null);
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller
    ? setTimeout(() => controller.abort(), R2_REQUEST_TIMEOUT_MS)
    : null;

  try {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
    };
    if (authToken) {
      headers.Authorization = `Bearer ${authToken}`;
    }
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

function arrayBufferToBase64(buffer: ArrayBuffer): string {
  const bytes = new Uint8Array(buffer);
  const chunkSize = 0x2000; // 8 KiB chunks to prevent call stack overflow
  const parts: string[] = [];
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const slice = bytes.subarray(i, i + chunkSize);
    parts.push(String.fromCharCode(...slice));
  }
  return btoa(parts.join(''));
}

/**
 * Uploads a non-image file attachment (<= 1 MiB) to Cloudflare R2 ($0 egress).
 * Returns { url, key } on success, or null so callers can gracefully fall back.
 */
export async function uploadFileToR2(
  scope: string,
  file: File
): Promise<{ url: string; key: string } | null> {
  if (!file || file.size <= 0) return null;
  if (Date.now() < r2UnavailableUntil) return null;

  const endpoint = getR2UploadEndpoint();
  const uploadKey = import.meta.env?.VITE_R2_UPLOAD_KEY?.trim();
  const authToken = await getApiAuthToken().catch(() => null);
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller
    ? setTimeout(() => controller.abort(), R2_FILE_REQUEST_TIMEOUT_MS)
    : null;

  try {
    const buffer = await file.arrayBuffer();
    const dataBase64 = arrayBufferToBase64(buffer);
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
    };
    if (authToken) {
      headers.Authorization = `Bearer ${authToken}`;
    }
    if (uploadKey) {
      headers['x-spytify-upload-key'] = uploadKey;
    }

    const res = await fetch(endpoint, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        folder: 'files',
        scope,
        fileName: file.name,
        mimeType: file.type || 'application/octet-stream',
        dataBase64,
      }),
      signal: controller?.signal,
    });

    if (res.status === 503 || res.status === 404) {
      r2UnavailableUntil = Date.now() + R2_UNAVAILABLE_COOLDOWN_MS;
      return null;
    }
    if (!res.ok) return null;

    const json = await res.json().catch(() => null);
    if (typeof json?.url === 'string' && /^https?:\/\//i.test(json.url)) {
      return {
        url: json.url,
        key: typeof json?.key === 'string' ? json.key : '',
      };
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
