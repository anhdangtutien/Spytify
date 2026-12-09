import {
  applyCors,
  authenticateApiCaller,
  buildSupabaseRestHeaders,
  checkRateLimit,
  getSupabaseServerConfig,
  readJsonBody,
  resolveVerifiedSpytifyUserId,
  sendJson,
} from './_security.js';

const MAX_BODY_BYTES = 128 * 1024;
const DEFAULT_ADMIN_EMAILS = ['lenguyenminhtriet2077@gmail.com'];
const DEFAULT_ADMIN_USER_IDS = ['usr_ea9b7b2f6f64c38be1'];

export function isTrustedAdminReleaseUrl(rawUrl, requireInstallerExt = false) {
  if (typeof rawUrl !== 'string') return false;
  const trimmed = rawUrl.trim();
  if (
    !trimmed ||
    trimmed.includes('..') ||
    trimmed.includes('\\') ||
    trimmed.includes('@') ||
    /[\s\u0000-\u001f\u007f]/.test(trimmed)
  ) {
    return false;
  }
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol !== 'https:' || parsed.hostname.toLowerCase() !== 'github.com') {
      return false;
    }
    const prefix = requireInstallerExt
      ? '/anhdangtutien/Spytify/releases/download/'
      : '/anhdangtutien/Spytify/';
    if (!parsed.pathname.startsWith(prefix)) {
      return false;
    }
    if (requireInstallerExt) {
      const lower = parsed.pathname.toLowerCase();
      return lower.endsWith('.exe') || lower.endsWith('.msi') || lower.endsWith('.dmg');
    }
    return true;
  } catch {
    return false;
  }
}

export function isAuthorizedAdminProfile(profile, env = process.env) {
  if (!profile || typeof profile !== 'object') return false;
  const rawEmails = String(env?.SPYTIFY_ADMIN_EMAILS || '').trim();
  const rawIds = String(env?.SPYTIFY_ADMIN_USER_IDS || '').trim();

  const allowedEmails = new Set(
    (rawEmails ? rawEmails.split(',') : DEFAULT_ADMIN_EMAILS)
      .map((e) => e.trim().toLowerCase())
      .filter(Boolean)
  );
  const allowedIds = new Set(
    (rawIds ? rawIds.split(',') : DEFAULT_ADMIN_USER_IDS)
      .map((id) => id.trim())
      .filter(Boolean)
  );

  const profileId = typeof profile.id === 'string' ? profile.id.trim() : '';
  const profileEmail = typeof profile.email === 'string' ? profile.email.trim().toLowerCase() : '';

  if (profileId && allowedIds.has(profileId)) return true;
  if (profileEmail && allowedEmails.has(profileEmail)) return true;
  return false;
}

function sanitizeActionUrl(rawUrl) {
  if (typeof rawUrl !== 'string') return undefined;
  const trimmed = rawUrl.trim();
  if (!trimmed || /[\s\u0000-\u001f\u007f]/.test(trimmed)) return undefined;
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol === 'https:' || parsed.protocol === 'http:') {
      return trimmed.slice(0, 512);
    }
  } catch {}
  return undefined;
}

export function sanitizePublishedRemoteConfig(rawConfig) {
  if (!rawConfig || typeof rawConfig !== 'object' || Array.isArray(rawConfig)) {
    return { ok: false, error: 'Config object is required' };
  }

  const version = String(rawConfig.version || '1.3.7')
    .replace(/^v/i, '')
    .trim()
    .slice(0, 32);
  if (!/^\d+\.\d+\.\d+(?:[-+][A-Za-z0-9.-]+)?$/.test(version)) {
    return { ok: false, error: 'Invalid version format' };
  }

  const rawDl = typeof rawConfig.downloadUrl === 'string' ? rawConfig.downloadUrl.trim() : '';
  let downloadUrl = `https://github.com/anhdangtutien/Spytify/releases/download/v${version}/Spytify_${version}_x64-setup.exe`;
  if (rawDl) {
    if (!isTrustedAdminReleaseUrl(rawDl, true)) {
      return {
        ok: false,
        error: 'downloadUrl must point to an official Spytify GitHub Release installer',
      };
    }
    downloadUrl = rawDl.slice(0, 512);
  }

  const rawRel = typeof rawConfig.releaseUrl === 'string' ? rawConfig.releaseUrl.trim() : '';
  const releaseUrl = rawRel && isTrustedAdminReleaseUrl(rawRel, false)
    ? rawRel.slice(0, 512)
    : 'https://github.com/anhdangtutien/Spytify/releases';

  const b = rawConfig.broadcast;
  const broadcast =
    b && typeof b === 'object' && !Array.isArray(b)
      ? {
          id: String(b.id || `bc_${Date.now()}`).slice(0, 128),
          title: String(b.title || '').slice(0, 200),
          content: String(b.content || '').slice(0, 4000),
          type:
            b.type === 'warning' || b.type === 'alert' || b.type === 'update'
              ? b.type
              : 'info',
          active: Boolean(b.active),
          ...(sanitizeActionUrl(b.actionUrl)
            ? { actionUrl: sanitizeActionUrl(b.actionUrl) }
            : {}),
          minVersion: String(b.minVersion || '1.0.0').slice(0, 32),
          ...(typeof b.maxVersion === 'string' && b.maxVersion.trim()
            ? { maxVersion: b.maxVersion.trim().slice(0, 32) }
            : {}),
          createdAt: String(b.createdAt || new Date().toISOString()).slice(0, 64),
        }
      : null;

  const { url: defaultSupabaseUrl } = getSupabaseServerConfig();
  const cleanSupabaseUrl =
    typeof rawConfig.supabaseUrl === 'string' && rawConfig.supabaseUrl.trim().startsWith('https://')
      ? rawConfig.supabaseUrl.trim().replace(/\/+$/, '').slice(0, 256)
      : defaultSupabaseUrl;

  const config = {
    version,
    minSupportedVersion: String(rawConfig.minSupportedVersion || version)
      .replace(/^v/i, '')
      .trim()
      .slice(0, 32),
    ...(typeof rawConfig.patchId === 'string' && rawConfig.patchId.trim()
      ? { patchId: rawConfig.patchId.trim().slice(0, 96) }
      : {}),
    isHotfix: Boolean(rawConfig.isHotfix),
    forceUpdate: Boolean(rawConfig.forceUpdate),
    releaseNotes: String(rawConfig.releaseNotes || '').slice(0, 8000),
    downloadUrl,
    releaseUrl,
    maintenanceMode: Boolean(rawConfig.maintenanceMode),
    maintenanceNotice: String(rawConfig.maintenanceNotice || '').slice(0, 1000),
    livekitServers: [],
    supabaseUrl: cleanSupabaseUrl,
    broadcast,
    updatedAt: new Date().toISOString(),
    updatedBy: 'Spytify Admin',
  };

  return { ok: true, config };
}

async function supabaseServiceFetch(path, options = {}) {
  const { url } = getSupabaseServerConfig();
  const serviceRoleKey = String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim();
  if (!url || !serviceRoleKey) {
    return { ok: false, status: 503, data: null, contentRange: null };
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const extra = { ...(options.headers || {}) };
    if (options.prefer) extra.Prefer = options.prefer;
    if (options.body !== undefined) extra['Content-Type'] = 'application/json';

    const res = await fetch(`${url}/rest/v1/${path}`, {
      method: options.method || 'GET',
      headers: buildSupabaseRestHeaders(serviceRoleKey, extra),
      body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
      signal: controller.signal,
    });
    const text = await res.text();
    let data = null;
    try {
      data = text ? JSON.parse(text) : null;
    } catch {
      data = text;
    }
    return {
      ok: res.ok,
      status: res.status,
      data,
      contentRange: res.headers.get('content-range'),
    };
  } finally {
    clearTimeout(timer);
  }
}

function parseExactCount(contentRange) {
  if (!contentRange || typeof contentRange !== 'string') return 0;
  const slashIdx = contentRange.indexOf('/');
  if (slashIdx === -1) return 0;
  const num = parseInt(contentRange.slice(slashIdx + 1), 10);
  return Number.isFinite(num) && num >= 0 ? num : 0;
}

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization',
  });
  if (cors.handled) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  res.setHeader('Cache-Control', 'no-store');

  if (!String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim()) {
    return sendJson(res, 503, { ok: false, error: 'Server service role key not configured' });
  }

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }

  const verifiedUserId = await resolveVerifiedSpytifyUserId(auth);
  if (!verifiedUserId) {
    return sendJson(res, 401, { ok: false, error: 'Verified user account required' });
  }

  if (
    !checkRateLimit(req, res, {
      bucket: 'admin_cfg',
      limit: 30,
      windowMs: 60_000,
      keySuffix: verifiedUserId,
    })
  ) {
    return;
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

  const profRes = await supabaseServiceFetch(
    `spytify_profiles?select=id,username,display_name,email&id=eq.${encodeURIComponent(verifiedUserId)}&limit=1`
  );
  const profile = profRes.ok && Array.isArray(profRes.data) ? profRes.data[0] : null;
  if (!isAuthorizedAdminProfile(profile)) {
    return sendJson(res, 403, { ok: false, error: 'Admin privileges required' });
  }

  const action = typeof body?.action === 'string' ? body.action.trim() : '';

  try {
    if (action === 'verify_admin') {
      return sendJson(res, 200, {
        ok: true,
        admin: {
          id: profile.id,
          username: profile.username || profile.display_name || 'Admin',
          email: profile.email || '',
          isMaster:
            profile.id === 'usr_ea9b7b2f6f64c38be1' ||
            String(profile.email || '').toLowerCase() === 'lenguyenminhtriet2077@gmail.com',
        },
      });
    }

    if (action === 'publish_config') {
      const sanitized = sanitizePublishedRemoteConfig(body?.config);
      if (!sanitized.ok) {
        return sendJson(res, 400, { ok: false, error: sanitized.error });
      }
      const cleanConfig = sanitized.config;
      const nowIso = new Date().toISOString();

      const dmRes = await supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates',
        body: {
          id: 'remote_config_current',
          room_id: 'spytify_system_remote_config',
          sender_id: 'admin_master',
          receiver_id: 'all_clients',
          sender_username: 'Admin Master',
          sender_display_name: 'Admin Master',
          content: JSON.stringify(cleanConfig),
          sent_at: nowIso,
        },
      });

      const appCfgRes = await supabaseServiceFetch('app_remote_config?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates',
        body: {
          id: 'current',
          config_data: cleanConfig,
          updated_at: nowIso,
          updated_by: 'Spytify Admin',
        },
      }).catch(() => ({ ok: false }));

      if (!dmRes.ok && !appCfgRes.ok) {
        return sendJson(res, 502, {
          ok: false,
          error: 'Failed to persist remote config to Supabase',
        });
      }

      return sendJson(res, 200, { ok: true, config: cleanConfig });
    }

    if (action === 'stats') {
      const [usersRes, serversRes] = await Promise.all([
        supabaseServiceFetch('spytify_profiles?select=id&limit=1', {
          prefer: 'count=exact',
        }),
        supabaseServiceFetch(
          'spytify_direct_messages?select=id&room_id=eq.spytify_servers_registry&limit=1',
          { prefer: 'count=exact' }
        ),
      ]);

      const userCount = parseExactCount(usersRes.contentRange);
      const serverCount = parseExactCount(serversRes.contentRange);
      const onlineCount = Math.max(1, Math.floor((userCount || 5) * 0.4));

      const livekitPool = {
        primary: Boolean(
          String(process.env.LIVEKIT_URL || '').trim() &&
            String(process.env.LIVEKIT_API_KEY || '').trim() &&
            String(process.env.LIVEKIT_API_SECRET || '').trim()
        ),
        backup: Boolean(
          String(process.env.LIVEKIT_BACKUP_URL || '').trim() &&
            String(process.env.LIVEKIT_BACKUP_API_KEY || '').trim() &&
            String(process.env.LIVEKIT_BACKUP_API_SECRET || '').trim()
        ),
      };

      return sendJson(res, 200, {
        ok: true,
        userCount,
        serverCount,
        onlineCount,
        livekitPool,
      });
    }

    return sendJson(res, 400, { ok: false, error: 'Unknown admin-config action' });
  } catch (err) {
    return sendJson(res, 502, {
      ok: false,
      error: err?.message || 'Admin config request failed',
    });
  }
}
