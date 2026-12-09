import {
  applyCors,
  authenticateApiCaller,
  checkRateLimit,
  readJsonBody,
  resolveVerifiedSpytifyUserId,
  sendJson,
  signLiveKitJwt,
} from './_security.js';

const LIVEKIT_ROOM_NAME_RE = /^spytify_(?:srv|dm)_[A-Za-z0-9_-]{3,120}$/;
const MAX_BODY_BYTES = 16 * 1024;
const MS_PER_WEEK = 7 * 24 * 60 * 60 * 1000;

export function validateLiveKitRoomName(roomName) {
  return typeof roomName === 'string' && LIVEKIT_ROOM_NAME_RE.test(roomName.trim());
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

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization',
  });
  if (cors.handled) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  if (!checkRateLimit(req, res, { bucket: 'lk_ip', limit: 20, windowMs: 60_000 })) {
    return;
  }

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }

  if (
    !checkRateLimit(req, res, {
      bucket: 'lk_usr',
      limit: 15,
      windowMs: 60_000,
      keySuffix: auth.userId,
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

  const roomName = typeof body?.roomName === 'string' ? body.roomName.trim() : '';
  if (!validateLiveKitRoomName(roomName)) {
    return sendJson(res, 400, { ok: false, error: 'Invalid LiveKit roomName' });
  }

  const pools = getServerLiveKitPools();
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

  const rawName = typeof body?.participantName === 'string' ? body.participantName.trim() : '';
  const participantName = rawName.replace(/[\u0000-\u001f\u007f]/g, '').slice(0, 64) || verifiedIdentity;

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
  });
}
