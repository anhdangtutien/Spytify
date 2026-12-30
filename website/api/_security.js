import crypto from 'node:crypto';
import { pbkdf2 } from '@noble/hashes/pbkdf2.js';
import { sha256 } from '@noble/hashes/sha2.js';

export const DEFAULT_SUPABASE_URL = 'https://ggfbbmdyughnhrmyrwea.supabase.co';
export const DEFAULT_SUPABASE_ANON_KEY = 'sb_publishable_v6t5_lUSc8snoAtuntaWKQ_TBTh4nUT';

const STATIC_ALLOWED_ORIGINS = new Set([
  'https://www.spytify.stream',
  'https://spytify.stream',
  'http://tauri.localhost',
  'https://tauri.localhost',
  'tauri://localhost',
]);

const LOCAL_DEV_ORIGIN_RE = /^https?:\/\/(?:localhost|127\.0\.0\.1)(?::\d{1,5})?$/i;

const RATE_LIMIT_MAX_BUCKETS = 5000;
const rateLimitStore = new Map();

const AUTH_CACHE_MAX_ENTRIES = 500;
const SUPABASE_USER_CACHE_TTL_MS = 60_000;
const PROFILE_RESOLVE_CACHE_TTL_MS = 5 * 60_000;
const TOKEN_VERSION_CACHE_TTL_MS = 20_000;
const supabaseUserCache = new Map();
const verifiedProfileCache = new Map();
const tokenVersionCache = new Map();

export function invalidateTokenVersionCache(userId) {
  const cleanId = typeof userId === 'string' ? userId.trim() : '';
  if (cleanId) {
    tokenVersionCache.delete(cleanId);
  } else {
    tokenVersionCache.clear();
  }
}

export function getSupabaseServerConfig() {
  const url = String(
    process.env.SUPABASE_URL || process.env.VITE_SUPABASE_URL || DEFAULT_SUPABASE_URL
  )
    .trim()
    .replace(/\/+$/, '');
  const anonKey = String(
    process.env.SUPABASE_ANON_KEY || process.env.VITE_SUPABASE_ANON_KEY || DEFAULT_SUPABASE_ANON_KEY
  ).trim();
  const serviceRoleKey = String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim();
  return {
    url,
    anonKey,
    restKey: serviceRoleKey || anonKey,
  };
}

export function isJwtLikeKey(key) {
  const clean = String(key || '').trim();
  return Boolean(clean) && !clean.startsWith('sb_') && clean.split('.').length === 3;
}

export function buildSupabaseRestHeaders(apiKey, extraHeaders = {}) {
  const clean = String(apiKey || '').trim();
  const headers = {
    apikey: clean,
    ...extraHeaders,
  };
  if (isJwtLikeKey(clean)) {
    headers.Authorization = `Bearer ${clean}`;
  }
  return headers;
}

export function getSessionSecret() {
  const explicit = String(process.env.SPYTIFY_SESSION_SECRET || '').trim();
  if (explicit) return explicit;
  const fallback = String(
    process.env.LIVEKIT_API_SECRET || process.env.R2_SECRET_ACCESS_KEY || ''
  ).trim();
  if (!fallback) return '';
  // Never sign sessions with the raw LiveKit/R2 secret; derive a dedicated key
  // so a leak/rotation in one subsystem does not directly expose session tokens.
  return crypto
    .createHmac('sha256', fallback)
    .update('spytify_session_secret_v1')
    .digest('hex');
}

export function sendJson(res, statusCode, payload) {
  res.statusCode = statusCode;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify(payload));
}

export function isAllowedOrigin(origin, extraAllowedRaw = process.env.ALLOWED_ORIGINS) {
  if (typeof origin !== 'string') return false;
  const trimmed = origin.trim();
  if (!trimmed) return false;
  if (STATIC_ALLOWED_ORIGINS.has(trimmed)) return true;
  if (LOCAL_DEV_ORIGIN_RE.test(trimmed)) return true;
  if (typeof extraAllowedRaw === 'string' && extraAllowedRaw.trim()) {
    const extras = extraAllowedRaw
      .split(',')
      .map((s) => s.trim())
      .filter(Boolean);
    if (extras.includes(trimmed)) return true;
  }
  return false;
}

export function applyCors(req, res, options = {}) {
  const methods = options.methods || 'GET, POST, OPTIONS';
  const allowHeaders =
    options.allowHeaders ||
    'Content-Type, Authorization, x-spytify-client-ts, x-spytify-client-sig';

  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Vary', 'Origin');
  res.setHeader('Access-Control-Allow-Methods', methods);
  res.setHeader('Access-Control-Allow-Headers', allowHeaders);

  const rawOrigin = req?.headers?.origin;
  if (typeof rawOrigin === 'string' && rawOrigin.trim()) {
    const cleanOrigin = rawOrigin.trim();
    if (isAllowedOrigin(cleanOrigin)) {
      res.setHeader('Access-Control-Allow-Origin', cleanOrigin);
    } else {
      if (req.method === 'OPTIONS') {
        res.statusCode = 403;
        res.end();
      } else {
        sendJson(res, 403, { ok: false, error: 'Origin not allowed' });
      }
      return { allowed: false, handled: true };
    }
  }

  if (req?.method === 'OPTIONS') {
    res.statusCode = 204;
    res.end();
    return { allowed: true, handled: true };
  }

  return { allowed: true, handled: false };
}

export function isAllowedReferer(req) {
  const rawOrigin = req?.headers?.origin;
  if (typeof rawOrigin === 'string' && rawOrigin.trim()) {
    return isAllowedOrigin(rawOrigin.trim());
  }
  const rawReferer = req?.headers?.referer;
  if (typeof rawReferer === 'string' && rawReferer.trim()) {
    try {
      const parsedOrigin = new URL(rawReferer.trim()).origin;
      return isAllowedOrigin(parsedOrigin);
    } catch {
      return false;
    }
  }
  return true;
}

export function getClientIp(req) {
  const headers = req?.headers || {};
  const raw =
    // Vercel overwrites these two. Any other header can be set by the caller.
    headers['x-forwarded-for'] ||
    headers['x-real-ip'] ||
    req?.socket?.remoteAddress ||
    '';
  const first = Array.isArray(raw) ? raw[0] : String(raw).split(',')[0];
  const normalized = String(first || '').trim().slice(0, 64);
  return normalized || 'unknown';
}

/** Escapes LIKE wildcards: `_` in an email would otherwise match any character. */
export function escapeLikePattern(value) {
  return String(value ?? '').replace(/[\\%_]/g, '\\$&');
}

export function isSameEmail(a, b) {
  const clean = (value) => (typeof value === 'string' ? value.trim().toLowerCase() : '');
  return Boolean(clean(a)) && clean(a) === clean(b);
}

/**
 * True when `userId` is one of the two people named in `pair` (`idA_idB`).
 * IDs may contain `_`, so an ID that spans or splits another one is refused.
 */
export function isUserInIdPair(pair, userId) {
  if (typeof pair !== 'string' || typeof userId !== 'string') return false;
  const user = userId.trim();
  const spansTwoIds = (id) => /_usr(?:_|$)/.test(id);
  if (!user || spansTwoIds(user)) return false;
  const others = [];
  if (pair.startsWith(`${user}_`)) others.push(pair.slice(user.length + 1));
  if (pair.endsWith(`_${user}`)) others.push(pair.slice(0, -user.length - 1));
  return others.some((other) => other && !spansTwoIds(other));
}

export function rateLimitAccountKey(value) {
  const clean = String(value || '').trim().toLowerCase();
  if (!clean) return '';
  return crypto.createHash('sha256').update(clean).digest('hex').slice(0, 24);
}

export function resetRateLimiterForTests() {
  rateLimitStore.clear();
  supabaseUserCache.clear();
  verifiedProfileCache.clear();
  tokenVersionCache.clear();
}

export function checkRateLimit(req, res, options) {
  const { bucket, limit, windowMs, keySuffix = '', key = '' } = options;
  const now = Date.now();
  const ip = getClientIp(req);
  const compositeKey = key
    ? `${bucket}:${key}`
    : keySuffix
      ? `${bucket}:${ip}:${keySuffix}`
      : `${bucket}:${ip}`;

  let timestamps = rateLimitStore.get(compositeKey);
  if (timestamps) {
    timestamps = timestamps.filter((ts) => now - ts < windowMs);
    if (timestamps.length === 0) {
      rateLimitStore.delete(compositeKey);
      timestamps = undefined;
    }
  }

  if (!timestamps && rateLimitStore.size >= RATE_LIMIT_MAX_BUCKETS) {
    // Evict oldest entry when store reaches cap
    const firstKey = rateLimitStore.keys().next().value;
    if (firstKey !== undefined) {
      rateLimitStore.delete(firstKey);
    }
  }

  const currentCount = timestamps ? timestamps.length : 0;
  res.setHeader('X-RateLimit-Limit', String(limit));

  if (currentCount >= limit) {
    const oldest = timestamps[0] || now;
    const retryAfterSec = Math.max(1, Math.ceil((oldest + windowMs - now) / 1000));
    res.setHeader('X-RateLimit-Remaining', '0');
    res.setHeader('Retry-After', String(retryAfterSec));
    sendJson(res, 429, { ok: false, error: options.error || 'Too many requests' });
    return false;
  }

  const nextTimestamps = timestamps ? [...timestamps, now] : [now];
  rateLimitStore.set(compositeKey, nextTimestamps);
  res.setHeader('X-RateLimit-Remaining', String(Math.max(0, limit - nextTimestamps.length)));
  return true;
}

export async function checkDistributedRateLimit(req, res, options) {
  const upstashUrl = String(process.env.UPSTASH_REDIS_REST_URL || '').trim().replace(/\/+$/, '');
  const upstashToken = String(process.env.UPSTASH_REDIS_REST_TOKEN || '').trim();
  if (!upstashUrl || !upstashToken) {
    return checkRateLimit(req, res, options);
  }

  const { bucket, limit, windowMs, keySuffix = '', key = '', failClosed = false } = options;
  const ip = getClientIp(req);
  const compositeKey = key
    ? `rl:${bucket}:${key}`
    : keySuffix
      ? `rl:${bucket}:${ip}:${keySuffix}`
      : `rl:${bucket}:${ip}`;

  const rejectIfFailClosed = () => {
    if (failClosed) {
      sendJson(res, 503, { ok: false, error: 'Rate limiter unavailable' });
      return false;
    }
    return checkRateLimit(req, res, options);
  };

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 2500);
    const pipeRes = await fetch(`${upstashUrl}/pipeline`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${upstashToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify([
        ['INCR', compositeKey],
        ['PTTL', compositeKey],
      ]),
      signal: controller.signal,
    });
    clearTimeout(timer);

    if (!pipeRes.ok) {
      return rejectIfFailClosed();
    }

    const rawText = typeof pipeRes.text === 'function' ? await pipeRes.text().catch(() => '') : '';
    const pipeData = rawText
      ? JSON.parse(rawText)
      : (typeof pipeRes.json === 'function' ? await pipeRes.json().catch(() => null) : null);

    const count = Number(pipeData?.[0]?.result);
    let pttl = Number(pipeData?.[1]?.result);
    if (!Number.isFinite(count) || count <= 0) {
      return rejectIfFailClosed();
    }

    if (!Number.isFinite(pttl) || pttl < 0) {
      pttl = windowMs;
      await fetch(`${upstashUrl}/pexpire/${encodeURIComponent(compositeKey)}/${Math.max(1000, Math.floor(windowMs))}`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${upstashToken}` },
      }).catch(() => {});
    }

    res.setHeader('X-RateLimit-Limit', String(limit));
    if (count > limit) {
      const retryAfterSec = Math.max(1, Math.ceil(pttl / 1000));
      res.setHeader('X-RateLimit-Remaining', '0');
      res.setHeader('Retry-After', String(retryAfterSec));
      sendJson(res, 429, { ok: false, error: options.error || 'Too many requests' });
      return false;
    }

    res.setHeader('X-RateLimit-Remaining', String(Math.max(0, limit - count)));
    return true;
  } catch {
    return rejectIfFailClosed();
  }
}

/** Tài khoản này phải nhập mã 2FA khi đăng nhập. */
export function requiresLoginTwoFactor(profile) {
  return Boolean(
    profile?.two_factor_enabled &&
      profile?.two_factor_secret &&
      (profile.two_factor_scope || 'both') !== 'reset_password'
  );
}

export function timingSafeEqualStrings(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  const bufA = Buffer.from(a, 'utf8');
  const bufB = Buffer.from(b, 'utf8');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

export function computeClientAttestationSignature(secret, timestampSec, method, path) {
  const cleanSecret = String(secret || '').trim();
  const cleanTs = String(timestampSec || '').trim();
  const cleanMethod = String(method || 'POST').trim().toUpperCase();
  const cleanPath = String(path || '').trim();
  const signingInput = `${cleanTs}:${cleanMethod}:${cleanPath}`;
  return crypto.createHmac('sha256', cleanSecret).update(signingInput).digest('hex');
}

export function verifyClientAttestation(
  req,
  expectedPath,
  env = process.env,
  nowSec = Math.floor(Date.now() / 1000)
) {
  const enforce = String(env?.REQUIRE_CLIENT_ATTEST || '').trim() === '1';
  const secret = String(env?.SPYTIFY_CLIENT_ATTEST_SECRET || '').trim();
  if (!enforce || !secret) {
    return { ok: true, enforced: false };
  }

  const headers = req?.headers || {};
  const rawTs = headers['x-spytify-client-ts'] ?? headers['X-Spytify-Client-Ts'];
  const rawSig = headers['x-spytify-client-sig'] ?? headers['X-Spytify-Client-Sig'];
  const tsStr = typeof rawTs === 'string' ? rawTs.trim() : '';
  const sigStr = typeof rawSig === 'string' ? rawSig.trim().toLowerCase() : '';

  if (!/^\d{9,13}$/.test(tsStr) || !/^[0-9a-f]{64}$/.test(sigStr)) {
    return { ok: false, status: 403, error: 'Official Spytify client required' };
  }

  const tsNum = parseInt(tsStr, 10);
  if (!Number.isFinite(tsNum) || Math.abs(nowSec - tsNum) > 300) {
    return { ok: false, status: 403, error: 'Official Spytify client required' };
  }

  const expectedSig = computeClientAttestationSignature(
    secret,
    tsStr,
    req?.method || 'POST',
    expectedPath
  );
  if (!timingSafeEqualStrings(sigStr, expectedSig)) {
    return { ok: false, status: 403, error: 'Official Spytify client required' };
  }

  return { ok: true, enforced: true };
}

// Cloudflare Workers từ chối PBKDF2 có sẵn khi vượt quá số vòng này.
const NATIVE_PBKDF2_MAX_ITERATIONS = 100_000;
export const PBKDF2_ITERATIONS = NATIVE_PBKDF2_MAX_ITERATIONS;

function pbkdf2Hex(password, salt, iterations) {
  if (iterations <= NATIVE_PBKDF2_MAX_ITERATIONS) {
    return crypto.pbkdf2Sync(password, salt, iterations, 32, 'sha256').toString('hex');
  }
  // Mật khẩu lưu từ trước dùng 120.000 vòng, vẫn phải đọc được.
  return Buffer.from(pbkdf2(sha256, password, salt, { c: iterations, dkLen: 32 })).toString('hex');
}

export function isRealPasswordHash(hash) {
  if (typeof hash !== 'string') return false;
  const trimmed = hash.trim();
  return (
    /^[0-9a-f]{64}$/i.test(trimmed) ||
    /^pbkdf2_sha256\$\d{4,7}\$[0-9a-f]{64}$/i.test(trimmed)
  );
}

export function hashPasswordPbkdf2(password, salt, iterations = PBKDF2_ITERATIONS) {
  const iter = Math.max(10_000, Math.min(500_000, Math.floor(Number(iterations) || PBKDF2_ITERATIONS)));
  const hex = pbkdf2Hex(String(password ?? ''), String(salt ?? ''), iter);
  return `pbkdf2_sha256$${iter}$${hex}`;
}

export function verifyPasswordHash(password, salt, storedHash) {
  if (typeof storedHash !== 'string' || !storedHash.trim() || typeof password !== 'string') {
    return { valid: false, needsUpgrade: false };
  }
  const cleanStored = storedHash.trim();
  const pbkdf2Match = /^pbkdf2_sha256\$(\d{4,7})\$([0-9a-f]{64})$/i.exec(cleanStored);
  if (pbkdf2Match) {
    const iter = Math.max(10_000, Math.min(500_000, parseInt(pbkdf2Match[1], 10) || PBKDF2_ITERATIONS));
    const expectedHex = pbkdf2Match[2].toLowerCase();
    const computedHex = pbkdf2Hex(password, String(salt ?? ''), iter);
    const valid = timingSafeEqualStrings(computedHex.toLowerCase(), expectedHex);
    return { valid, needsUpgrade: valid && iter < PBKDF2_ITERATIONS };
  }

  if (/^[0-9a-f]{64}$/i.test(cleanStored)) {
    const legacyHex = crypto
      .createHash('sha256')
      .update(password + String(salt ?? ''))
      .digest('hex');
    const valid = timingSafeEqualStrings(legacyHex.toLowerCase(), cleanStored.toLowerCase());
    return { valid, needsUpgrade: valid };
  }

  return { valid: false, needsUpgrade: false };
}

export function signTwoFactorChallengeToken({
  userId,
  username = '',
  secret,
  ttlSec = 300,
  nowSec = Math.floor(Date.now() / 1000),
}) {
  const cleanUserId = String(userId || '').trim();
  const cleanSecret = String(secret || '').trim();
  if (!cleanUserId || !cleanSecret) {
    throw new Error('Cannot sign 2FA challenge token without userId and secret');
  }
  const payload = {
    sub: cleanUserId,
    username: String(username || '').trim().slice(0, 64),
    purpose: '2fa_login',
    iat: nowSec,
    exp: nowSec + ttlSec,
    jti: crypto.randomBytes(8).toString('hex'),
  };
  const encodedPayload = toBase64Url(JSON.stringify(payload));
  const sig = crypto
    .createHmac('sha256', cleanSecret)
    .update(`spytify_2fa_v1.${encodedPayload}`)
    .digest();
  return `spytify_2fa_v1.${encodedPayload}.${toBase64Url(sig)}`;
}

export function verifyTwoFactorChallengeToken(token, secret, nowSec = Math.floor(Date.now() / 1000)) {
  const cleanSecret = String(secret || '').trim();
  if (typeof token !== 'string' || !cleanSecret) return null;
  const parts = token.trim().split('.');
  if (parts.length !== 3 || parts[0] !== 'spytify_2fa_v1') return null;

  const [, encodedPayload, encodedSig] = parts;
  if (!encodedPayload || !encodedSig) return null;

  const expectedSig = toBase64Url(
    crypto.createHmac('sha256', cleanSecret).update(`spytify_2fa_v1.${encodedPayload}`).digest()
  );
  if (!timingSafeEqualStrings(encodedSig, expectedSig)) {
    return null;
  }

  try {
    const payload = JSON.parse(fromBase64Url(encodedPayload).toString('utf8'));
    if (!payload || payload.purpose !== '2fa_login' || typeof payload.sub !== 'string' || !payload.sub.trim()) {
      return null;
    }
    if (typeof payload.exp !== 'number' || payload.exp <= nowSec) {
      return null;
    }
    return payload;
  } catch {
    return null;
  }
}

function toBase64Url(input) {
  const buf = Buffer.isBuffer(input) ? input : Buffer.from(String(input), 'utf8');
  return buf.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function fromBase64Url(str) {
  const padded = String(str).replace(/-/g, '+').replace(/_/g, '/');
  const padLen = (4 - (padded.length % 4)) % 4;
  return Buffer.from(padded + '='.repeat(padLen), 'base64');
}

export function signSpytifySessionToken({
  userId,
  username = '',
  tokenVersion = 1,
  secret,
  ttlSec = 30 * 24 * 3600,
  nowSec = Math.floor(Date.now() / 1000),
}) {
  const cleanUserId = String(userId || '').trim();
  const cleanSecret = String(secret || '').trim();
  if (!cleanUserId || !cleanSecret) {
    throw new Error('Cannot sign Spytify session token without userId and secret');
  }
  const safeVersion = Math.max(1, Math.floor(Number(tokenVersion) || 1));
  const payload = {
    sub: cleanUserId,
    username: String(username || '').trim().slice(0, 64),
    ver: safeVersion,
    iat: nowSec,
    exp: nowSec + ttlSec,
    jti: crypto.randomBytes(8).toString('hex'),
  };
  const encodedPayload = toBase64Url(JSON.stringify(payload));
  const sig = crypto
    .createHmac('sha256', cleanSecret)
    .update(`spytify_v1.${encodedPayload}`)
    .digest();
  return `spytify_v1.${encodedPayload}.${toBase64Url(sig)}`;
}

export function verifySpytifySessionToken(token, secret, nowSec = Math.floor(Date.now() / 1000)) {
  const cleanSecret = String(secret || '').trim();
  if (typeof token !== 'string' || !cleanSecret) return null;
  const parts = token.trim().split('.');
  if (parts.length !== 3 || parts[0] !== 'spytify_v1') return null;

  const [, encodedPayload, encodedSig] = parts;
  if (!encodedPayload || !encodedSig) return null;

  const expectedSig = toBase64Url(
    crypto.createHmac('sha256', cleanSecret).update(`spytify_v1.${encodedPayload}`).digest()
  );
  if (!timingSafeEqualStrings(encodedSig, expectedSig)) {
    return null;
  }

  try {
    const payload = JSON.parse(fromBase64Url(encodedPayload).toString('utf8'));
    if (!payload || typeof payload.sub !== 'string' || !payload.sub.trim()) {
      return null;
    }
    if (typeof payload.exp !== 'number' || payload.exp <= nowSec) {
      return null;
    }
    return payload;
  } catch {
    return null;
  }
}

async function verifyTokenVersionAgainstDb(userId, tokenVer) {
  const { url, restKey } = getSupabaseServerConfig();
  const serviceRoleKey = String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim();
  if (!url || !serviceRoleKey || !userId) {
    return { ok: true };
  }

  const now = Date.now();
  const cached = tokenVersionCache.get(userId);
  let dbVersion = null;

  if (cached && cached.expiresAt > now) {
    dbVersion = cached.version;
  } else {
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 3500);
      const res = await fetch(
        `${url}/rest/v1/spytify_profiles?select=token_version&id=eq.${encodeURIComponent(userId)}&limit=1`,
        {
          method: 'GET',
          headers: buildSupabaseRestHeaders(restKey),
          signal: controller.signal,
        }
      );
      clearTimeout(timer);
      if (res.ok) {
        const rawText = typeof res.text === 'function' ? await res.text().catch(() => '') : '';
        const rows = rawText
          ? JSON.parse(rawText)
          : (typeof res.json === 'function' ? await res.json().catch(() => null) : null);
        const row = Array.isArray(rows) ? rows[0] : null;
        if (row && typeof row.token_version === 'number' && Number.isFinite(row.token_version)) {
          dbVersion = row.token_version;
          if (tokenVersionCache.size >= AUTH_CACHE_MAX_ENTRIES) {
            const oldestKey = tokenVersionCache.keys().next().value;
            if (oldestKey !== undefined) tokenVersionCache.delete(oldestKey);
          }
          tokenVersionCache.set(userId, {
            expiresAt: now + TOKEN_VERSION_CACHE_TTL_MS,
            version: dbVersion,
          });
        }
      } else {
        return { ok: false };
      }
    } catch {
      return { ok: false };
    }
  }

  if (typeof dbVersion === 'number' && Number.isFinite(dbVersion)) {
    const parsedVer = Number.isFinite(Number(tokenVer)) ? Number(tokenVer) : 1;
    if (parsedVer < dbVersion) {
      return { ok: false };
    }
  }
  return { ok: true };
}

export async function authenticateApiCaller(req) {
  const rawAuth = req?.headers?.authorization || req?.headers?.Authorization;
  if (typeof rawAuth !== 'string') {
    return { ok: false, status: 401, error: 'Missing Authorization Bearer token' };
  }
  const match = /^Bearer\s+(.+)$/i.exec(rawAuth.trim());
  const token = match?.[1]?.trim();
  if (!token) {
    return { ok: false, status: 401, error: 'Missing Authorization Bearer token' };
  }

  if (token.startsWith('spytify_v1.')) {
    const secret = getSessionSecret();
    const payload = verifySpytifySessionToken(token, secret);
    if (!payload) {
      return { ok: false, status: 401, error: 'Invalid or expired authentication token' };
    }
    const cleanUid = payload.sub.trim();
    const verCheck = await verifyTokenVersionAgainstDb(cleanUid, payload.ver);
    if (!verCheck.ok) {
      return { ok: false, status: 401, error: 'Session revoked. Please sign in again.' };
    }
    return {
      ok: true,
      authType: 'spytify_session',
      userId: cleanUid,
      username: payload.username || '',
      tokenVersion: Math.max(1, Math.floor(Number(payload.ver) || 1)),
    };
  }

  const tokenHash = crypto.createHash('sha256').update(token).digest('hex');
  const now = Date.now();
  const cached = supabaseUserCache.get(tokenHash);
  if (cached && cached.expiresAt > now) {
    return cached.value;
  }

  const { url, anonKey, restKey } = getSupabaseServerConfig();
  const candidateKeys = Array.from(
    new Set([anonKey, restKey, DEFAULT_SUPABASE_ANON_KEY].filter(Boolean))
  );
  if (!url || candidateKeys.length === 0) {
    return { ok: false, status: 401, error: 'Invalid or expired authentication token' };
  }

  try {
    let user = null;
    for (const candidateKey of candidateKeys) {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 5000);
      try {
        const res = await fetch(`${url}/auth/v1/user`, {
          method: 'GET',
          headers: {
            apikey: candidateKey,
            Authorization: `Bearer ${token}`,
          },
          signal: controller.signal,
        });
        if (!res.ok) {
          continue;
        }
        const parsed = await res.json();
        if (parsed && typeof parsed.id === 'string' && parsed.id.trim()) {
          user = parsed;
          break;
        }
      } finally {
        clearTimeout(timer);
      }
    }

    if (!user) {
      return { ok: false, status: 401, error: 'Invalid or expired authentication token' };
    }

    const authResult = {
      ok: true,
      authType: 'supabase',
      userId: user.id.trim(),
      email: typeof user.email === 'string' ? user.email.trim().toLowerCase() : '',
      emailVerified: Boolean(
        user.email_confirmed_at ||
          user.confirmed_at ||
          user.email_verified ||
          (Array.isArray(user.identities) &&
            user.identities.some((identity) => identity?.provider === 'google'))
      ),
      googleId: user.id.trim(),
    };

    if (supabaseUserCache.size >= AUTH_CACHE_MAX_ENTRIES) {
      const oldestKey = supabaseUserCache.keys().next().value;
      if (oldestKey !== undefined) supabaseUserCache.delete(oldestKey);
    }
    supabaseUserCache.set(tokenHash, {
      expiresAt: now + SUPABASE_USER_CACHE_TTL_MS,
      value: authResult,
    });

    return authResult;
  } catch {
    return { ok: false, status: 401, error: 'Invalid or expired authentication token' };
  }
}

export async function resolveVerifiedSpytifyUserId(auth, requestedId = '') {
  if (!auth?.ok) return '';
  if (auth.authType === 'spytify_session') {
    return auth.userId;
  }

  const cleanRequested = typeof requestedId === 'string' ? requestedId.trim() : '';
  const cacheKey = `${auth.googleId}|${auth.email || ''}`;
  const now = Date.now();
  let ownedIds = null;

  const cached = verifiedProfileCache.get(cacheKey);
  if (cached && cached.expiresAt > now) {
    ownedIds = cached.ids;
  } else {
    const { url, restKey } = getSupabaseServerConfig();
    const filters = [];
    if (auth.googleId) {
      filters.push(`google_id.eq.${encodeURIComponent(auth.googleId)}`);
    }
    const verifiedEmail = auth.emailVerified === true ? auth.email : '';
    if (verifiedEmail) {
      const quoted = escapeLikePattern(verifiedEmail).replace(/[\\"]/g, '\\$&');
      filters.push(`email.ilike.${encodeURIComponent(`"${quoted}"`)}`);
    }

    if (url && restKey && filters.length > 0) {
      try {
        const query = (columns) =>
          fetch(`${url}/rest/v1/spytify_profiles?select=${columns}&or=(${filters.join(',')})&limit=10`, {
            method: 'GET',
            headers: buildSupabaseRestHeaders(restKey),
            signal: AbortSignal.timeout(5000),
          });
        const columns = 'id,email,google_id,two_factor_enabled,two_factor_secret,two_factor_scope';
        let res = await query(`${columns},suspended_until`);
        // Cơ sở dữ liệu chưa chạy SQL Premium thì chưa có cột khóa tài khoản.
        if (res.status === 400) res = await query(columns);
        if (res.ok) {
          const rows = await res.json();
          if (Array.isArray(rows)) {
            const owned = rows.filter(
              (row) =>
                (auth.googleId && row?.google_id === auth.googleId) ||
                isSameEmail(row?.email, verifiedEmail)
            );
            // Phiên Google hoặc email chưa qua bước 2FA, nên không dùng được
            // cho tài khoản bật 2FA; sau khi nhập mã, app nhận phiên Spytify.
            if (owned.some(requiresLoginTwoFactor)) return '';
            if (owned.some((row) => Date.parse(row?.suspended_until) > now)) return '';
            ownedIds = owned
              .map((row) => (typeof row?.id === 'string' ? row.id.trim() : ''))
              .filter(Boolean);
          }
        }
      } catch {}
    }

    if (!Array.isArray(ownedIds)) {
      ownedIds = [];
    }
    if (verifiedProfileCache.size >= AUTH_CACHE_MAX_ENTRIES) {
      const oldestKey = verifiedProfileCache.keys().next().value;
      if (oldestKey !== undefined) verifiedProfileCache.delete(oldestKey);
    }
    verifiedProfileCache.set(cacheKey, {
      expiresAt: now + PROFILE_RESOLVE_CACHE_TTL_MS,
      ids: ownedIds,
    });
  }

  if (cleanRequested && (ownedIds.includes(cleanRequested) || cleanRequested === auth.userId)) {
    return cleanRequested;
  }
  return ownedIds[0] || auth.userId;
}

export function signLiveKitJwt({
  apiKey,
  apiSecret,
  identity,
  name,
  roomName,
  ttlSec = 3600,
  nowSec = Math.floor(Date.now() / 1000),
}) {
  const cleanKey = String(apiKey || '').trim();
  const cleanSecret = String(apiSecret || '').trim();
  const cleanIdentity = String(identity || '').trim();
  const cleanRoom = String(roomName || '').trim();
  if (!cleanKey || !cleanSecret || !cleanIdentity || !cleanRoom) {
    throw new Error('Missing required fields to sign LiveKit JWT');
  }

  const header = { alg: 'HS256', typ: 'JWT' };
  const payload = {
    iss: cleanKey,
    sub: cleanIdentity,
    name: String(name || cleanIdentity).trim().slice(0, 64) || cleanIdentity,
    nbf: nowSec - 5,
    exp: nowSec + ttlSec,
    jti: crypto.randomUUID(),
    video: {
      room: cleanRoom,
      roomJoin: true,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    },
  };

  const signingInput = `${toBase64Url(JSON.stringify(header))}.${toBase64Url(JSON.stringify(payload))}`;
  const sig = crypto.createHmac('sha256', cleanSecret).update(signingInput).digest();
  return `${signingInput}.${toBase64Url(sig)}`;
}

export async function readJsonBody(req, maxBytes = 64 * 1024) {
  if (req?.body && typeof req.body === 'object' && !Buffer.isBuffer(req.body)) {
    return req.body;
  }
  if (typeof req?.body === 'string') {
    if (Buffer.byteLength(req.body, 'utf8') > maxBytes) {
      throw new Error('Payload too large');
    }
    return req.body ? JSON.parse(req.body) : {};
  }
  const chunks = [];
  let totalBytes = 0;
  for await (const chunk of req) {
    const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    totalBytes += buf.length;
    if (totalBytes > maxBytes) {
      throw new Error('Payload too large');
    }
    chunks.push(buf);
  }
  const raw = Buffer.concat(chunks).toString('utf8');
  return raw ? JSON.parse(raw) : {};
}
