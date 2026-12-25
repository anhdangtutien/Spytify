export const WEB_OAUTH_PENDING_KEY = 'spytify_pending_web_oauth';
export const WEB_OAUTH_RETURN_PATH_KEY = 'spytify_web_oauth_return_path';
export const PENDING_LINK_GOOGLE_UID_KEY = 'spytify_pending_link_google_uid';
export const PENDING_GOOGLE_AVATAR_UID_KEY = 'spytify_pending_google_avatar_uid';
export const PASSWORD_RESET_OTP_ACTIVE_KEY = 'spytify_password_reset_otp_active';

const OAUTH_SEARCH_KEYS = ['code', 'error', 'error_code', 'error_description'] as const;
const OAUTH_SEARCH_STRIP_KEYS = ['code', 'state', 'error', 'error_code', 'error_description'] as const;
const OAUTH_HASH_KEYS = ['access_token', 'refresh_token', 'error', 'error_code', 'error_description'] as const;
const APP_ROUTE_PREFIX_RE = /^\/(app|mobile)(\/|$)/;

export interface LocationLike {
  origin?: string;
  pathname?: string;
  search?: string;
  hash?: string;
}

function parseSearchParams(search?: string): URLSearchParams {
  const raw = (search || '').trim();
  return new URLSearchParams(raw.startsWith('?') ? raw.slice(1) : raw);
}

function parseHashParams(hash?: string): URLSearchParams {
  const raw = (hash || '').trim();
  const withoutHash = raw.startsWith('#') ? raw.slice(1) : raw;
  return new URLSearchParams(withoutHash.startsWith('?') ? withoutHash.slice(1) : withoutHash);
}

/**
 * Normalizes a web app pathname for OAuth redirect targets (e.g. `/app` or `/app/index.html` -> `/app/`).
 */
export function normalizeWebAppReturnPath(pathname?: string): string {
  let clean = (pathname || '').trim();
  if (!clean) return '/';
  if (!clean.startsWith('/')) clean = `/${clean}`;
  clean = clean.replace(/\/index\.html$/i, '/');
  if (clean === '/app' || clean === '/mobile') {
    clean = `${clean}/`;
  }
  return clean || '/';
}

/**
 * Resolves the exact OAuth `redirectTo` URL preserving the current web app subpath (`/app/`, `/mobile/`, etc.)
 * without stale query or hash fragments.
 */
export function resolveWebOAuthRedirectUrl(locationLike: { origin: string; pathname?: string }): string {
  const origin = (locationLike.origin || '').replace(/\/+$/, '');
  const path = normalizeWebAppReturnPath(locationLike.pathname);
  return `${origin}${path}`;
}

/**
 * Checks whether the current URL search or hash carries a Supabase/Google OAuth callback payload.
 */
export function hasOAuthCallbackParams(locationLike: Pick<LocationLike, 'search' | 'hash'>): boolean {
  const searchParams = parseSearchParams(locationLike.search);
  if (OAUTH_SEARCH_KEYS.some(key => searchParams.has(key))) {
    return true;
  }
  const hashParams = parseHashParams(locationLike.hash);
  return OAUTH_HASH_KEYS.some(key => hashParams.has(key));
}

/**
 * Extracts an OAuth error message from URL query or hash callback params, if present.
 */
export function getOAuthCallbackError(locationLike: Pick<LocationLike, 'search' | 'hash'>): string | null {
  const searchParams = parseSearchParams(locationLike.search);
  const hashParams = parseHashParams(locationLike.hash);
  return (
    searchParams.get('error_description') ||
    searchParams.get('error') ||
    hashParams.get('error_description') ||
    hashParams.get('error') ||
    null
  );
}

/**
 * Strips transient OAuth callback query/hash params while preserving the app pathname (e.g. `/app/`)
 * and any unrelated query/hash params.
 */
export function getCleanUrlAfterOAuth(locationLike: Pick<LocationLike, 'pathname' | 'search' | 'hash'>): string {
  const pathname = normalizeWebAppReturnPath(locationLike.pathname);
  const searchParams = parseSearchParams(locationLike.search);
  for (const key of OAUTH_SEARCH_STRIP_KEYS) {
    searchParams.delete(key);
  }
  const remainingQuery = searchParams.toString();
  const queryPart = remainingQuery ? `?${remainingQuery}` : '';

  const rawHash = (locationLike.hash || '').trim();
  const hashParams = parseHashParams(rawHash);
  const hashHasOAuthKeys = OAUTH_HASH_KEYS.some(key => hashParams.has(key));
  const hashPart = rawHash && !hashHasOAuthKeys ? (rawHash.startsWith('#') ? rawHash : `#${rawHash}`) : '';

  return `${pathname}${queryPart}${hashPart}`;
}

/**
 * When Supabase redirects an OAuth callback to the root landing page (`/`), computes the target
 * Web Spy Jam app URL (`./app/` or a saved `/app/` / `/mobile/` path) preserving search & hash.
 */
export function getLandingOAuthForwardUrl(
  locationLike: Pick<LocationLike, 'pathname' | 'search' | 'hash'>,
  savedReturnPath?: string | null
): string | null {
  if (!hasOAuthCallbackParams(locationLike)) return null;
  const currentPath = normalizeWebAppReturnPath(locationLike.pathname);
  if (APP_ROUTE_PREFIX_RE.test(currentPath)) return null;

  let targetPath = './app/';
  if (savedReturnPath && APP_ROUTE_PREFIX_RE.test(savedReturnPath.trim())) {
    targetPath = normalizeWebAppReturnPath(savedReturnPath.trim());
  }

  return `${targetPath}${locationLike.search || ''}${locationLike.hash || ''}`;
}

/**
 * Ensures Supabase Email OTP password-reset verification sessions never trigger Google OAuth login handling.
 */
export function isGoogleOAuthSessionUser(
  sessionUser: { app_metadata?: { provider?: string; providers?: string[] } } | null | undefined,
  isPasswordResetOtpActive = false
): boolean {
  if (isPasswordResetOtpActive || !sessionUser) return false;
  const provider = sessionUser.app_metadata?.provider;
  if (provider === 'email') return false;
  if (provider === 'google') return true;
  return Boolean(
    !provider &&
      Array.isArray(sessionUser.app_metadata?.providers) &&
      sessionUser.app_metadata.providers.includes('google')
  );
}
