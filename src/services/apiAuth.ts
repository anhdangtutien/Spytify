const SPYTIFY_API_TOKEN_STORAGE_KEY = 'spytify_api_session_token';
const DEFAULT_API_ORIGIN = 'https://www.spytify.stream';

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
  if (
    typeof window !== 'undefined' &&
    (window.location.hostname.includes('spytify.stream') ||
      window.location.hostname.includes('vercel.app'))
  ) {
    return normalizedPath;
  }
  return defaultAbsoluteUrl || `${DEFAULT_API_ORIGIN}${normalizedPath}`;
}

export function registerSupabaseTokenProvider(provider: () => Promise<string | null>): void {
  supabaseTokenProvider = provider;
}

export function getStoredSpytifyApiToken(): string | null {
  if (inMemoryApiToken) return inMemoryApiToken;
  try {
    const raw = localStorage.getItem(SPYTIFY_API_TOKEN_STORAGE_KEY);
    return raw ? raw.trim() || null : null;
  } catch {
    return null;
  }
}

export function saveSpytifyApiToken(token: string): void {
  const clean = token.trim();
  if (!clean) return;
  inMemoryApiToken = clean;
  try {
    localStorage.setItem(SPYTIFY_API_TOKEN_STORAGE_KEY, clean);
  } catch {}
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
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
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
