import {
  applyCors,
  sendJson,
  checkDistributedRateLimit,
  rateLimitAccountKey,
  getSupabaseServerConfig,
} from './_security.js';

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/i;

/**
 * Server-side OTP email proxy with anti-spam rate limiting.
 *
 * The client must call this endpoint instead of Supabase Auth directly so the
 * send is gated by IP and per-email limits (the anon key alone cannot stop a
 * determined spammer). Supabase still applies its own SMTP quotas on top.
 */
export default async function handler(req, res) {
  applyCors(req, res, { methods: 'POST, OPTIONS' });

  if (req.method === 'OPTIONS') return res.status(204).end();
  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  const email = String(req.body?.email || '').trim().toLowerCase();
  const createUser = req.body?.createUser !== false;
  if (!email || !EMAIL_RE.test(email)) {
    return sendJson(res, 400, { ok: false, error: 'Invalid email' });
  }

  // Per-IP: 3 sends / minute.
  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'otp_ip',
      limit: 3,
      windowMs: 60_000,
      failClosed: true,
    }))
  ) {
    return;
  }

  const emailKey = rateLimitAccountKey(email);

  // Per-email: at most 1 send / 30s (matches the client cooldown).
  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'otp_email_30s',
      key: emailKey,
      limit: 1,
      windowMs: 30_000,
      failClosed: true,
    }))
  ) {
    return;
  }

  // Per-email: at most 5 sends / hour.
  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'otp_email_hour',
      key: emailKey,
      limit: 5,
      windowMs: 60 * 60_000,
      failClosed: true,
    }))
  ) {
    return;
  }

  const { url, restKey } = getSupabaseServerConfig();
  try {
    const upstream = await fetch(`${url}/auth/v1/otp`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        apikey: restKey,
        Authorization: `Bearer ${restKey}`,
      },
      body: JSON.stringify({ email, create_user: createUser }),
    });

    if (!upstream.ok) {
      const detail = await upstream.text();
      const rateLimited = upstream.status === 429 || /rate limit|security purposes/i.test(detail);
      return sendJson(res, rateLimited ? 429 : 502, {
        ok: false,
        error: rateLimited
          ? 'Too many OTP requests. Please wait before trying again.'
          : 'Could not send OTP email.',
      });
    }

    return sendJson(res, 200, { ok: true });
  } catch {
    return sendJson(res, 502, { ok: false, error: 'OTP service unavailable.' });
  }
}