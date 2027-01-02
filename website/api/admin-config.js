import {
  applyCors,
  authenticateApiCaller,
  buildSupabaseRestHeaders,
  checkDistributedRateLimit,
  getSupabaseServerConfig,
  readJsonBody,
  resolveVerifiedSpytifyUserId,
  sendJson,
  verifyClientAttestation,
} from './_security.js';
import {
  ADMIN_READ_ACTIONS,
  ADMIN_WRITE_ACTIONS,
  AdminError,
  audit,
  premiumStats,
  runAdminAction,
} from './_admin-actions.js';
import {
  ADMIN_CONFIRM_HEADER,
  ADMIN_SESSION_HEADER,
  LOGOUT_PAGE,
  PROOF_ACTIONS,
  gateAdminAction,
  loginWithGoogle,
  logoutByLink,
  readAdminCaller,
  resolveAccess,
} from './_admin-access.js';
import { CONFIG_ID } from './_theme-schedule.js';

const MAX_BODY_BYTES = 128 * 1024;
const DEFAULT_ADMIN_EMAILS = ['lenguyenminhtriet2077@gmail.com', 'spytifycorp@gmail.com'];
const DEFAULT_ADMIN_USER_IDS = ['usr_ea9b7b2f6f64c38be1', 'usr_9481e0971887170122'];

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

export function getAdminOwners(env = process.env) {
  const rawEmails = String(env?.SPYTIFY_ADMIN_EMAILS || '').trim();
  const rawIds = String(env?.SPYTIFY_ADMIN_USER_IDS || '').trim();
  return {
    emails: (rawEmails ? rawEmails.split(',') : DEFAULT_ADMIN_EMAILS)
      .map((e) => e.trim().toLowerCase())
      .filter(Boolean),
    ids: (rawIds ? rawIds.split(',') : DEFAULT_ADMIN_USER_IDS)
      .map((id) => id.trim())
      .filter(Boolean),
  };
}

export function isAuthorizedAdminProfile(profile, env = process.env, auth = null) {
  if (!profile || typeof profile !== 'object') return false;
  const owners = getAdminOwners(env);
  const allowedEmails = new Set(owners.emails);
  const allowedIds = new Set(owners.ids);

  const profileId = typeof profile.id === 'string' ? profile.id.trim() : '';
  const profileEmail = typeof profile.email === 'string' ? profile.email.trim().toLowerCase() : '';

  if (profileId && allowedIds.has(profileId)) return true;

  if (!auth) {
    return Boolean(profileEmail && allowedEmails.has(profileEmail));
  }

  // Email-based admin access is only trusted when Supabase/Google verified the
  // caller's email. A password session can never turn a claimed email into admin.
  const verifiedEmail =
    auth.authType === 'supabase' && auth.emailVerified === true && typeof auth.email === 'string'
      ? auth.email.trim().toLowerCase()
      : '';
  return Boolean(verifiedEmail && allowedEmails.has(verifiedEmail));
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

export function maskApiKey(key) {
  const clean = String(key || '').trim();
  if (!clean) return '***';
  if (clean.length <= 8) return `${clean.slice(0, 2)}***`;
  return `${clean.slice(0, 5)}***${clean.slice(-3)}`;
}

export function isValidLiveKitWssUrl(rawUrl) {
  if (typeof rawUrl !== 'string') return false;
  const trimmed = rawUrl.trim();
  if (!trimmed || trimmed.includes('@') || /[\s\u0000-\u001f\u007f]/.test(trimmed)) {
    return false;
  }
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol !== 'wss:') return false;
    const host = parsed.hostname.toLowerCase();
    if (!host || !host.includes('.')) return false;
    if (
      host === 'localhost' ||
      host.endsWith('.local') ||
      host.endsWith('.internal') ||
      /^\d+\.\d+\.\d+\.\d+$/.test(host) ||
      host.startsWith('[')
    ) {
      return false;
    }
    return true;
  } catch {
    return false;
  }
}

export function getVercelEnvLiveKitPools(env = process.env) {
  const pools = [];
  const rawPoolsJson = String(env?.LIVEKIT_POOLS_JSON || '').trim();
  if (rawPoolsJson) {
    try {
      const parsed = JSON.parse(rawPoolsJson);
      if (Array.isArray(parsed)) {
        parsed.forEach((item, idx) => {
          const url = String(item?.url || '').trim();
          const apiKey = String(item?.apiKey || '').trim();
          const apiSecret = String(item?.apiSecret || '').trim();
          if (url && apiKey && apiSecret) {
            pools.push({
              id: `env_json_${idx + 1}`,
              name: String(item?.name || `Vercel Pool #${idx + 1}`).trim(),
              url,
              apiKeyPreview: maskApiKey(apiKey),
              enabled: true,
              isPrimary: idx === 0,
              source: 'vercel',
            });
          }
        });
      }
    } catch {}
  }

  const pUrl = String(env?.LIVEKIT_URL || '').trim();
  const pKey = String(env?.LIVEKIT_API_KEY || '').trim();
  const pSec = String(env?.LIVEKIT_API_SECRET || '').trim();
  if (pUrl && pKey && pSec && !pools.some((p) => p.url.toLowerCase() === pUrl.toLowerCase())) {
    pools.push({
      id: 'env_primary',
      name: 'LiveKit SFU 1 (Vercel Primary)',
      url: pUrl,
      apiKeyPreview: maskApiKey(pKey),
      enabled: true,
      isPrimary: pools.length === 0,
      source: 'vercel',
    });
  }

  const bUrl = String(env?.LIVEKIT_BACKUP_URL || '').trim();
  const bKey = String(env?.LIVEKIT_BACKUP_API_KEY || '').trim();
  const bSec = String(env?.LIVEKIT_BACKUP_API_SECRET || '').trim();
  if (bUrl && bKey && bSec && !pools.some((p) => p.url.toLowerCase() === bUrl.toLowerCase())) {
    pools.push({
      id: 'env_backup',
      name: 'LiveKit SFU 2 (Vercel Backup)',
      url: bUrl,
      apiKeyPreview: maskApiKey(bKey),
      enabled: true,
      isPrimary: pools.length === 0,
      source: 'vercel',
    });
  }

  return pools;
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
      contentRange: res.headers?.get?.('content-range') || null,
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

function validateAdminRequestPayload(action, payload) {
  if (action === 'publish_config') {
    const sanitized = sanitizePublishedRemoteConfig(payload?.config);
    return sanitized.ok ? null : sanitized.error;
  }
  if (action === 'upsert_livekit_pool') {
    const rawPool = payload?.pool && typeof payload.pool === 'object' ? payload.pool : payload;
    const name = String(rawPool?.name || '').trim();
    const url = String(rawPool?.url || '').trim();
    if (!name) return 'Tên máy chủ LiveKit không được để trống';
    if (!isValidLiveKitWssUrl(url)) {
      return 'URL LiveKit phải bắt đầu bằng wss:// và là domain công khai hợp lệ';
    }
    return null;
  }
  if (action === 'delete_livekit_pool') {
    const poolId = typeof payload?.id === 'string' ? payload.id.trim() : '';
    if (!poolId || !/^lk_[a-zA-Z0-9_-]{3,64}$/.test(poolId)) {
      return 'Invalid LiveKit pool id';
    }
    return null;
  }
  return null;
}

const publicAdmin = (profile, access) => ({
  id: profile.id,
  username: profile.username || profile.display_name || 'Admin',
  email: profile.email || '',
  role: access.role,
  waiting: Boolean(access.waiting),
  twoFactorEnabled: Boolean(profile.two_factor_enabled && profile.two_factor_secret),
  isMaster:
    profile.id === 'usr_ea9b7b2f6f64c38be1' ||
    String(profile.email || '').toLowerCase() === 'lenguyenminhtriet2077@gmail.com',
});

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'GET, POST, OPTIONS',
    allowHeaders: `Content-Type, Authorization, ${ADMIN_SESSION_HEADER}, ${ADMIN_CONFIRM_HEADER}, x-spytify-client-ts, x-spytify-client-sig`,
  });
  if (cors.handled) return;

  if (req.method === 'GET') {
    res.statusCode = 200;
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.setHeader('Cache-Control', 'no-store');
    res.end(LOGOUT_PAGE);
    return;
  }

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  res.setHeader('Cache-Control', 'no-store');

  if (!String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim()) {
    return sendJson(res, 503, { ok: false, error: 'Server service role key not configured' });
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

  const action = typeof body?.action === 'string' ? body.action.trim() : '';

  if (action === 'logout_all_by_link') {
    if (
      !(await checkDistributedRateLimit(req, res, {
        bucket: 'admin_logout_link',
        limit: 10,
        windowMs: 10 * 60_000,
        failClosed: true,
      }))
    ) {
      return;
    }
    try {
      const result = await logoutByLink(body?.token);
      return sendJson(res, 200, { ok: true, ...result });
    } catch (err) {
      if (err instanceof AdminError) {
        return sendJson(res, err.status, {
          ok: false,
          error: err.message,
          ...(err.code ? { code: err.code } : {}),
        });
      }
      return sendJson(res, 502, { ok: false, error: err?.message || 'Logout failed' });
    }
  }

  const attest = verifyClientAttestation(req, '/api/admin-config');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  if (action === 'login_with_google') {
    if (
      !(await checkDistributedRateLimit(req, res, {
        bucket: 'admin_google_login',
        limit: 10,
        windowMs: 10 * 60_000,
        failClosed: true,
      }))
    ) {
      return;
    }
    try {
      const { profile, ...session } = await loginWithGoogle({
        req,
        body,
        isOwner: (candidate, google) => isAuthorizedAdminProfile(candidate, process.env, google),
      });
      return sendJson(res, 200, { ok: true, ...session, admin: publicAdmin(profile, { role: session.role }) });
    } catch (err) {
      const known = err instanceof AdminError;
      return sendJson(res, known ? err.status : 502, { ok: false, error: err?.message || 'Google login failed' });
    }
  }

  const auth = readAdminCaller(req) || (await authenticateApiCaller(req));
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }

  const verifiedUserId =
    auth.authType === 'admin_session' ? auth.userId : await resolveVerifiedSpytifyUserId(auth);
  if (!verifiedUserId) {
    return sendJson(res, 401, { ok: false, error: 'Verified user account required' });
  }

  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'admin_cfg',
      limit: 120,
      windowMs: 60_000,
      keySuffix: verifiedUserId,
    }))
  ) {
    return;
  }

  const profRes = await supabaseServiceFetch(
    `spytify_profiles?select=id,username,display_name,email,google_id,token_version,two_factor_enabled,two_factor_secret&id=eq.${encodeURIComponent(verifiedUserId)}&limit=1`
  );
  const profile = profRes.ok && Array.isArray(profRes.data) ? profRes.data[0] : null;
  const owners = getAdminOwners(process.env);
  const isOwner = isAuthorizedAdminProfile(profile, process.env, auth);
  let access;
  try {
    access = await resolveAccess(profile, auth, isOwner);
  } catch (err) {
    if (err instanceof AdminError) {
      return sendJson(res, err.status, { ok: false, error: err.message, ...(err.code ? { code: err.code } : {}) });
    }
    return sendJson(res, 502, { ok: false, error: err?.message || 'Failed to resolve admin access' });
  }
  if (!access) {
    return sendJson(res, 403, { ok: false, error: 'Admin privileges required' });
  }

  if (action === 'verify_admin') {
    return sendJson(res, 200, {
      ok: true,
      adminSession: true,
      admin: publicAdmin(profile, access),
    });
  }

  if (PROOF_ACTIONS.has(action)) {
    if (
      !(await checkDistributedRateLimit(req, res, {
        bucket: 'admin_proof',
        limit: 10,
        windowMs: 10 * 60_000,
        keySuffix: profile.id,
        failClosed: true,
      }))
    ) {
      return;
    }
  }

  const execute = async (execAction, execBody) => {
    let captured = { status: 500, payload: { ok: false, error: 'Empty response' } };
    const fakeRes = {
      setHeader() {},
      end(text) {
        try {
          captured.payload = JSON.parse(text);
        } catch {
          captured.payload = { ok: false, error: String(text || '') };
        }
      },
      set statusCode(code) {
        captured.status = code;
      },
      get statusCode() {
        return captured.status;
      },
    };
    await runCoreAction(req, fakeRes, execAction, execBody, { profile, verifiedUserId });
    return captured;
  };

  try {
    const gated = await gateAdminAction({
      req,
      action,
      body,
      profile,
      auth,
      access,
      owners,
      validate: validateAdminRequestPayload,
      execute,
    });
    if (gated !== null) {
      return sendJson(res, 200, { ok: true, ...gated });
    }
    const { status, payload } = await execute(action, body);
    return sendJson(res, status, payload);
  } catch (err) {
    if (err instanceof AdminError) {
      return sendJson(res, err.status, {
        ok: false,
        error: err.message,
        ...(err.code ? { code: err.code } : {}),
      });
    }
    return sendJson(res, 502, {
      ok: false,
      error: err?.message || 'Admin config request failed',
    });
  }
}

async function runCoreAction(req, res, action, body, { profile, verifiedUserId }) {
  try {
    const write = Object.hasOwn(ADMIN_WRITE_ACTIONS, action) ? ADMIN_WRITE_ACTIONS[action] : null;
    const run = write || (Object.hasOwn(ADMIN_READ_ACTIONS, action) ? ADMIN_READ_ACTIONS[action] : null);
    if (run) {
      if (
        write &&
        !(await checkDistributedRateLimit(req, res, {
          bucket: 'admin_write',
          limit: 30,
          windowMs: 60_000,
          keySuffix: verifiedUserId,
        }))
      ) {
        return;
      }
      const { status, payload } = await runAdminAction(run, {
        body,
        admin: { id: profile.id, username: profile.username || profile.display_name || '' },
        isAdminProfile: (target) => isAuthorizedAdminProfile(target),
        fetchPage: async (path) => {
          const page = await supabaseServiceFetch(path, { prefer: 'count=exact' });
          if (!page.ok || !Array.isArray(page.data)) {
            throw new Error('Supabase từ chối yêu cầu. Kiểm tra đã chạy supabase_premium_and_admin.sql chưa.');
          }
          return { rows: page.data, total: parseExactCount(page.contentRange) };
        },
      });
      return sendJson(res, status, payload);
    }

    if (action === 'publish_config') {
      const sanitized = sanitizePublishedRemoteConfig(body?.config);
      if (!sanitized.ok) {
        return sendJson(res, 400, { ok: false, error: sanitized.error });
      }
      const cleanConfig = sanitized.config;
      // Lịch theme lưu bằng action riêng. Giữ nguyên ở đây để phát hành hay gửi
      // thông báo không xóa mất nó.
      const storedRes = await supabaseServiceFetch(
        `spytify_direct_messages?select=content&id=eq.${CONFIG_ID}&limit=1`
      );
      if (!storedRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Không đọc được cấu hình đang lưu nên chưa ghi gì. Hãy thử lại.' });
      }
      try {
        const raw = storedRes.data?.[0]?.content;
        const stored = typeof raw === 'string' ? JSON.parse(raw) : raw;
        if (stored?.themeSchedule) cleanConfig.themeSchedule = stored.themeSchedule;
      } catch {}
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

      const logged = await audit(profile, 'publish_config', 'remote_config', cleanConfig.version, {
        after: {
          version: cleanConfig.version,
          maintenanceMode: cleanConfig.maintenanceMode,
          broadcastActive: Boolean(cleanConfig.broadcast?.active),
          broadcastTitle: cleanConfig.broadcast?.title || null,
        },
      });
      return sendJson(res, 200, { ok: true, config: cleanConfig, ...logged });
    }

    if (action === 'list_livekit_pools') {
      const envPools = getVercelEnvLiveKitPools();
      const dbRes = await supabaseServiceFetch(
        'spytify_livekit_pools?select=id,name,url,api_key,enabled,is_primary,updated_at&order=is_primary.desc,updated_at.asc'
      ).catch(() => ({ ok: false, data: [] }));

      const dbPools =
        dbRes.ok && Array.isArray(dbRes.data)
          ? dbRes.data.map((row) => ({
              id: String(row.id),
              name: String(row.name || 'LiveKit Vault Node'),
              url: String(row.url || ''),
              apiKeyPreview: maskApiKey(row.api_key),
              enabled: Boolean(row.enabled),
              isPrimary: Boolean(row.is_primary),
              source: 'database',
              updatedAt: row.updated_at || undefined,
            }))
          : [];

      const mergedMap = new Map();
      for (const p of [...dbPools, ...envPools]) {
        const key = p.url.toLowerCase();
        if (!mergedMap.has(key) && p.enabled) {
          mergedMap.set(key, p);
        }
      }

      return sendJson(res, 200, {
        ok: true,
        pools: dbPools,
        envPools,
        totalActive: mergedMap.size,
      });
    }

    if (action === 'upsert_livekit_pool') {
      const rawPool = body?.pool && typeof body.pool === 'object' ? body.pool : body;
      const rawId = typeof rawPool?.id === 'string' ? rawPool.id.trim() : '';
      const poolId = rawId && /^lk_[a-zA-Z0-9_-]{3,64}$/.test(rawId)
        ? rawId
        : `lk_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
      const name = String(rawPool?.name || '').trim().slice(0, 80);
      const url = String(rawPool?.url || '').trim();
      const apiKey = typeof rawPool?.apiKey === 'string' ? rawPool.apiKey.trim() : '';
      const apiSecret = typeof rawPool?.apiSecret === 'string' ? rawPool.apiSecret.trim() : '';
      const enabled = rawPool?.enabled !== false;
      const isPrimary = Boolean(rawPool?.isPrimary);

      if (!name) {
        return sendJson(res, 400, { ok: false, error: 'Tên máy chủ LiveKit không được để trống' });
      }
      if (!isValidLiveKitWssUrl(url)) {
        return sendJson(res, 400, { ok: false, error: 'URL LiveKit phải bắt đầu bằng wss:// và là domain công khai hợp lệ' });
      }

      const existingRes = await supabaseServiceFetch(
        `spytify_livekit_pools?select=id,api_key,api_secret&id=eq.${encodeURIComponent(poolId)}&limit=1`
      );
      const existing = existingRes.ok && Array.isArray(existingRes.data) ? existingRes.data[0] : null;
      const finalKey = apiKey || existing?.api_key || '';
      const finalSecret = apiSecret || existing?.api_secret || '';

      if (!finalKey || !finalSecret) {
        return sendJson(res, 400, {
          ok: false,
          error: 'Vui lòng nhập đầy đủ API Key và API Secret cho node LiveKit mới',
        });
      }

      if (isPrimary) {
        await supabaseServiceFetch(
          `spytify_livekit_pools?id=neq.${encodeURIComponent(poolId)}`,
          { method: 'PATCH', body: { is_primary: false } }
        ).catch(() => {});
      }

      const nowIso = new Date().toISOString();
      const upsertRes = await supabaseServiceFetch('spytify_livekit_pools?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates,return=representation',
        body: {
          id: poolId,
          name,
          url,
          api_key: finalKey,
          api_secret: finalSecret,
          enabled,
          is_primary: isPrimary,
          updated_at: nowIso,
        },
      });
      if (!upsertRes.ok) {
        return sendJson(res, 502, {
          ok: false,
          error: 'Không thể lưu node vào bảng spytify_livekit_pools (hãy chạy SQL Phase 4 nếu chưa tạo bảng)',
        });
      }

      const savedRow = Array.isArray(upsertRes.data) && upsertRes.data[0] ? upsertRes.data[0] : null;
      const poolSummary = {
        id: savedRow?.id || poolId,
        name: savedRow?.name || name,
        url: savedRow?.url || url,
        apiKeyPreview: maskApiKey(finalKey),
        enabled: savedRow?.enabled ?? enabled,
        isPrimary: savedRow?.is_primary ?? isPrimary,
        source: 'database',
        updatedAt: savedRow?.updated_at || nowIso,
      };
      const logged = await audit(profile, 'upsert_livekit_pool', 'livekit_pool', poolSummary.id, {
        after: {
          name: poolSummary.name,
          url: poolSummary.url,
          enabled: poolSummary.enabled,
          isPrimary: poolSummary.isPrimary,
        },
      });
      return sendJson(res, 200, { ok: true, pool: poolSummary, ...logged });
    }

    if (action === 'delete_livekit_pool') {
      const poolId = typeof body?.id === 'string' ? body.id.trim() : '';
      if (!poolId || !/^lk_[a-zA-Z0-9_-]{3,64}$/.test(poolId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid LiveKit pool id' });
      }
      const delRes = await supabaseServiceFetch(
        `spytify_livekit_pools?id=eq.${encodeURIComponent(poolId)}`,
        { method: 'DELETE' }
      );
      if (!delRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to delete LiveKit pool' });
      }
      const logged = await audit(profile, 'delete_livekit_pool', 'livekit_pool', poolId);
      return sendJson(res, 200, { ok: true, id: poolId, ...logged });
    }

    if (action === 'inspect_data') {
      const table = typeof body?.table === 'string' ? body.table.trim() : '';
      const limit = Math.max(1, Math.min(100, Math.floor(Number(body?.limit) || 50)));
      const search = typeof body?.search === 'string' ? body.search.trim().toLowerCase().slice(0, 80) : '';

      if (table === 'profiles') {
        let profInspectRes = await supabaseServiceFetch(
          'spytify_profiles?select=id,username,display_name,email,google_id,two_factor_enabled,updated_at&order=updated_at.desc&limit=100',
          { prefer: 'count=exact' }
        );
        if (!profInspectRes.ok) {
          profInspectRes = await supabaseServiceFetch(
            'spytify_profiles?select=id,username,display_name,email,google_id,updated_at&order=updated_at.desc&limit=100',
            { prefer: 'count=exact' }
          );
        }
        if (!profInspectRes.ok) {
          return sendJson(res, profInspectRes.status || 502, { ok: false, error: 'Failed to inspect profiles' });
        }
        const total = parseExactCount(profInspectRes.contentRange);
        const mapped = (Array.isArray(profInspectRes.data) ? profInspectRes.data : [])
          .map((r) => ({
            id: String(r?.id || ''),
            username: String(r?.username || ''),
            display_name: String(r?.display_name || ''),
            email: r?.email ? String(r.email) : '',
            hasGoogle: Boolean(r?.google_id),
            twoFactorEnabled: Boolean(r?.two_factor_enabled),
            updated_at: r?.updated_at || null,
          }))
          .filter((r) => {
            if (!search) return true;
            return (
              r.id.toLowerCase().includes(search) ||
              r.username.toLowerCase().includes(search) ||
              r.display_name.toLowerCase().includes(search) ||
              r.email.toLowerCase().includes(search)
            );
          })
          .slice(0, limit);

        return sendJson(res, 200, {
          ok: true,
          table: 'profiles',
          total: total || mapped.length,
          rows: mapped,
        });
      }

      if (table === 'servers') {
        const srvInspectRes = await supabaseServiceFetch(
          'spytify_direct_messages?select=id,sender_id,content,sent_at&room_id=eq.spytify_servers_registry&order=sent_at.desc&limit=100',
          { prefer: 'count=exact' }
        );
        if (!srvInspectRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to inspect servers' });
        }
        const total = parseExactCount(srvInspectRes.contentRange);
        const mapped = (Array.isArray(srvInspectRes.data) ? srvInspectRes.data : [])
          .map((row) => {
            let srv = null;
            try {
              srv = typeof row?.content === 'string' ? JSON.parse(row.content) : row?.content;
            } catch {}
            return {
              id: String(srv?.id || row?.id || ''),
              name: String(srv?.name || 'Unnamed'),
              owner_id: String(srv?.owner_id || row?.sender_id || ''),
              memberCount: Array.isArray(srv?.member_ids) ? srv.member_ids.length : 0,
              channelCount: Array.isArray(srv?.channels) ? srv.channels.length : 0,
              deleted: Boolean(srv?.deleted),
              moderated: Boolean(srv?.moderated),
              updated_at: row?.sent_at || null,
            };
          })
          .filter((r) => {
            if (!search) return true;
            return (
              r.id.toLowerCase().includes(search) ||
              r.name.toLowerCase().includes(search) ||
              r.owner_id.toLowerCase().includes(search)
            );
          })
          .slice(0, limit);

        return sendJson(res, 200, {
          ok: true,
          table: 'servers',
          total: total || mapped.length,
          rows: mapped,
        });
      }

      if (table === 'albums') {
        const albInspectRes = await supabaseServiceFetch(
          'spytify_albums?select=id,user_id,title,description,tracks,updated_at&order=updated_at.desc&limit=100',
          { prefer: 'count=exact' }
        );
        if (!albInspectRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to inspect albums' });
        }
        const total = parseExactCount(albInspectRes.contentRange);
        const mapped = (Array.isArray(albInspectRes.data) ? albInspectRes.data : [])
          .map((r) => ({
            id: String(r?.id || ''),
            user_id: String(r?.user_id || ''),
            title: String(r?.title || 'Untitled'),
            description: String(r?.description || '').slice(0, 120),
            trackCount: Array.isArray(r?.tracks) ? r.tracks.length : 0,
            updated_at: r?.updated_at || null,
          }))
          .filter((r) => {
            if (!search) return true;
            return (
              r.id.toLowerCase().includes(search) ||
              r.user_id.toLowerCase().includes(search) ||
              r.title.toLowerCase().includes(search)
            );
          })
          .slice(0, limit);

        return sendJson(res, 200, {
          ok: true,
          table: 'albums',
          total: total || mapped.length,
          rows: mapped,
        });
      }

      if (table === 'livekit_pools') {
        const envPools = getVercelEnvLiveKitPools();
        const dbRes = await supabaseServiceFetch(
          'spytify_livekit_pools?select=id,name,url,api_key,enabled,is_primary,updated_at&order=is_primary.desc,updated_at.asc'
        ).catch(() => ({ ok: false, data: [] }));

        const dbPools =
          dbRes.ok && Array.isArray(dbRes.data)
            ? dbRes.data.map((row) => ({
                id: String(row?.id || ''),
                name: String(row?.name || 'LiveKit Vault Node'),
                url: String(row?.url || ''),
                apiKeyPreview: maskApiKey(row?.api_key),
                enabled: Boolean(row?.enabled),
                isPrimary: Boolean(row?.is_primary),
                source: 'database',
                updated_at: row?.updated_at || null,
              }))
            : [];

        const combined = [...dbPools, ...envPools]
          .filter((r) => {
            if (!search) return true;
            return (
              r.id.toLowerCase().includes(search) ||
              r.name.toLowerCase().includes(search) ||
              r.url.toLowerCase().includes(search)
            );
          })
          .slice(0, limit);

        return sendJson(res, 200, {
          ok: true,
          table: 'livekit_pools',
          total: combined.length,
          rows: combined,
        });
      }

      if (table === 'remote_config') {
        const cfgRes = await supabaseServiceFetch(
          'spytify_direct_messages?select=id,content,sent_at&id=eq.remote_config_current&limit=1'
        );
        if (!cfgRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to inspect remote config' });
        }
        const rows = (Array.isArray(cfgRes.data) ? cfgRes.data : []).map((row) => {
          let parsed = null;
          try {
            parsed = typeof row?.content === 'string' ? JSON.parse(row.content) : row?.content;
            if (parsed && typeof parsed === 'object') {
              parsed.livekitServers = [];
            }
          } catch {}
          return {
            id: String(row?.id || 'remote_config_current'),
            sent_at: row?.sent_at || null,
            config: parsed,
          };
        });
        return sendJson(res, 200, {
          ok: true,
          table: 'remote_config',
          total: rows.length,
          rows,
        });
      }

      return sendJson(res, 400, { ok: false, error: 'Unsupported table for inspection' });
    }

    if (action === 'stats') {
      const [usersRes, serversRes, dbPoolsRes, premium] = await Promise.all([
        supabaseServiceFetch('spytify_profiles?select=id&limit=1', {
          prefer: 'count=exact',
        }),
        supabaseServiceFetch(
          'spytify_direct_messages?select=id&room_id=eq.spytify_servers_registry&limit=1',
          { prefer: 'count=exact' }
        ),
        supabaseServiceFetch(
          'spytify_livekit_pools?select=id,url&enabled=eq.true'
        ).catch(() => ({ ok: false, data: [] })),
        premiumStats(async (path) => {
          const counted = await supabaseServiceFetch(path, { prefer: 'count=exact' }).catch(() => null);
          return counted?.ok ? parseExactCount(counted.contentRange) : null;
        }),
      ]);

      const userCount = parseExactCount(usersRes.contentRange);
      const serverCount = parseExactCount(serversRes.contentRange);

      const envPools = getVercelEnvLiveKitPools();
      const dbPoolRows = dbPoolsRes.ok && Array.isArray(dbPoolsRes.data) ? dbPoolsRes.data : [];
      const uniqueUrls = new Set([
        ...envPools.map((p) => p.url.toLowerCase()),
        ...dbPoolRows.map((r) => String(r?.url || '').trim().toLowerCase()).filter(Boolean),
      ]);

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
        envCount: envPools.length,
        dbCount: dbPoolRows.length,
        totalActive: uniqueUrls.size,
      };

      return sendJson(res, 200, {
        ok: true,
        userCount,
        serverCount,
        // Máy chủ không đếm người đang online; bản cũ trả 40% số tài khoản.
        onlineCount: null,
        livekitPool,
        ...premium,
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
