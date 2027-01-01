import crypto from 'node:crypto';
import { sendOtp } from './_otp.js';
import { isAdminMember } from './_admin-access.js';
import { isAuthorizedAdminProfile } from './admin-config.js';
import {
  applyCors,
  authenticateApiCaller,
  buildSupabaseRestHeaders,
  checkDistributedRateLimit,
  escapeLikePattern,
  getSessionSecret,
  getSupabaseServerConfig,
  hashPasswordPbkdf2,
  invalidateTokenVersionCache,
  isRealPasswordHash,
  isSameEmail,
  rateLimitAccountKey,
  readJsonBody,
  requiresLoginTwoFactor,
  resolveVerifiedSpytifyUserId,
  sendJson,
  signSpytifySessionToken,
  signTwoFactorChallengeToken,
  timingSafeEqualStrings,
  verifyClientAttestation,
  verifyPasswordHash,
  verifyTwoFactorChallengeToken,
} from './_security.js';
import {
  isSuspended,
  loadAiSettings,
  loadEntitlements,
  resolveEntitlements,
  suspendedPayload,
} from './_entitlements.js';

const MAX_BODY_BYTES = 128 * 1024;
const SESSION_TTL_SEC = 30 * 24 * 3600;
const BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

export const OFFICIAL_SPYTIFY_EMAIL = 'spytifycorp@gmail.com';
export const OFFICIAL_SPYTIFY_USERNAME = 'spytify';
export const OFFICIAL_SPYTIFY_DISPLAY_NAME = 'Spytify Administration';
export const RESERVED_USERNAMES = new Set([
  'google_user',
  'user',
  'guest',
  'anonymous',
  'unknown',
  'null',
  'undefined',
  'admin',
  'spytify',
  'spytifycorp',
  'spyjam',
  'anhdangtutien',
]);

export const DEFAULT_PROTECTED_ADMIN_EMAILS = [
  OFFICIAL_SPYTIFY_EMAIL,
  'lenguyenminhtriet2077@gmail.com',
];

export function isProtectedAdminEmail(email, env = process.env) {
  const cleanEmail = String(email || '').trim().toLowerCase();
  if (!cleanEmail) return false;
  const rawEmails = String(env?.SPYTIFY_ADMIN_EMAILS || '').trim();
  const allowed = new Set(
    (rawEmails ? rawEmails.split(',') : DEFAULT_PROTECTED_ADMIN_EMAILS)
      .map((value) => value.trim().toLowerCase())
      .filter(Boolean)
  );
  return allowed.has(cleanEmail);
}

export function isReservedUsernameForEmail(username, email) {
  const cleanUser = String(username || '').trim().replace(/^@+/, '').toLowerCase();
  const cleanEmail = String(email || '').trim().toLowerCase();
  if (cleanUser === OFFICIAL_SPYTIFY_USERNAME && cleanEmail === OFFICIAL_SPYTIFY_EMAIL) {
    return false;
  }
  return RESERVED_USERNAMES.has(cleanUser);
}

const RESERVED_DISPLAY_COMPACT = new Set([
  'spytifyadministration',
  'spytifyadmin',
  'spytifyofficial',
  'spytifysupport',
  'spytifyteam',
  'spytifystaff',
  'spytifysystem',
  'spytify',
]);

export function normalizeDisplayNameForCheck(displayName) {
  return String(displayName || '')
    .normalize('NFKC')
    .replace(/\p{Cf}|\p{Cc}/gu, '')
    .replace(/\s+/g, ' ')
    .trim()
    .toLowerCase();
}

export function isReservedDisplayNameForEmail(displayName, email) {
  const cleanEmail = String(email || '').trim().toLowerCase();
  if (cleanEmail === OFFICIAL_SPYTIFY_EMAIL) {
    return false;
  }
  const normalized = normalizeDisplayNameForCheck(displayName);
  if (!normalized) return false;
  const compact = normalized.replace(/[^a-z0-9]/g, '');
  return RESERVED_DISPLAY_COMPACT.has(compact);
}

export { isRealPasswordHash };

const GIFT_CODE_ERRORS = {
  CODE_INVALID: 'Mã không đúng hoặc đã bị thu hồi.',
  CODE_EXPIRED: 'Mã đã hết hạn.',
  CODE_EXHAUSTED: 'Mã đã hết lượt dùng.',
  CODE_ALREADY_USED: 'Tài khoản này đã dùng mã đó rồi.',
  ALREADY_LIFETIME: 'Tài khoản đã có Premium vĩnh viễn.',
};

// Gói và hạn dùng cố ý không nằm trong hai danh sách dưới: chúng đi riêng trong
// `entitlements`, chỉ trả cho chính chủ.
const PUBLIC_PROFILE_FIELDS = [
  'id',
  'username',
  'display_name',
  'avatar',
  'banner',
  'banner_color',
  'bio',
  'thought',
  'accent_color',
  'theme_mode',
  'language',
  'updated_at',
];

const WRITABLE_PUBLIC_PROFILE_FIELDS = [
  'username',
  'display_name',
  'avatar',
  'banner',
  'banner_color',
  'bio',
  'thought',
  'accent_color',
  'theme_mode',
  'language',
];

// Exported for backwards test compatibility with _security.js isRealPasswordHash
export function hashPasswordSha256(password, salt) {
  return crypto
    .createHash('sha256')
    .update(String(password) + String(salt))
    .digest('hex');
}

export function generateDeterministicUserId(identifier) {
  const clean = String(identifier || '').trim().toLowerCase();
  const hex = crypto
    .createHash('sha256')
    .update(`spytify_user_id_v2:${clean}`)
    .digest('hex');
  return `usr_${hex.slice(0, 18)}`;
}

export function sanitizePublicProfile(row) {
  if (!row || typeof row !== 'object') return null;
  const clean = {};
  for (const field of PUBLIC_PROFILE_FIELDS) {
    if (row[field] !== undefined) {
      clean[field] = row[field];
    }
  }
  return clean;
}

export function maskEmail(email) {
  if (typeof email !== 'string' || !email.includes('@')) return '';
  const [local, domain] = email.trim().split('@');
  if (!local || !domain) return '';
  const visible = local.slice(0, Math.min(2, local.length));
  return `${visible}***@${domain}`;
}

function decodeBase32(secret) {
  const cleaned = String(secret || '')
    .toUpperCase()
    .replace(/[^A-Z2-7]/g, '');
  if (!cleaned) return null;

  let bits = 0;
  let value = 0;
  const bytes = [];
  for (let i = 0; i < cleaned.length; i++) {
    const idx = BASE32_ALPHABET.indexOf(cleaned[i]);
    if (idx === -1) return null;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Buffer.from(bytes);
}

export function generateTotpSecret() {
  return Array.from(crypto.randomBytes(32), (b) => BASE32_ALPHABET[b % 32]).join('');
}

export function verifyTotpCode(secretBase32, code, nowMs = Date.now()) {
  const cleanCode = String(code || '').replace(/\s+/g, '');
  if (!/^\d{6}$/.test(cleanCode)) return false;

  const key = decodeBase32(secretBase32);
  if (!key || key.length === 0) return false;

  const currentStep = Math.floor(nowMs / 1000 / 30);
  for (let offset = -1; offset <= 1; offset++) {
    const step = currentStep + offset;
    if (step < 0) continue;
    const counter = Buffer.alloc(8);
    counter.writeBigUInt64BE(BigInt(step));
    const hmac = crypto.createHmac('sha1', key).update(counter).digest();
    const truncOffset = hmac[hmac.length - 1] & 0x0f;
    const binary =
      ((hmac[truncOffset] & 0x7f) << 24) |
      ((hmac[truncOffset + 1] & 0xff) << 16) |
      ((hmac[truncOffset + 2] & 0xff) << 8) |
      (hmac[truncOffset + 3] & 0xff);
    const otp = String(binary % 1_000_000).padStart(6, '0');
    if (timingSafeEqualStrings(otp, cleanCode)) {
      return true;
    }
  }
  return false;
}

function mintOptionalSessionToken(userId, username = '', tokenVersion = 1) {
  const secret = getSessionSecret();
  if (!secret || !userId) return null;
  try {
    return signSpytifySessionToken({
      userId,
      username,
      tokenVersion,
      secret,
      ttlSec: SESSION_TTL_SEC,
    });
  } catch {
    return null;
  }
}

async function patchProfileWithTokenVersionFallback(userId, fields, prefer) {
  let res = await supabaseServiceFetch(
    `spytify_profiles?id=eq.${encodeURIComponent(userId)}`,
    {
      method: 'PATCH',
      ...(prefer ? { prefer } : {}),
      body: fields,
    }
  );
  if (
    !res.ok &&
    Object.prototype.hasOwnProperty.call(fields, 'token_version') &&
    String(res.rawText || '').includes('token_version')
  ) {
    const { token_version: _omitVer, ...fallbackFields } = fields;
    res = await supabaseServiceFetch(
      `spytify_profiles?id=eq.${encodeURIComponent(userId)}`,
      {
        method: 'PATCH',
        ...(prefer ? { prefer } : {}),
        body: fallbackFields,
      }
    );
  }
  return res;
}

async function supabaseServiceFetch(path, { method = 'GET', body, prefer } = {}) {
  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const { url } = getSupabaseServerConfig();
  if (!serviceRoleKey || !url) {
    throw new Error('SUPABASE_SERVICE_ROLE_KEY is missing');
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 7000);
  try {
    const headers = buildSupabaseRestHeaders(serviceRoleKey, {
      'Content-Type': 'application/json',
      ...(prefer ? { Prefer: prefer } : {}),
    });
    const res = await fetch(`${url}/rest/v1/${path}`, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
      signal: controller.signal,
    });
    const text = await res.text().catch(() => '');
    let json = null;
    try {
      json = text ? JSON.parse(text) : null;
    } catch {}
    return { ok: res.ok, status: res.status, data: json, rawText: text };
  } finally {
    clearTimeout(timer);
  }
}

async function entitlementsOf(profile) {
  return resolveEntitlements(profile, { aiSettings: await loadAiSettings() });
}

async function findProfileById(userId) {
  const cleanId = String(userId || '').trim();
  if (!cleanId) return null;
  const res = await supabaseServiceFetch(
    `spytify_profiles?select=*&id=eq.${encodeURIComponent(cleanId)}&limit=1`
  );
  if (!res.ok || !Array.isArray(res.data)) return null;
  return res.data[0] || null;
}

async function findProfileByIdentifier(identifier) {
  const raw = String(identifier || '').trim().toLowerCase();
  if (!raw || raw.length > 160 || /[,()*%\\\s]/.test(raw)) return null;
  const isEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(raw);
  if (isEmail) {
    const res = await supabaseServiceFetch(
      `spytify_profiles?select=*&email=ilike.${encodeURIComponent(escapeLikePattern(raw))}&limit=1`
    );
    if (!res.ok || !Array.isArray(res.data)) return null;
    return res.data[0] || null;
  }
  const cleanUsername = raw.replace(/^@+/, '');
  if (!/^[a-z0-9._-]{1,64}$/.test(cleanUsername)) return null;
  const res = await supabaseServiceFetch(
    `spytify_profiles?select=*&username=ilike.${encodeURIComponent(escapeLikePattern(cleanUsername))}&limit=1`
  );
  if (!res.ok || !Array.isArray(res.data)) return null;
  return res.data[0] || null;
}

function isCustomOrR2Avatar(avatar) {
  return (
    typeof avatar === 'string' &&
    (avatar.startsWith('data:image/') || avatar.includes('r2.cloudflarestorage.com') || avatar.includes('cdn.spytify.stream'))
  );
}

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization, x-spytify-client-ts, x-spytify-client-sig',
  });
  if (cors.handled) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  // vercel.json chuyển /api/otp vào đây. App gọi đường dẫn này không kèm chữ ký máy.
  const isOtpRoute = req?.query?.route === 'otp';

  const attest = isOtpRoute ? { ok: true } : verifyClientAttestation(req, '/api/account');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  if (!serviceRoleKey) {
    return sendJson(res, 503, {
      ok: false,
      configured: false,
      error: 'Account service requires SUPABASE_SERVICE_ROLE_KEY',
    });
  }

  res.setHeader('Cache-Control', 'no-store');

  let body;
  try {
    body = await readJsonBody(req, MAX_BODY_BYTES);
  } catch (err) {
    const isTooLarge = err?.message === 'Payload too large';
    return sendJson(res, isTooLarge ? 413 : 400, {
      ok: false,
      error: isTooLarge ? 'Request body too large' : 'Invalid JSON body',
    });
  }

  const action = typeof body?.action === 'string' ? body.action.trim() : '';

  try {
    if (isOtpRoute) return await sendOtp(req, res, body, findProfileByIdentifier);

    if (action === 'login') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_login', limit: 10, windowMs: 60_000, failClosed: true }))) {
        return;
      }
      const identifier = typeof body?.identifier === 'string' ? body.identifier.trim() : '';
      const password = typeof body?.password === 'string' ? body.password : '';
      if (!identifier || !password) {
        return sendJson(res, 400, { ok: false, error: 'Identifier and password are required' });
      }
      const loginAccountKey = rateLimitAccountKey(identifier);
      if (
        loginAccountKey &&
        !(await checkDistributedRateLimit(req, res, {
          bucket: 'acct_login_user',
          limit: 5,
          windowMs: 10 * 60_000,
          key: loginAccountKey,
          failClosed: true,
        }))
      ) {
        return;
      }

      const profile = await findProfileByIdentifier(identifier);
      if (!profile || !profile.password_hash || !profile.salt) {
        return sendJson(res, 401, { ok: false, error: 'Invalid credentials' });
      }
      const { valid, needsUpgrade } = verifyPasswordHash(password, profile.salt, profile.password_hash);
      if (!valid) {
        return sendJson(res, 401, { ok: false, error: 'Invalid credentials' });
      }

      if (isSuspended(profile)) return sendJson(res, 403, suspendedPayload(profile));

      if (needsUpgrade) {
        const upgradedHash = hashPasswordPbkdf2(password, profile.salt);
        await supabaseServiceFetch(
          `spytify_profiles?id=eq.${encodeURIComponent(profile.id)}`,
          {
            method: 'PATCH',
            body: { password_hash: upgradedHash, updated_at: new Date().toISOString() },
          }
        ).catch(() => {});
      }

      const twoFactorEnabled = Boolean(profile.two_factor_enabled && profile.two_factor_secret);
      const twoFactorScope = profile.two_factor_scope || 'both';
      const requiresLogin2fa = requiresLoginTwoFactor(profile);
      const suppliedTotp = typeof body?.totpCode === 'string' ? body.totpCode.trim() : '';

      if (requiresLogin2fa) {
        if (suppliedTotp && verifyTotpCode(profile.two_factor_secret, suppliedTotp)) {
          const token = mintOptionalSessionToken(
            profile.id,
            profile.username || '',
            Number(profile?.token_version) || 1
          );
          return sendJson(res, 200, {
            ok: true,
            profile: sanitizePublicProfile(profile),
            email: profile.email || null,
            twoFactorEnabled: true,
            twoFactorScope,
            requires2fa: false,
            token,
            entitlements: await entitlementsOf(profile),
          });
        }

        const secret = getSessionSecret();
        const twoFactorChallengeToken =
          secret && profile.id
            ? signTwoFactorChallengeToken({
                userId: profile.id,
                username: profile.username || '',
                secret,
              })
            : null;
        return sendJson(res, 200, {
          ok: true,
          profile: sanitizePublicProfile(profile),
          email: profile.email || null,
          twoFactorEnabled: true,
          twoFactorScope,
          requires2fa: true,
          twoFactorChallengeToken,
          token: null,
        });
      }

      const token = mintOptionalSessionToken(
        profile.id,
        profile.username || '',
        Number(profile?.token_version) || 1
      );
      return sendJson(res, 200, {
        ok: true,
        profile: sanitizePublicProfile(profile),
        email: profile.email || null,
        twoFactorEnabled,
        twoFactorScope,
        requires2fa: false,
        token,
        entitlements: await entitlementsOf(profile),
      });
    }

    if (action === 'register') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_reg', limit: 8, windowMs: 60_000, failClosed: true }))) {
        return;
      }
      const rawUsername = typeof body?.username === 'string' ? body.username.trim().toLowerCase().replace(/^@+/, '') : '';
      if (!/^[a-z0-9._-]{2,32}$/.test(rawUsername)) {
        return sendJson(res, 400, { ok: false, error: 'Username không hợp lệ (2–32 ký tự chữ, số, ., _, -).' });
      }
      const rawEmailInput = typeof body?.email === 'string' ? body.email.trim().toLowerCase() : '';
      if (rawEmailInput && (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(rawEmailInput) || /[,()*%\\\s]/.test(rawEmailInput))) {
        return sendJson(res, 400, { ok: false, error: 'Email không hợp lệ.' });
      }
      const rawEmail = rawEmailInput || null;
      if (isReservedUsernameForEmail(rawUsername, rawEmail)) {
        return sendJson(res, 403, { ok: false, error: 'Username này thuộc hệ thống Spytify và không thể đăng ký.' });
      }
      if (isProtectedAdminEmail(rawEmail)) {
        return sendJson(res, 403, {
          ok: false,
          error: 'Email này thuộc hệ thống Spytify và không thể đăng ký bằng mật khẩu.',
        });
      }
      const registerAccountKey = rateLimitAccountKey(rawEmail || rawUsername);
      if (
        registerAccountKey &&
        !(await checkDistributedRateLimit(req, res, {
          bucket: 'acct_reg_user',
          limit: 3,
          windowMs: 60 * 60_000,
          key: registerAccountKey,
          failClosed: true,
        }))
      ) {
        return;
      }
      const displayName = typeof body?.displayName === 'string' && body.displayName.trim()
        ? body.displayName.trim().slice(0, 64)
        : rawUsername;
      if (isReservedDisplayNameForEmail(displayName, rawEmail)) {
        return sendJson(res, 403, {
          ok: false,
          error: 'Tên hiển thị này thuộc hệ thống Spytify và không thể sử dụng.',
        });
      }
      const rawPassword = typeof body?.password === 'string' ? body.password : '';

      let salt = typeof body?.salt === 'string' ? body.salt.trim() : '';
      let passwordHash = typeof body?.passwordHash === 'string' ? body.passwordHash.trim() : '';
      if (rawPassword) {
        if (rawPassword.length < 6) {
          return sendJson(res, 400, { ok: false, error: 'Password must be at least 6 characters' });
        }
        salt = crypto.randomUUID();
        passwordHash = hashPasswordPbkdf2(rawPassword, salt);
      }

      if (!isRealPasswordHash(passwordHash) || !salt || salt.length > 128) {
        return sendJson(res, 400, { ok: false, error: 'Missing or invalid registration password credentials' });
      }

      const rawIdInput = typeof body?.id === 'string' ? body.id.trim() : '';
      if (rawIdInput && !/^usr_[a-zA-Z0-9-]{6,64}$/.test(rawIdInput)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid user ID format' });
      }
      const userId = rawIdInput || generateDeterministicUserId(rawEmail || rawUsername);

      const existing = await findProfileById(userId);
      if (existing) {
        return sendJson(res, 409, { ok: false, error: 'Tài khoản đã tồn tại.' });
      }

      const byUsernameRes = await supabaseServiceFetch(
        `spytify_profiles?select=id&username=ilike.${encodeURIComponent(escapeLikePattern(rawUsername))}&limit=1`
      );
      if (!byUsernameRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to validate username availability' });
      }
      if (Array.isArray(byUsernameRes.data) && byUsernameRes.data[0]) {
        return sendJson(res, 409, { ok: false, error: 'Username đã có người sử dụng. Vui lòng chọn tên khác.' });
      }

      if (rawEmail) {
        const byEmailRes = await supabaseServiceFetch(
          `spytify_profiles?select=id&email=ilike.${encodeURIComponent(escapeLikePattern(rawEmail))}&limit=1`
        );
        if (!byEmailRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to validate email availability' });
        }
        if (Array.isArray(byEmailRes.data) && byEmailRes.data[0]) {
          return sendJson(res, 409, { ok: false, error: 'Email đã được sử dụng cho tài khoản khác.' });
        }
      }

      const payload = {
        id: userId,
        username: rawUsername,
        display_name: displayName,
        email: rawEmail,
        password_hash: passwordHash,
        salt,
        google_id: null,
        avatar: typeof body?.avatar === 'string' && body.avatar.trim() ? body.avatar.trim() : null,
        updated_at: new Date().toISOString(),
      };

      const insertRes = await supabaseServiceFetch('spytify_profiles', {
        method: 'POST',
        prefer: 'return=representation',
        body: payload,
      });
      if (!insertRes.ok) {
        if (insertRes.status === 409) {
          return sendJson(res, 409, { ok: false, error: 'Tài khoản đã tồn tại.' });
        }
        return sendJson(res, 502, { ok: false, error: 'Failed to register profile' });
      }

      const saved = Array.isArray(insertRes.data) && insertRes.data[0] ? insertRes.data[0] : payload;
      const token = mintOptionalSessionToken(
        saved.id,
        saved.username || rawUsername,
        Number(saved?.token_version) || 1
      );
      return sendJson(res, 200, {
        ok: true,
        profile: sanitizePublicProfile(saved),
        token,
      });
    }

    if (action === 'google_login') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_google', limit: 15, windowMs: 60_000, failClosed: true }))) {
        return;
      }
      const auth = await authenticateApiCaller(req);
      if (!auth.ok || auth.authType !== 'supabase' || !auth.email || auth.emailVerified !== true) {
        return sendJson(res, 401, {
          ok: false,
          error: 'Verified Supabase/Google email session token required',
        });
      }

      const cleanEmail = auth.email;
      const googleId = auth.googleId;
      const googleAccountKey = rateLimitAccountKey(cleanEmail);
      if (
        googleAccountKey &&
        !(await checkDistributedRateLimit(req, res, {
          bucket: 'acct_google_user',
          limit: 10,
          windowMs: 60 * 60_000,
          key: googleAccountKey,
          failClosed: true,
        }))
      ) {
        return;
      }
      const requestedGoogleName =
        typeof body?.displayName === 'string' ? body.displayName.trim().slice(0, 64) : '';
      const emailPrefixName = (cleanEmail.split('@')[0] || '').trim().slice(0, 64);
      const safeGoogleName =
        requestedGoogleName && !isReservedDisplayNameForEmail(requestedGoogleName, cleanEmail)
          ? requestedGoogleName
          : '';
      const safeEmailName =
        emailPrefixName && !isReservedDisplayNameForEmail(emailPrefixName, cleanEmail)
          ? emailPrefixName
          : '';
      const fallbackName = safeGoogleName || safeEmailName || 'Google User';
      const incomingAvatar =
        typeof body?.avatar === 'string' && body.avatar.trim() ? body.avatar.trim() : null;

      let profile = null;
      const byGoogleRes = await supabaseServiceFetch(
        `spytify_profiles?select=*&google_id=eq.${encodeURIComponent(googleId)}&limit=1`
      );
      if (byGoogleRes.ok && Array.isArray(byGoogleRes.data) && byGoogleRes.data[0]) {
        profile = byGoogleRes.data[0];
      } else {
        const byEmailRes = await supabaseServiceFetch(
          `spytify_profiles?select=*&email=ilike.${encodeURIComponent(escapeLikePattern(cleanEmail))}&limit=1`
        );
        if (byEmailRes.ok && isSameEmail(byEmailRes.data?.[0]?.email, cleanEmail)) {
          profile = byEmailRes.data[0];
        }
      }

      const deterministicUserId = generateDeterministicUserId(cleanEmail);
      if (!profile) {
        // A password registration may have pre-created this deterministic ID
        // with a different email. Claim it instead of merge-overwriting it,
        // otherwise the old claimant could keep a valid session token.
        const byIdRes = await supabaseServiceFetch(
          `spytify_profiles?select=*&id=eq.${encodeURIComponent(deterministicUserId)}&limit=1`
        );
        if (byIdRes.ok && Array.isArray(byIdRes.data) && byIdRes.data[0]) {
          profile = byIdRes.data[0];
        }
      }

      if (isSuspended(profile)) return sendJson(res, 403, suspendedPayload(profile));

      if (requiresLoginTwoFactor(profile)) {
        const secret = getSessionSecret();
        if (!secret) return sendJson(res, 503, { ok: false, error: '2FA is not available right now' });
        return sendJson(res, 403, {
          ok: false,
          requires2fa: true,
          error: '2FA verification required',
          email: profile.email || cleanEmail,
          profile: sanitizePublicProfile(profile),
          twoFactorChallengeToken: signTwoFactorChallengeToken({
            userId: profile.id,
            username: profile.username || '',
            secret,
          }),
        });
      }

      let isNewUser = false;
      if (profile) {
        const resolvedAvatar = isCustomOrR2Avatar(profile.avatar)
          ? profile.avatar
          : incomingAvatar || profile.avatar || null;
        const hasRealPassword = isRealPasswordHash(profile.password_hash);
        const needsGoogleClaim = !profile.google_id || profile.google_id !== googleId;
        if (needsGoogleClaim) {
          // A verified Google email owns this address. If a password/Google
          // identity was pre-claimed on it, take the account over and revoke
          // every existing session/password so the previous claimant loses access.
          const nextTokenVersion = (Number(profile.token_version) || 1) + 1;
          const claimFields = {
            google_id: googleId,
            avatar: resolvedAvatar,
            token_version: nextTokenVersion,
            two_factor_enabled: false,
            two_factor_secret: null,
            two_factor_scope: 'both',
            ...(hasRealPassword ? { password_hash: 'GOOGLE_OAUTH', salt: 'GOOGLE_OAUTH' } : {}),
            updated_at: new Date().toISOString(),
          };
          let appliedClaimFields = claimFields;
          let claimRes = await supabaseServiceFetch(
            `spytify_profiles?id=eq.${encodeURIComponent(profile.id)}`,
            {
              method: 'PATCH',
              body: claimFields,
            }
          );
          if (!claimRes.ok) {
            // Older databases may not have the v1.4.6 auth columns yet. Still
            // clear the claimant password / link Google, then let the SQL
            // hardening phase add token_version + 2FA columns.
            const {
              token_version: _omitTokenVersion,
              two_factor_enabled: _omit2fa,
              two_factor_secret: _omit2faSecret,
              two_factor_scope: _omit2faScope,
              ...legacyClaimFields
            } = claimFields;
            appliedClaimFields = legacyClaimFields;
            claimRes = await supabaseServiceFetch(
              `spytify_profiles?id=eq.${encodeURIComponent(profile.id)}`,
              {
                method: 'PATCH',
                body: legacyClaimFields,
              }
            );
          }
          if (!claimRes.ok) {
            return sendJson(res, 502, {
              ok: false,
              error: 'Could not secure the account for this Google identity',
            });
          }
          invalidateTokenVersionCache(profile.id);
          profile = { ...profile, ...appliedClaimFields };
        } else if (resolvedAvatar && resolvedAvatar !== profile.avatar) {
          await supabaseServiceFetch(`spytify_profiles?id=eq.${encodeURIComponent(profile.id)}`, {
            method: 'PATCH',
            body: {
              avatar: resolvedAvatar,
              updated_at: new Date().toISOString(),
            },
          });
          profile = {
            ...profile,
            avatar: resolvedAvatar,
          };
        }
      } else {
        isNewUser = true;
        const userId = deterministicUserId;
        const isOfficialAccount = cleanEmail === OFFICIAL_SPYTIFY_EMAIL;
        const baseUsername = (cleanEmail.split('@')[0] || 'spy')
          .toLowerCase()
          .replace(/[^a-z0-9._-]/g, '');
        const fallbackUsername = isOfficialAccount
          ? OFFICIAL_SPYTIFY_USERNAME
          : baseUsername.length >= 3
            ? baseUsername
            : `spy_${userId.slice(4, 10)}`;

        const newRow = {
          id: userId,
          username: fallbackUsername,
          display_name: isOfficialAccount ? OFFICIAL_SPYTIFY_DISPLAY_NAME : fallbackName,
          email: cleanEmail,
          google_id: googleId,
          password_hash: 'GOOGLE_OAUTH',
          salt: 'GOOGLE_OAUTH',
          avatar: incomingAvatar,
          updated_at: new Date().toISOString(),
        };

        const insertRes = await supabaseServiceFetch('spytify_profiles?on_conflict=id', {
          method: 'POST',
          prefer: 'resolution=merge-duplicates,return=representation',
          body: newRow,
        });
        if (!insertRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to create Google profile' });
        }
        profile = Array.isArray(insertRes.data) && insertRes.data[0] ? insertRes.data[0] : newRow;
      }

      return sendJson(res, 200, {
        ok: true,
        profile: sanitizePublicProfile(profile),
        email: profile.email || cleanEmail,
        hasPassword: isRealPasswordHash(profile.password_hash),
        twoFactorEnabled: Boolean(profile.two_factor_enabled && profile.two_factor_secret),
        twoFactorScope: profile.two_factor_scope || 'both',
        isNewUser,
        entitlements: await entitlementsOf(profile),
      });
    }

    if (action === 'get_security_status') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_sec', limit: 30, windowMs: 60_000 }))) {
        return;
      }
      const auth = await authenticateApiCaller(req);
      if (!auth.ok) {
        return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
      }
      const userId = await resolveVerifiedSpytifyUserId(
        auth,
        typeof body?.userId === 'string' ? body.userId : ''
      );
      if (!userId) {
        return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
      }
      const profile = await findProfileById(userId);
      if (!profile) {
        return sendJson(res, 404, { ok: false, error: 'Profile not found' });
      }
      return sendJson(res, 200, {
        ok: true,
        hasPassword: isRealPasswordHash(profile.password_hash),
        hasGoogle: Boolean(profile.google_id || profile.email),
        username: profile.username || undefined,
        displayName: profile.display_name || null,
        email: profile.email || null,
        twoFactorEnabled: Boolean(profile.two_factor_enabled && profile.two_factor_secret),
        twoFactorScope: profile.two_factor_scope || 'both',
      });
    }

    if (action === 'get_entitlements' || action === 'redeem_gift_code') {
      const redeeming = action === 'redeem_gift_code';
      const auth = await authenticateApiCaller(req);
      if (!auth.ok) {
        return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
      }
      const userId = await resolveVerifiedSpytifyUserId(auth);
      if (!userId) {
        return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
      }
      const limits = redeeming
        ? [
            // Chặn dò mã theo cả tài khoản lẫn địa chỉ mạng.
            { bucket: 'gift_user', limit: 5, windowMs: 10 * 60_000, key: rateLimitAccountKey(userId), failClosed: true },
            { bucket: 'gift_ip', limit: 15, windowMs: 10 * 60_000, failClosed: true },
          ]
        : [{ bucket: 'acct_ent', limit: 30, windowMs: 60_000, key: rateLimitAccountKey(userId) }];
      for (const limit of limits) {
        if (!(await checkDistributedRateLimit(req, res, limit))) return;
      }

      if (redeeming) {
        const code = typeof body?.code === 'string' ? body.code.trim().toUpperCase() : '';
        if (!/^[A-Z0-9-]{6,40}$/.test(code)) {
          return sendJson(res, 400, { ok: false, code: 'CODE_INVALID', error: GIFT_CODE_ERRORS.CODE_INVALID });
        }
        const redeemed = await supabaseServiceFetch('rpc/spytify_redeem_premium_code', {
          method: 'POST',
          body: { p_code: code, p_user_id: userId },
        });
        if (!redeemed.ok) {
          return sendJson(res, 502, { ok: false, error: 'Chưa đổi được mã. Vui lòng thử lại.' });
        }
        if (redeemed.data?.ok !== true) {
          const reason = redeemed.data?.code;
          return sendJson(res, 400, {
            ok: false,
            code: reason,
            error: GIFT_CODE_ERRORS[reason] || 'Chưa đổi được mã. Vui lòng thử lại.',
          });
        }
      }
      const { known, entitlements } = await loadEntitlements(userId);
      // Đã đổi mã thì vẫn báo thành công dù chưa đọc lại được gói.
      if (!known && !redeeming) {
        return sendJson(res, 502, { ok: false, error: 'Unable to load entitlements' });
      }
      return sendJson(res, 200, { ok: true, ...(known && { entitlements }) });
    }

    if (action === 'update_profile') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_upd', limit: 30, windowMs: 60_000 }))) {
        return;
      }
      const auth = await authenticateApiCaller(req);
      if (!auth.ok) {
        return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
      }
      const userId = await resolveVerifiedSpytifyUserId(
        auth,
        typeof body?.userId === 'string' ? body.userId : ''
      );
      if (!userId) {
        return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
      }

      const rawFields = body?.fields && typeof body.fields === 'object' ? body.fields : body;
      const updatePayload = {
        updated_at: new Date().toISOString(),
      };
      for (const field of WRITABLE_PUBLIC_PROFILE_FIELDS) {
        if (rawFields[field] !== undefined) {
          updatePayload[field] = rawFields[field];
        }
      }

      let existingProfile = null;
      if (typeof updatePayload.username === 'string') {
        const cleanUname = updatePayload.username.trim().replace(/^@+/, '').toLowerCase();
        if (!/^[a-z0-9._-]{2,32}$/.test(cleanUname)) {
          return sendJson(res, 400, { ok: false, error: 'Invalid username' });
        }
        existingProfile = await findProfileById(userId);
        if (isReservedUsernameForEmail(cleanUname, existingProfile?.email)) {
          return sendJson(res, 403, { ok: false, error: 'Username này thuộc hệ thống Spytify và không thể sử dụng.' });
        }
        updatePayload.username = cleanUname;
        const conflictRes = await supabaseServiceFetch(
          `spytify_profiles?select=id&username=ilike.${encodeURIComponent(escapeLikePattern(cleanUname))}&id=neq.${encodeURIComponent(userId)}&limit=1`
        );
        const conflict = Array.isArray(conflictRes.data) ? conflictRes.data[0] : null;
        if (conflict) {
          return sendJson(res, 409, { ok: false, error: 'Username đã tồn tại. Vui lòng chọn tên khác.' });
        }
      }

      if (typeof updatePayload.display_name === 'string') {
        const cleanDisplayName = updatePayload.display_name.trim().slice(0, 64);
        if (!existingProfile) {
          existingProfile = await findProfileById(userId);
        }
        if (isReservedDisplayNameForEmail(cleanDisplayName, existingProfile?.email)) {
          return sendJson(res, 403, {
            ok: false,
            error: 'Tên hiển thị này thuộc hệ thống Spytify và không thể sử dụng.',
          });
        }
        updatePayload.display_name = cleanDisplayName;
      }

      const patchRes = await supabaseServiceFetch(
        `spytify_profiles?id=eq.${encodeURIComponent(userId)}`,
        {
          method: 'PATCH',
          prefer: 'return=representation',
          body: updatePayload,
        }
      );
      if (!patchRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to update profile' });
      }
      const saved = Array.isArray(patchRes.data) && patchRes.data[0] ? patchRes.data[0] : { id: userId, ...updatePayload };
      return sendJson(res, 200, { ok: true, profile: sanitizePublicProfile(saved) });
    }

    if (action === 'setup_credentials' || action === 'change_password') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_creds', limit: 10, windowMs: 60_000 }))) {
        return;
      }
      const auth = await authenticateApiCaller(req);
      if (!auth.ok) {
        return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
      }
      const userId = await resolveVerifiedSpytifyUserId(
        auth,
        typeof body?.userId === 'string' ? body.userId : ''
      );
      if (!userId) {
        return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
      }

      const profile = await findProfileById(userId);
      if (!profile) {
        return sendJson(res, 404, { ok: false, error: 'Profile not found' });
      }

      if ((action === 'change_password' || action === 'setup_credentials') && isRealPasswordHash(profile.password_hash)) {
        const currentPwd = typeof body?.currentPassword === 'string' ? body.currentPassword : '';
        if (!currentPwd || !profile.salt) {
          return sendJson(res, 401, { ok: false, error: 'Mật khẩu hiện tại không chính xác.' });
        }
        const curCheck = verifyPasswordHash(currentPwd, profile.salt, profile.password_hash);
        if (!curCheck.valid) {
          return sendJson(res, 401, { ok: false, error: 'Mật khẩu hiện tại không chính xác.' });
        }
      }

      let nextSalt = typeof body?.newSalt === 'string' ? body.newSalt.trim() : '';
      let nextHash = typeof body?.newPasswordHash === 'string' ? body.newPasswordHash.trim() : '';
      const newPasswordPlain = typeof body?.newPassword === 'string' ? body.newPassword : '';
      if (newPasswordPlain) {
        if (newPasswordPlain.length < 6) {
          return sendJson(res, 400, { ok: false, error: 'Mật khẩu mới phải từ 6 ký tự trở lên' });
        }
        nextSalt = crypto.randomUUID();
        nextHash = hashPasswordPbkdf2(newPasswordPlain, nextSalt);
      }

      if (!isRealPasswordHash(nextHash) || !nextSalt) {
        return sendJson(res, 400, { ok: false, error: 'Invalid password payload' });
      }

      const nextTokenVersion = (Number(profile?.token_version) || 1) + 1;
      const updateFields = {
        password_hash: nextHash,
        salt: nextSalt,
        token_version: nextTokenVersion,
        updated_at: new Date().toISOString(),
      };

      if (typeof body?.newUsername === 'string' && body.newUsername.trim()) {
        const cleanUname = body.newUsername.trim().replace(/^@+/, '').toLowerCase();
        if (!/^[a-z0-9._-]{2,32}$/.test(cleanUname)) {
          return sendJson(res, 400, { ok: false, error: 'Username không hợp lệ (2–32 ký tự chữ, số, ., _, -).' });
        }
        if (isReservedUsernameForEmail(cleanUname, profile?.email)) {
          return sendJson(res, 403, { ok: false, error: 'Username này thuộc hệ thống Spytify và không thể sử dụng.' });
        }
        const conflictRes = await supabaseServiceFetch(
          `spytify_profiles?select=id&username=ilike.${encodeURIComponent(escapeLikePattern(cleanUname))}&id=neq.${encodeURIComponent(userId)}&limit=1`
        );
        const conflict = Array.isArray(conflictRes.data) ? conflictRes.data[0] : null;
        if (conflict) {
          return sendJson(res, 409, { ok: false, error: 'Username này đã có người sử dụng. Vui lòng chọn tên khác.' });
        }
        updateFields.username = cleanUname;
      }

      if (typeof body?.displayName === 'string' && body.displayName.trim()) {
        const cleanDisplayName = body.displayName.trim().slice(0, 64);
        if (isReservedDisplayNameForEmail(cleanDisplayName, profile?.email)) {
          return sendJson(res, 403, {
            ok: false,
            error: 'Tên hiển thị này thuộc hệ thống Spytify và không thể sử dụng.',
          });
        }
        updateFields.display_name = cleanDisplayName;
      }

      const patchRes = await patchProfileWithTokenVersionFallback(
        userId,
        updateFields,
        'return=representation'
      );
      if (!patchRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to update account credentials' });
      }

      invalidateTokenVersionCache(userId);
      const saved = Array.isArray(patchRes.data) && patchRes.data[0] ? patchRes.data[0] : { ...profile, ...updateFields };
      const token = mintOptionalSessionToken(
        userId,
        saved.username || profile.username || '',
        Number(saved?.token_version) || nextTokenVersion
      );
      return sendJson(res, 200, {
        ok: true,
        profile: sanitizePublicProfile(saved),
        token,
      });
    }

    if (action === 'logout_all_devices') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_logout_all', limit: 10, windowMs: 60_000 }))) {
        return;
      }
      const auth = await authenticateApiCaller(req);
      if (!auth.ok) {
        return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
      }
      const userId = await resolveVerifiedSpytifyUserId(
        auth,
        typeof body?.userId === 'string' ? body.userId : ''
      );
      if (!userId) {
        return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
      }
      const profile = await findProfileById(userId);
      if (!profile) {
        return sendJson(res, 404, { ok: false, error: 'Profile not found' });
      }
      const nextTokenVersion = (Number(profile?.token_version) || 1) + 1;
      const patchRes = await patchProfileWithTokenVersionFallback(userId, {
        token_version: nextTokenVersion,
        updated_at: new Date().toISOString(),
      });
      if (!patchRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to revoke existing sessions' });
      }
      invalidateTokenVersionCache(userId);
      const token = mintOptionalSessionToken(userId, profile.username || '', nextTokenVersion);
      return sendJson(res, 200, {
        ok: true,
        tokenVersion: nextTokenVersion,
        ...(token ? { token } : {}),
      });
    }

    if (action === 'reset_password') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_reset', limit: 8, windowMs: 60_000, failClosed: true }))) {
        return;
      }
      const targetUserId = typeof body?.userId === 'string' ? body.userId.trim() : '';
      const totpCode = typeof body?.totpCode === 'string' ? body.totpCode.trim() : '';
      const resetAccountKey = rateLimitAccountKey(targetUserId);
      if (
        resetAccountKey &&
        !(await checkDistributedRateLimit(req, res, {
          bucket: 'acct_reset_user',
          limit: 5,
          windowMs: 15 * 60_000,
          key: resetAccountKey,
          failClosed: true,
        }))
      ) {
        return;
      }
      const rawAuth = req?.headers?.authorization || req?.headers?.Authorization;
      const hasBearer =
        typeof rawAuth === 'string' && rawAuth.trim().toLowerCase().startsWith('bearer ');

      if (!hasBearer && !totpCode) {
        return sendJson(res, 401, { ok: false, error: 'Valid recovery OTP or 2FA proof is required' });
      }

      let profile = targetUserId ? await findProfileById(targetUserId) : null;
      let proofVerified = false;
      let callerVerifiedOwner = false;

      if (hasBearer) {
        const auth = await authenticateApiCaller(req);
        if (auth.ok && auth.authType === 'supabase' && auth.email && auth.emailVerified) {
          if (!profile) {
            profile = await findProfileByIdentifier(auth.email);
          }
          if (profile && profile.email && profile.email.trim().toLowerCase() === auth.email) {
            proofVerified = true;
          }
        } else if (auth.ok && profile) {
          const callerUid = await resolveVerifiedSpytifyUserId(auth, targetUserId);
          if (callerUid && callerUid === profile.id) {
            callerVerifiedOwner = true;
          }
        }
      }

      if (!proofVerified && profile && totpCode) {
        const scope = profile.two_factor_scope || 'both';
        if (
          profile.two_factor_enabled &&
          profile.two_factor_secret &&
          (scope === 'both' || scope === 'reset_password' || callerVerifiedOwner) &&
          verifyTotpCode(profile.two_factor_secret, totpCode)
        ) {
          proofVerified = true;
        }
      }

      if (!proofVerified || !profile) {
        return sendJson(res, 401, { ok: false, error: 'Valid recovery OTP or 2FA proof is required' });
      }

      let nextSalt = typeof body?.newSalt === 'string' ? body.newSalt.trim() : '';
      let nextHash = typeof body?.newPasswordHash === 'string' ? body.newPasswordHash.trim() : '';
      const newPasswordPlain = typeof body?.newPassword === 'string' ? body.newPassword : '';
      if (newPasswordPlain) {
        if (newPasswordPlain.length < 6) {
          return sendJson(res, 400, { ok: false, error: 'Mật khẩu mới phải từ 6 ký tự trở lên' });
        }
        nextSalt = crypto.randomUUID();
        nextHash = hashPasswordPbkdf2(newPasswordPlain, nextSalt);
      }
      if (!isRealPasswordHash(nextHash) || !nextSalt) {
        return sendJson(res, 400, { ok: false, error: 'Invalid new password payload' });
      }

      const nextTokenVersion = (Number(profile?.token_version) || 1) + 1;
      const patchRes = await patchProfileWithTokenVersionFallback(profile.id, {
        password_hash: nextHash,
        salt: nextSalt,
        token_version: nextTokenVersion,
        updated_at: new Date().toISOString(),
      });
      if (!patchRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to update new password in database' });
      }
      invalidateTokenVersionCache(profile.id);
      // An emailed code alone must not sign in to an account that uses 2FA.
      const maySignIn =
        !isSuspended(profile) &&
        (!requiresLoginTwoFactor(profile) || verifyTotpCode(profile.two_factor_secret, totpCode));
      const token = maySignIn
        ? mintOptionalSessionToken(profile.id, profile.username || '', nextTokenVersion)
        : null;
      return sendJson(res, 200, { ok: true, ...(token ? { token } : {}) });
    }

    if (action === 'set_two_factor') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_2fa_set', limit: 15, windowMs: 60_000 }))) {
        return;
      }
      const auth = await authenticateApiCaller(req);
      if (!auth.ok) {
        return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
      }
      const userId = await resolveVerifiedSpytifyUserId(
        auth,
        typeof body?.userId === 'string' ? body.userId : ''
      );
      if (!userId) {
        return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
      }

      // With 2FA on, a stolen session alone must not be able to turn it off or move it.
      const current = await findProfileById(userId);
      if (!current) return sendJson(res, 404, { ok: false, error: 'Profile not found' });
      if (current.two_factor_enabled && current.two_factor_secret) {
        const currentCode = body?.currentCode ?? (body?.enabled === true ? '' : body?.code);
        if (!verifyTotpCode(current.two_factor_secret, currentCode)) {
          return sendJson(res, 403, {
            ok: false,
            requires2fa: true,
            error: 'Enter the current authenticator code to change 2FA',
          });
        }
      } else {
        const isAdminAccount =
          isAuthorizedAdminProfile(current, process.env) || (await isAdminMember(current.id));
        if (isAdminAccount && auth.authType !== 'supabase') {
          return sendJson(res, 403, {
            ok: false,
            error: 'Tài khoản quản trị cần đăng nhập bằng Google để bật 2FA lần đầu.',
          });
        }
      }

      const updateFields = {
        updated_at: new Date().toISOString(),
      };
      if (typeof body?.secret === 'string') {
        updateFields.two_factor_secret = body.secret;
      }
      if (typeof body?.enabled === 'boolean') {
        updateFields.two_factor_enabled = body.enabled;
      }
      if (body?.scope === 'both' || body?.scope === 'login' || body?.scope === 'reset_password') {
        updateFields.two_factor_scope = body.scope;
      }

      if (body?.enabled === true) {
        // Never let a caller enable 2FA with a secret it cannot prove it owns:
        // this blocks both accidental self-lockout and a stolen session silently
        // swapping the authenticator secret.
        const enableSecret = typeof body?.secret === 'string' ? body.secret.trim().toUpperCase() : '';
        const enableCode = typeof body?.code === 'string' ? body.code.trim() : '';
        if (!/^[A-Z2-7]{16,64}$/.test(enableSecret)) {
          return sendJson(res, 400, { ok: false, error: 'Invalid authenticator secret' });
        }
        if (!enableCode || !verifyTotpCode(enableSecret, enableCode)) {
          return sendJson(res, 400, {
            ok: false,
            error: 'A valid authenticator code is required to enable 2FA',
          });
        }
        updateFields.two_factor_secret = enableSecret;
      }

      const patchRes = await supabaseServiceFetch(
        `spytify_profiles?id=eq.${encodeURIComponent(userId)}`,
        {
          method: 'PATCH',
          body: updateFields,
        }
      );
      if (!patchRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to update 2FA settings' });
      }
      // The caller just proved the code, so a Google session is swapped for a Spytify one.
      const token =
        body?.enabled === true
          ? mintOptionalSessionToken(userId, current.username || '', Number(current.token_version) || 1)
          : null;
      return sendJson(res, 200, { ok: true, ...(token ? { token } : {}) });
    }

    if (action === 'verify_2fa') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_2fa_ver', limit: 10, windowMs: 60_000, failClosed: true }))) {
        return;
      }
      const userId = typeof body?.userId === 'string' ? body.userId.trim() : '';
      const code = typeof body?.code === 'string' ? body.code.trim() : '';
      const challengeToken = typeof body?.challengeToken === 'string' ? body.challengeToken.trim() : '';
      if (!userId || !code) {
        return sendJson(res, 400, { ok: false, error: 'userId and code are required' });
      }
      const verifyAccountKey = rateLimitAccountKey(userId);
      if (
        verifyAccountKey &&
        !(await checkDistributedRateLimit(req, res, {
          bucket: 'acct_2fa_user',
          limit: 5,
          windowMs: 10 * 60_000,
          key: verifyAccountKey,
          failClosed: true,
        }))
      ) {
        return;
      }
      const profile = await findProfileById(userId);
      const valid = Boolean(
        profile?.two_factor_enabled &&
        profile?.two_factor_secret &&
        verifyTotpCode(profile.two_factor_secret, code)
      );

      let token = undefined;
      if (valid && isSuspended(profile)) return sendJson(res, 403, suspendedPayload(profile));
      if (valid && challengeToken) {
        const challengePayload = verifyTwoFactorChallengeToken(challengeToken, getSessionSecret());
        if (challengePayload && challengePayload.sub === profile.id) {
          token =
            mintOptionalSessionToken(
              profile.id,
              profile.username || '',
              Number(profile?.token_version) || 1
            ) || undefined;
        }
      }

      return sendJson(res, 200, {
        ok: true,
        valid,
        ...(token ? { token } : {}),
      });
    }

    if (action === 'lookup_account') {
      if (!(await checkDistributedRateLimit(req, res, { bucket: 'acct_lookup', limit: 20, windowMs: 60_000 }))) {
        return;
      }
      const identifier = typeof body?.identifier === 'string' ? body.identifier.trim() : '';
      if (!identifier) {
        return sendJson(res, 400, { ok: false, error: 'Identifier is required' });
      }
      const profile = await findProfileByIdentifier(identifier);
      if (!profile) {
        return sendJson(res, 200, { ok: true, found: false });
      }
      const resolvedEmail = profile.email || '';
      const callerMatchedEmail = Boolean(
        resolvedEmail && identifier.trim().toLowerCase() === resolvedEmail.trim().toLowerCase()
      );
      return sendJson(res, 200, {
        ok: true,
        found: true,
        id: profile.id,
        username: profile.username || '',
        displayName: profile.display_name || profile.username || 'Operative',
        email: callerMatchedEmail ? resolvedEmail : '',
        maskedEmail: maskEmail(resolvedEmail),
        has2Fa: Boolean(profile.two_factor_enabled && profile.two_factor_secret),
        twoFactorScope: profile.two_factor_scope || 'both',
      });
    }

    return sendJson(res, 400, { ok: false, error: 'Unsupported account action' });
  } catch (err) {
    return sendJson(res, 502, {
      ok: false,
      error: err?.message || 'Account service error',
    });
  }
}
