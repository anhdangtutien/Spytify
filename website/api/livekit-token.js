import {
  applyCors,
  authenticateApiCaller,
  buildSupabaseRestHeaders,
  checkDistributedRateLimit,
  getSupabaseServerConfig,
  isUserInIdPair,
  readJsonBody,
  resolveVerifiedSpytifyUserId,
  sendJson,
  signLiveKitJwt,
  verifyClientAttestation,
} from './_security.js';
import { loadEntitlements } from './_entitlements.js';

const LIVEKIT_ROOM_NAME_RE = /^spytify_(?:srv|dm)_[A-Za-z0-9_-]{3,120}$/;
const OFFICIAL_SERVER_ID = 'srv_spytify_official';
const MAX_BODY_BYTES = 16 * 1024;
const MS_PER_WEEK = 7 * 24 * 60 * 60 * 1000;

export function validateLiveKitRoomName(roomName) {
  return typeof roomName === 'string' && LIVEKIT_ROOM_NAME_RE.test(roomName.trim());
}

export function isUserAuthorizedForDmVoiceRoom(roomName, userId) {
  if (typeof roomName !== 'string' || typeof userId !== 'string') return false;
  const cleanRoom = roomName.trim();
  const cleanUser = userId.trim();
  if (!cleanUser || !cleanRoom.startsWith('spytify_dm_')) return false;

  let rest = cleanRoom;
  if (rest.startsWith('spytify_dm_dm_voice_dm_')) {
    rest = rest.slice('spytify_dm_dm_voice_dm_'.length);
  } else if (rest.startsWith('spytify_dm_dm_voice_')) {
    rest = rest.slice('spytify_dm_dm_voice_'.length);
  } else if (rest.startsWith('spytify_dm_dm_')) {
    rest = rest.slice('spytify_dm_dm_'.length);
  } else {
    rest = rest.slice('spytify_dm_'.length);
  }

  return isUserInIdPair(rest, cleanUser);
}

async function fetchServerRecordFromSupabase(serverId) {
  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const { url } = getSupabaseServerConfig();
  if (!serviceRoleKey || !url || !serverId) return null;

  const cleanId = String(serverId).trim();
  const headers = buildSupabaseRestHeaders(serviceRoleKey);

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const res = await fetch(
      `${url}/rest/v1/spytify_community_servers?select=server_data,deleted&id=eq.${encodeURIComponent(cleanId)}&limit=1`,
      { method: 'GET', headers, signal: controller.signal }
    );
    clearTimeout(timer);
    if (res.ok) {
      const rows = await res.json();
      if (Array.isArray(rows) && rows[0]) {
        if (rows[0].deleted) return { id: cleanId, deleted: true };
        const parsed =
          typeof rows[0].server_data === 'string'
            ? JSON.parse(rows[0].server_data)
            : rows[0].server_data;
        if (parsed?.id) return parsed;
      }
    }
  } catch {}

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const res = await fetch(
      `${url}/rest/v1/spytify_direct_messages?select=content&id=eq.${encodeURIComponent(`srv_reg_${cleanId}`)}&limit=1`,
      { method: 'GET', headers, signal: controller.signal }
    );
    clearTimeout(timer);
    if (res.ok) {
      const rows = await res.json();
      if (Array.isArray(rows) && rows[0]?.content) {
        const parsed =
          typeof rows[0].content === 'string'
            ? JSON.parse(rows[0].content)
            : rows[0].content;
        if (parsed?.id) return parsed;
      }
    }
  } catch {}

  return null;
}

async function findServerRecordMatchingRoomFromSupabase(roomName) {
  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const { url } = getSupabaseServerConfig();
  if (!serviceRoleKey || !url) return null;
  const headers = buildSupabaseRestHeaders(serviceRoleKey);

  const matchInList = (servers) => {
    for (const srv of servers) {
      if (srv?.id && roomName.startsWith(`spytify_srv_${srv.id}_`)) {
        return srv;
      }
    }
    return null;
  };

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const res = await fetch(
      `${url}/rest/v1/spytify_community_servers?select=id,server_data,deleted&deleted=eq.false&limit=250`,
      { method: 'GET', headers, signal: controller.signal }
    );
    clearTimeout(timer);
    if (res.ok) {
      const rows = await res.json();
      if (Array.isArray(rows) && rows.length > 0) {
        const servers = rows
          .map((r) => (typeof r?.server_data === 'string' ? JSON.parse(r.server_data) : r?.server_data))
          .filter(Boolean);
        const hit = matchInList(servers);
        if (hit) return hit;
      }
    }
  } catch {}

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const res = await fetch(
      `${url}/rest/v1/spytify_direct_messages?select=content&room_id=eq.spytify_servers_registry&limit=250`,
      { method: 'GET', headers, signal: controller.signal }
    );
    clearTimeout(timer);
    if (res.ok) {
      const rows = await res.json();
      if (Array.isArray(rows)) {
        const servers = rows
          .map((r) => {
            try {
              return typeof r?.content === 'string' ? JSON.parse(r.content) : r?.content;
            } catch {
              return null;
            }
          })
          .filter(Boolean);
        const hit = matchInList(servers);
        if (hit) return hit;
      }
    }
  } catch {}

  return null;
}

export async function authorizeLiveKitRoomAccess({
  roomName,
  userId,
  serverId,
  fetchServerRecord = fetchServerRecordFromSupabase,
  findMatchingServer = findServerRecordMatchingRoomFromSupabase,
}) {
  const cleanRoom = String(roomName || '').trim();
  const cleanUser = String(userId || '').trim();
  if (!cleanRoom || !cleanUser) {
    return { ok: false, status: 403, error: 'Forbidden room access' };
  }

  if (cleanRoom.startsWith('spytify_dm_')) {
    if (!isUserAuthorizedForDmVoiceRoom(cleanRoom, cleanUser)) {
      return { ok: false, status: 403, error: 'You are not a participant of this DM voice room' };
    }
    return { ok: true };
  }

  if (cleanRoom.startsWith('spytify_srv_')) {
    const cleanSrvId = typeof serverId === 'string' ? serverId.trim() : '';
    if (cleanSrvId && !cleanRoom.startsWith(`spytify_srv_${cleanSrvId}_`)) {
      return { ok: false, status: 403, error: 'Mismatched serverId for voice room' };
    }

    let server = cleanSrvId
      ? await fetchServerRecord(cleanSrvId)
      : await findMatchingServer(cleanRoom);

    if (!server && cleanRoom.startsWith(`spytify_srv_${OFFICIAL_SERVER_ID}_`)) {
      server = await fetchServerRecord(OFFICIAL_SERVER_ID);
      if (!server) {
        return { ok: true };
      }
    }

    if (!server || server.deleted) {
      return { ok: false, status: 403, error: 'Server not found or deleted' };
    }

    const isOwner = server.owner_id === cleanUser;
    const isKicked = Array.isArray(server.kicked_ids) && server.kicked_ids.includes(cleanUser);
    const isMember = Array.isArray(server.member_ids) && server.member_ids.includes(cleanUser);
    const isMod = Array.isArray(server.moderator_ids) && server.moderator_ids.includes(cleanUser);

    if (!isOwner && isKicked) {
      return { ok: false, status: 403, error: 'You are kicked from this server' };
    }

    if (server.id === OFFICIAL_SERVER_ID) {
      return { ok: true };
    }

    if (!isOwner && !isMember && !isMod) {
      return { ok: false, status: 403, error: 'You are not a member of this server voice room' };
    }

    return { ok: true };
  }

  return { ok: false, status: 403, error: 'Invalid voice room scope' };
}

export function getServerLiveKitPools() {
  const rawPoolsJson = process.env.LIVEKIT_POOLS_JSON?.trim();
  if (rawPoolsJson) {
    try {
      const parsed = JSON.parse(rawPoolsJson);
      if (Array.isArray(parsed)) {
        const clean = parsed
          .map((item) => ({
            url: String(item?.url || '').trim(),
            apiKey: String(item?.apiKey || '').trim(),
            apiSecret: String(item?.apiSecret || '').trim(),
          }))
          .filter((item) => item.url && item.apiKey && item.apiSecret);
        if (clean.length > 0) return clean;
      }
    } catch {}
  }

  const pools = [];
  const primaryUrl = process.env.LIVEKIT_URL?.trim();
  const primaryKey = process.env.LIVEKIT_API_KEY?.trim();
  const primarySecret = process.env.LIVEKIT_API_SECRET?.trim();
  if (primaryUrl && primaryKey && primarySecret) {
    pools.push({ url: primaryUrl, apiKey: primaryKey, apiSecret: primarySecret });
  }

  const backupUrl = process.env.LIVEKIT_BACKUP_URL?.trim();
  const backupKey = process.env.LIVEKIT_BACKUP_API_KEY?.trim();
  const backupSecret = process.env.LIVEKIT_BACKUP_API_SECRET?.trim();
  if (backupUrl && backupKey && backupSecret) {
    pools.push({ url: backupUrl, apiKey: backupKey, apiSecret: backupSecret });
  }

  return pools;
}

export function getWeeklyPoolOrder(count, nowMs = Date.now()) {
  if (count <= 1) return [0];
  const startIndex = Math.floor(nowMs / MS_PER_WEEK) % count;
  return Array.from({ length: count }, (_, offset) => (startIndex + offset) % count);
}

const DB_POOL_CACHE_TTL_MS = 60_000;
let cachedDbLiveKitPools = [];
let cachedDbLiveKitPoolsAt = 0;

export function resetLiveKitPoolCacheForTests() {
  cachedDbLiveKitPools = [];
  cachedDbLiveKitPoolsAt = 0;
}

export async function getDatabaseLiveKitPools() {
  const now = Date.now();
  if (cachedDbLiveKitPoolsAt > 0 && now - cachedDbLiveKitPoolsAt < DB_POOL_CACHE_TTL_MS) {
    return cachedDbLiveKitPools;
  }

  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const { url } = getSupabaseServerConfig();
  if (!serviceRoleKey || !url) return [];

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 4000);
    const res = await fetch(
      `${url}/rest/v1/spytify_livekit_pools?select=id,url,api_key,api_secret,enabled,is_primary&enabled=eq.true&order=is_primary.desc,updated_at.asc`,
      {
        method: 'GET',
        headers: buildSupabaseRestHeaders(serviceRoleKey),
        signal: controller.signal,
      }
    );
    clearTimeout(timer);
    if (!res.ok) return cachedDbLiveKitPools;
    const rows = await res.json();
    const clean = Array.isArray(rows)
      ? rows
          .map((row) => ({
            url: String(row?.url || '').trim(),
            apiKey: String(row?.api_key || '').trim(),
            apiSecret: String(row?.api_secret || '').trim(),
          }))
          .filter((item) => item.url && item.apiKey && item.apiSecret)
      : [];
    cachedDbLiveKitPools = clean;
    cachedDbLiveKitPoolsAt = now;
    return clean;
  } catch {
    return cachedDbLiveKitPools;
  }
}

export async function getAllActiveLiveKitPools() {
  const envPools = getServerLiveKitPools();
  const dbPools = await getDatabaseLiveKitPools();
  const combined = [];
  const seen = new Set();
  for (const pool of [...dbPools, ...envPools]) {
    const key = pool.url.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      combined.push(pool);
    }
  }
  return combined;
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

  const attest = verifyClientAttestation(req, '/api/livekit-token');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  if (!(await checkDistributedRateLimit(req, res, { bucket: 'lk_ip', limit: 20, windowMs: 60_000 }))) {
    return;
  }

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }

  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'lk_usr',
      limit: 15,
      windowMs: 60_000,
      keySuffix: auth.userId,
    }))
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

  const roomName = typeof body?.roomName === 'string' ? body.roomName.trim() : '';
  if (!validateLiveKitRoomName(roomName)) {
    return sendJson(res, 400, { ok: false, error: 'Invalid LiveKit roomName' });
  }

  const pools = await getAllActiveLiveKitPools();
  if (pools.length === 0) {
    return sendJson(res, 503, {
      ok: false,
      configured: false,
      error: 'LiveKit SFU is not configured on server',
    });
  }

  const rawOffset = Number(body?.poolOffset);
  const offset = Number.isFinite(rawOffset)
    ? Math.max(0, Math.min(pools.length - 1, Math.floor(rawOffset)))
    : 0;
  const order = getWeeklyPoolOrder(pools.length);
  const selectedPoolIndex = order[offset] ?? 0;
  const pool = pools[selectedPoolIndex];

  const verifiedIdentity = await resolveVerifiedSpytifyUserId(
    auth,
    typeof body?.participantId === 'string' ? body.participantId : ''
  );
  if (!verifiedIdentity) {
    return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
  }

  const roomAuth = await authorizeLiveKitRoomAccess({
    roomName,
    userId: verifiedIdentity,
    serverId: typeof body?.serverId === 'string' ? body.serverId : undefined,
  });
  if (!roomAuth.ok) {
    return sendJson(res, roomAuth.status || 403, { ok: false, error: roomAuth.error || 'Forbidden' });
  }

  const rawName = typeof body?.participantName === 'string' ? body.participantName.trim() : '';
  const participantName = rawName.replace(/[\u0000-\u001f\u007f]/g, '').slice(0, 64) || verifiedIdentity;

  // Không đọc được gói thì vẫn cho vào phòng, chỉ chia sẻ màn hình ở mức Free.
  const { entitlements } = await loadEntitlements(verifiedIdentity);
  const token = signLiveKitJwt({
    apiKey: pool.apiKey,
    apiSecret: pool.apiSecret,
    identity: verifiedIdentity,
    name: participantName,
    roomName,
  });

  res.setHeader('Cache-Control', 'no-store');
  return sendJson(res, 200, {
    ok: true,
    token,
    serverUrl: pool.url,
    identity: verifiedIdentity,
    poolCount: pools.length,
    poolIndex: selectedPoolIndex,
    entitlements: {
      tier: entitlements.tier,
      maxScreenShareResolution: entitlements.maxScreenShareResolution,
      maxScreenShareFps: entitlements.maxScreenShareFps,
      allowedScreenSharePresets: entitlements.allowedScreenSharePresets,
    },
  });
}
