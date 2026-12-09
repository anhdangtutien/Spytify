import crypto from 'node:crypto';
import {
  applyCors,
  buildSupabaseRestHeaders,
  checkRateLimit,
  getSessionSecret,
  getSupabaseServerConfig,
  readJsonBody,
  sendJson,
  signSpytifySessionToken,
  timingSafeEqualStrings,
} from './_security.js';

const MAX_BODY_BYTES = 8 * 1024;
const SESSION_TTL_SEC = 30 * 24 * 3600;

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization',
  });
  if (cors.handled) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  if (!checkRateLimit(req, res, { bucket: 'auth_session', limit: 10, windowMs: 60_000 })) {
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

  if (!rawIdentifier || !password) {
    return sendJson(res, 400, { ok: false, error: 'Identifier and password are required' });
  }

  const { url, restKey } = getSupabaseServerConfig();
  if (!url || !restKey) {
    return sendJson(res, 503, { ok: false, error: 'Supabase configuration missing' });
  }

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const orFilter = `username.ilike.${encodeURIComponent(cleanUsername)},email.ilike.${encodeURIComponent(rawIdentifier)}`;
    const profileRes = await fetch(
      `${url}/rest/v1/spytify_profiles?select=id,username,email,password_hash,salt&or=(${orFilter})&limit=1`,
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

    const computedHash = crypto
      .createHash('sha256')
      .update(password + String(profile.salt))
      .digest('hex');

    if (!timingSafeEqualStrings(computedHash.toLowerCase(), String(profile.password_hash).trim().toLowerCase())) {
      return sendJson(res, 401, { ok: false, error: 'Invalid credentials' });
    }

    const nowSec = Math.floor(Date.now() / 1000);
    const token = signSpytifySessionToken({
      userId: profile.id,
      username: profile.username || cleanUsername,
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
