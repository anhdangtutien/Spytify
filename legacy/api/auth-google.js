import crypto from 'node:crypto';

const DEFAULT_SUPABASE_URL = 'https://ggfbbmdyughnhrmyrwea.supabase.co';
const DEFAULT_SUPABASE_ANON_KEY = 'sb_publishable_v6t5_lUSc8snoAtuntaWKQ_TBTh4nUT';
const DEFAULT_CALLBACK_URL = 'https://www.spytify.stream/api/auth-google';
const STATE_TTL_MS = 10 * 60 * 1000;

function isAllowedRedirect(raw) {
  try {
    const u = new URL(String(raw || ''));
    if (
      u.protocol === 'http:' &&
      (u.hostname === '127.0.0.1' || u.hostname === 'localhost') &&
      u.pathname === '/oauth/callback' &&
      u.port
    ) {
      return true;
    }
    if (
      u.protocol === 'https:' &&
      (u.hostname === 'spytify.stream' || u.hostname === 'www.spytify.stream')
    ) {
      return true;
    }
  } catch {
    return false;
  }
  return false;
}

function signState(payload, secret) {
  const encoded = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
  const sig = crypto.createHmac('sha256', secret).update(encoded).digest('base64url');
  return `${encoded}.${sig}`;
}

function verifyState(token, secret) {
  const parts = String(token || '').split('.');
  if (parts.length !== 2) return null;
  const [encoded, sig] = parts;
  const expected = crypto.createHmac('sha256', secret).update(encoded).digest('base64url');
  const a = Buffer.from(sig);
  const b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  try {
    const parsed = JSON.parse(Buffer.from(encoded, 'base64url').toString('utf8'));
    if (!parsed || typeof parsed.redirect_to !== 'string') return null;
    if (typeof parsed.exp !== 'number' || Date.now() > parsed.exp) return null;
    if (!isAllowedRedirect(parsed.redirect_to)) return null;
    return parsed;
  } catch {
    return null;
  }
}

function redirectWithHash(res, target, params) {
  const hash = new URLSearchParams(params).toString();
  res.setHeader('Cache-Control', 'no-store');
  res.statusCode = 302;
  res.setHeader('Location', `${target}#${hash}`);
  res.end();
}

export default async function handler(req, res) {
  const clientId = String(process.env.GOOGLE_CLIENT_ID || '').trim();
  const clientSecret = String(process.env.GOOGLE_CLIENT_SECRET || '').trim();
  const supabaseUrl = String(process.env.SUPABASE_URL || DEFAULT_SUPABASE_URL)
    .trim()
    .replace(/\/+$/, '');
  const supabaseAnonKey = String(
    process.env.SUPABASE_ANON_KEY || DEFAULT_SUPABASE_ANON_KEY
  ).trim();
  const callbackUrl = String(process.env.OAUTH_CALLBACK_URL || DEFAULT_CALLBACK_URL).trim();

  const url = new URL(req.url || '/', `https://${req.headers.host || 'www.spytify.stream'}`);
  const configured = Boolean(clientId && clientSecret);

  if (req.method === 'HEAD' || url.searchParams.get('health') === '1') {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.setHeader('Cache-Control', 'no-store');
    res.statusCode = 200;
    res.end(JSON.stringify({ ok: true, configured, callbackUrl }));
    return;
  }

  if (!configured) {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.statusCode = 500;
    res.end(
      JSON.stringify({
        ok: false,
        error: 'GOOGLE_CLIENT_ID or GOOGLE_CLIENT_SECRET is not configured on Vercel.',
      })
    );
    return;
  }

  // Step 1: Start OAuth flow -> redirect to Google Accounts
  if (url.searchParams.get('action') === 'start') {
    const redirectTo = url.searchParams.get('redirect_to') || '';
    if (!isAllowedRedirect(redirectTo)) {
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      res.statusCode = 400;
      res.end(JSON.stringify({ ok: false, error: 'Invalid redirect_to parameter.' }));
      return;
    }
    const state = signState(
      {
        redirect_to: redirectTo,
        nonce: crypto.randomBytes(12).toString('hex'),
        exp: Date.now() + STATE_TTL_MS,
      },
      clientSecret
    );
    const googleAuth = new URL('https://accounts.google.com/o/oauth2/v2/auth');
    googleAuth.searchParams.set('client_id', clientId);
    googleAuth.searchParams.set('redirect_uri', callbackUrl);
    googleAuth.searchParams.set('response_type', 'code');
    googleAuth.searchParams.set('scope', 'openid email profile');
    googleAuth.searchParams.set('prompt', 'select_account');
    googleAuth.searchParams.set('access_type', 'offline');
    googleAuth.searchParams.set('state', state);

    res.setHeader('Cache-Control', 'no-store');
    res.statusCode = 302;
    res.setHeader('Location', googleAuth.toString());
    res.end();
    return;
  }

  // Step 2: Handle Google OAuth callback -> exchange code -> Supabase id_token -> redirect to app
  const stateToken = url.searchParams.get('state') || '';
  const state = verifyState(stateToken, clientSecret);
  if (!state) {
    res.setHeader('Content-Type', 'text/plain; charset=utf-8');
    res.statusCode = 400;
    res.end('Invalid or expired OAuth state.');
    return;
  }

  const googleErr = url.searchParams.get('error_description') || url.searchParams.get('error');
  if (googleErr) {
    redirectWithHash(res, state.redirect_to, { error_description: googleErr });
    return;
  }

  const code = url.searchParams.get('code') || '';
  if (!code) {
    redirectWithHash(res, state.redirect_to, { error_description: 'Missing authorization code.' });
    return;
  }

  try {
    const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        code,
        client_id: clientId,
        client_secret: clientSecret,
        redirect_uri: callbackUrl,
        grant_type: 'authorization_code',
      }),
    });
    const tokenData = await tokenRes.json().catch(() => ({}));
    if (!tokenRes.ok || !tokenData.id_token) {
      redirectWithHash(res, state.redirect_to, {
        error_description:
          tokenData.error_description || tokenData.error || 'Failed to exchange Google code.',
      });
      return;
    }

    const sbRes = await fetch(`${supabaseUrl}/auth/v1/token?grant_type=id_token`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        apikey: supabaseAnonKey,
        Authorization: `Bearer ${supabaseAnonKey}`,
      },
      body: JSON.stringify({
        provider: 'google',
        id_token: tokenData.id_token,
      }),
    });
    const sbData = await sbRes.json().catch(() => ({}));
    if (!sbRes.ok || !sbData.access_token) {
      redirectWithHash(res, state.redirect_to, {
        error_description:
          sbData.error_description || sbData.msg || sbData.error || 'Supabase sign-in failed.',
      });
      return;
    }

    redirectWithHash(res, state.redirect_to, {
      access_token: sbData.access_token,
      refresh_token: sbData.refresh_token || '',
      token_type: sbData.token_type || 'bearer',
    });
  } catch (err) {
    redirectWithHash(res, state.redirect_to, {
      error_description: String(err?.message || err || 'OAuth exchange error'),
    });
  }
}
