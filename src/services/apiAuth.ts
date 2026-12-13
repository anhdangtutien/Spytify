import { invoke } from '@tauri-apps/api/core';

const SPYTIFY_API_TOKEN_STORAGE_KEY = 'spytify_api_session_token';
const CUSTOM_API_ORIGIN = String(import.meta.env?.VITE_API_ORIGIN || '')
  .trim()
  .replace(/\/+$/, '');
export const DEFAULT_API_ORIGIN = CUSTOM_API_ORIGIN || 'https://www.spytify.stream';

let supabaseTokenProvider: (() => Promise<string | null>) | null = null;
let inMemoryApiToken: string | null = null;

export function resolveApiEndpoint(
  envOverride: string | undefined,
  relativePath: string,
  defaultAbsoluteUrl: string
): string {
  const custom = envOverride?.trim();
  if (custom) {
    return custom.replace(/\/+$/, '');
  }
  const normalizedPath = relativePath.startsWith('/') ? relativePath : `/${relativePath}`;
  if (CUSTOM_API_ORIGIN) {
    return `${CUSTOM_API_ORIGIN}${normalizedPath}`;
  }
  if (
    typeof window !== 'undefined' &&
    (window.location.hostname.includes('spytify.stream') ||
      window.location.hostname.includes('vercel.app'))
  ) {
    return normalizedPath;
  }
  return defaultAbsoluteUrl || `${DEFAULT_API_ORIGIN}${normalizedPath}`;
}

export async function getClientAttestationHeaders(
  method: string,
  path: string
): Promise<Record<string, string>> {
  const cleanMethod = method.trim().toUpperCase() || 'POST';
  const cleanPath = path.startsWith('/') ? path : `/${path}`;

  if (typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window) {
    try {
      const pair = await invoke<[string, string] | null>('sign_client_attestation', {
        method: cleanMethod,
        path: cleanPath,
      });
      if (Array.isArray(pair) && pair[0] && pair[1]) {
        return {
          'x-spytify-client-ts': String(pair[0]),
          'x-spytify-client-sig': String(pair[1]),
        };
      }
    } catch {}
  }

  const webSecret = String(import.meta.env?.VITE_SPYTIFY_CLIENT_ATTEST_SECRET || '').trim();
  if (webSecret && typeof crypto !== 'undefined' && crypto.subtle) {
    try {
      const ts = String(Math.floor(Date.now() / 1000));
      const enc = new TextEncoder();
      const key = await crypto.subtle.importKey(
        'raw',
        enc.encode(webSecret),
        { name: 'HMAC', hash: 'SHA-256' },
        false,
        ['sign']
      );
      const sigBuf = await crypto.subtle.sign(
        'HMAC',
        key,
        enc.encode(`${ts}:${cleanMethod}:${cleanPath}`)
      );
      const sigHex = Array.from(new Uint8Array(sigBuf))
        .map((b) => b.toString(16).padStart(2, '0'))
        .join('');
      return {
        'x-spytify-client-ts': ts,
        'x-spytify-client-sig': sigHex,
      };
    } catch {}
  }

  return {};
}

export function registerSupabaseTokenProvider(provider: () => Promise<string | null>): void {
  supabaseTokenProvider = provider;
}

function decodeSpytifyTokenPayload(token: string | null): { sub?: string; exp?: number } | null {
  if (!token || !token.startsWith('spytify_v1.')) return null;
  const parts = token.split('.');
  if (parts.length !== 3 || !parts[1]) return null;
  try {
    const padded = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const padLen = (4 - (padded.length % 4)) % 4;
    const json = atob(padded + '='.repeat(padLen));
    const parsed = JSON.parse(json);
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch {
    return null;
  }
}

export function isSpytifyApiTokenValid(
  token: string | null,
  minRemainingSec = 60,
  expectedUserId?: string | null
): boolean {
  const payload = decodeSpytifyTokenPayload(token);
  if (!payload || typeof payload.exp !== 'number') return false;
  if (expectedUserId && payload.sub !== expectedUserId) return false;
  return payload.exp > Math.floor(Date.now() / 1000) + minRemainingSec;
}

export function getStoredSpytifyApiToken(): string | null {
  let token = inMemoryApiToken;
  if (!token) {
    try {
      const raw = localStorage.getItem(SPYTIFY_API_TOKEN_STORAGE_KEY);
      token = raw ? raw.trim() || null : null;
    } catch {
      return null;
    }
  }
  if (token && token.startsWith('spytify_v1.') && !isSpytifyApiTokenValid(token, 0)) {
    return null;
  }
  return token;
}

export function saveSpytifyApiToken(token: string): void {
  const clean = token.trim();
  if (!clean) return;
  const previous = getStoredSpytifyApiToken();
  inMemoryApiToken = clean;
  try {
    localStorage.setItem(SPYTIFY_API_TOKEN_STORAGE_KEY, clean);
  } catch {}
  if (clean !== previous) {
    try {
      window.dispatchEvent(new Event('spytify:api-session-updated'));
    } catch {}
  }
}

export function clearSpytifyApiToken(): void {
  inMemoryApiToken = null;
  try {
    localStorage.removeItem(SPYTIFY_API_TOKEN_STORAGE_KEY);
  } catch {}
}

export async function getApiAuthToken(): Promise<string | null> {
  if (supabaseTokenProvider) {
    try {
      const sbToken = await supabaseTokenProvider();
      if (typeof sbToken === 'string' && sbToken.trim()) {
        return sbToken.trim();
      }
    } catch {}
  }
  return getStoredSpytifyApiToken();
}

export async function mintSpytifyApiSession(
  identifier: string,
  password: string
): Promise<string | null> {
  const cleanId = identifier.trim();
  if (!cleanId || !password) return null;

  const endpoint = resolveApiEndpoint(
    import.meta.env?.VITE_AUTH_SESSION_URL,
    '/api/auth-session',
    `${DEFAULT_API_ORIGIN}/api/auth-session`
  );

  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timer = controller ? setTimeout(() => controller.abort(), 8_000) : null;

  try {
    const attestHeaders = await getClientAttestationHeaders('POST', '/api/auth-session');
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...attestHeaders,
      },
      body: JSON.stringify({
        identifier: cleanId,
        password,
      }),
      signal: controller?.signal,
    });
    if (!res.ok) return null;
    const json = await res.json().catch(() => null);
    if (typeof json?.token === 'string' && json.token.trim()) {
      saveSpytifyApiToken(json.token);
      return json.token.trim();
    }
    return null;
  } catch {
    return null;
  } finally {
    if (timer !== null) clearTimeout(timer);
  }
}
