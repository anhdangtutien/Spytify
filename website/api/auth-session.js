import crypto from 'node:crypto';
import { verifyTotpCode } from './account.js';
import {
  applyCors,
  buildSupabaseRestHeaders,
  checkDistributedRateLimit,
  escapeLikePattern,
  getSessionSecret,
  getSupabaseServerConfig,
  hashPasswordPbkdf2,
  rateLimitAccountKey,
  readJsonBody,
  sendJson,
  signSpytifySessionToken,
  verifyClientAttestation,
  verifyPasswordHash,
} from './_security.js';
import { isSuspended, suspendedPayload } from './_entitlements.js';

const MAX_BODY_BYTES = 8 * 1024;
const SESSION_TTL_SEC = 30 * 24 * 3600;

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization, x-spytify-client-ts, x-spytify-client-sig',
  });
  if (cors.handled) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  const attest = verifyClientAttestation(req, '/api/auth-session');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  if (!(await checkDistributedRateLimit(req, res, { bucket: 'auth_session', limit: 10, windowMs: 60_000, failClosed: true }))) {
    return;
  }

  const sessionSecret = getSessionSecret();
  if (!sessionSecret) {
    return sendJson(res, 503, {
      ok: false,
      configured: false,
      error: 'Session signing secret is not configured',
    });
  }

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

  const rawIdentifier = typeof body?.identifier === 'string' ? body.identifier.trim().toLowerCase() : '';
  const cleanUsername = rawIdentifier.replace(/^@+/, '');
  const password = typeof body?.password === 'string' ? body.password : '';
  const totpCode = typeof body?.totpCode === 'string' ? body.totpCode.trim() : '';

  if (!rawIdentifier || !password) {
    return sendJson(res, 400, { ok: false, error: 'Identifier and password are required' });
  }
  if (rawIdentifier.length > 160 || /[,()*%\\\s]/.test(rawIdentifier)) {
    return sendJson(res, 401, { ok: false, error: 'Invalid credentials' });
  }
  const isEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(rawIdentifier);
  if (!isEmail && !/^[a-z0-9._-]{1,64}$/.test(cleanUsername)) {
    return sendJson(res, 401, { ok: false, error: 'Invalid credentials' });
  }

  const sessionAccountKey = rateLimitAccountKey(rawIdentifier);
  if (
    sessionAccountKey &&
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'auth_session_user',
      limit: 5,
      windowMs: 10 * 60_000,
      key: sessionAccountKey,
      failClosed: true,
    }))
  ) {
    return;
  }

  const { url, restKey } = getSupabaseServerConfig();
  if (!url || !restKey) {
    return sendJson(res, 503, { ok: false, error: 'Supabase configuration missing' });
  }

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const queryFilter = isEmail
      ? `email=ilike.${encodeURIComponent(escapeLikePattern(rawIdentifier))}`
      : `username=ilike.${encodeURIComponent(escapeLikePattern(cleanUsername))}`;
    const profileRes = await fetch(
      `${url}/rest/v1/spytify_profiles?select=*&${queryFilter}&limit=1`,
      {
        method: 'GET',
        headers: buildSupabaseRestHeaders(restKey),
        signal: controller.signal,
      }
    );
    clearTimeout(timer);

    if (!profileRes.ok) {
      return sendJson(res, 502, { ok: false, error: 'Failed to verify user profile' });
    }

    const rows = await profileRes.json();
    const profile = Array.isArray(rows) ? rows[0] : null;
    if (!profile?.id || !profile?.password_hash || !profile?.salt) {
      return sendJson(res, 401, { ok: false, error: 'Invalid credentials' });
    }

    const { valid, needsUpgrade } = verifyPasswordHash(password, profile.salt, profile.password_hash);
    if (!valid) {
      return sendJson(res, 401, { ok: false, error: 'Invalid credentials' });
    }

    if (isSuspended(profile)) return sendJson(res, 403, suspendedPayload(profile));

    if (needsUpgrade) {
      const upgradedHash = hashPasswordPbkdf2(password, profile.salt);
      await fetch(`${url}/rest/v1/spytify_profiles?id=eq.${encodeURIComponent(profile.id)}`, {
        method: 'PATCH',
        headers: {
          ...buildSupabaseRestHeaders(restKey),
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ password_hash: upgradedHash, updated_at: new Date().toISOString() }),
      }).catch(() => {});
    }

    const scope = profile.two_factor_scope || 'both';
    if (profile.two_factor_enabled && profile.two_factor_secret && scope !== 'reset_password') {
      if (!totpCode || !verifyTotpCode(profile.two_factor_secret, totpCode)) {
        return sendJson(res, 403, {
          ok: false,
          requires2fa: true,
          error: '2FA verification required',
        });
      }
    }

    const nowSec = Math.floor(Date.now() / 1000);
    const token = signSpytifySessionToken({
      userId: profile.id,
      username: profile.username || cleanUsername,
      tokenVersion: Number(profile?.token_version) || 1,
      secret: sessionSecret,
      ttlSec: SESSION_TTL_SEC,
      nowSec,
    });

    res.setHeader('Cache-Control', 'no-store');
    return sendJson(res, 200, {
      ok: true,
      token,
      userId: profile.id,
      expiresAt: (nowSec + SESSION_TTL_SEC) * 1000,
    });
  } catch {
    return sendJson(res, 502, { ok: false, error: 'Authentication verification failed' });
  }
}
