import {
  applyCors,
  authenticateApiCaller,
  buildSupabaseRestHeaders,
  checkDistributedRateLimit,
  escapeLikePattern,
  getSupabaseServerConfig,
  isUserInIdPair,
  rateLimitAccountKey,
  readJsonBody,
  resolveVerifiedSpytifyUserId,
  sendJson,
  verifyClientAttestation,
} from './_security.js';
import { loadEntitlements } from './_entitlements.js';
import { realtimeTopicsFor, sendToInbox } from './_realtime.js';

const MAX_BODY_BYTES = 256 * 1024;
const MAX_CHAT_MESSAGES_LIMIT = 80;
const MAX_CONTENT_LEN = 24_000;
const MAX_TAGS_PER_MEMBER = 30;
const OFFICIAL_SERVER_ID = 'srv_spytify_official';
const OFFICIAL_ADMIN_USER_ID = 'usr_9481e0971887170122';
const DEFAULT_OFFICIAL_ADMIN_USER_IDS = [
  OFFICIAL_ADMIN_USER_ID,
  'usr_ea9b7b2f6f64c38be1',
];
const OFFICIAL_ADMIN_DISPLAY_NAME = 'Spytify Administration';
const OFFICIAL_BACKFILL_CACHE_KEY = 'spytify:official_backfill_v1';
let lastOfficialBackfillAt = 0;
const LEGACY_OFFICIAL_WELCOME_TS = '2026-01-01T00:00:00.000Z';
const SERVER_CHAT_ROOM_PREFIX = 'spytify_srv_chat_';
const SERVERS_REGISTRY_ROOM_ID = 'spytify_servers_registry';
const SERVER_INVITES_ROOM_ID = 'spytify_server_invites';
const FOLLOW_GRAPH_ROOM_ID = 'spytify_follow_graph';
const JOIN_REQUESTS_ROOM_ID = 'spytify_server_join_requests';

const RESERVED_ROOM_IDS = new Set([
  'spytify_system_remote_config',
  'remote_config_current',
  SERVERS_REGISTRY_ROOM_ID,
  SERVER_INVITES_ROOM_ID,
  FOLLOW_GRAPH_ROOM_ID,
  JOIN_REQUESTS_ROOM_ID,
  'spytify_servers_registry_v1',
  'spytify_server_invites_v1',
  'spytify_account_status',
  'spytify_support_tickets',
]);

const PREMIUM_VESPER_ICON_RE = /:vesper_casual_[a-z0-9_]+:/;

export function hasPremiumVesperIcon(text) {
  return typeof text === 'string' && PREMIUM_VESPER_ICON_RE.test(text);
}

export function isReservedSystemRoom(roomId) {
  if (typeof roomId !== 'string') return true;
  const clean = roomId.trim();
  if (!clean) return true;
  if (RESERVED_ROOM_IDS.has(clean)) return true;
  if (clean.startsWith('settings_')) return true;
  if (clean.startsWith('account_status_')) return true;
  if (clean.startsWith('srv_reg_') || clean.startsWith('srv_inv_')) return true;
  return false;
}

export function isReservedRecordId(id) {
  if (typeof id !== 'string') return true;
  const clean = id.trim();
  if (!clean) return true;
  if (clean === 'remote_config_current') return true;
  if (
    clean.startsWith('srv_reg_') ||
    clean.startsWith('srv_inv_') ||
    clean.startsWith('srv_join_') ||
    clean.startsWith('dm_autodel_') ||
    clean.startsWith('inv_') ||
    clean.startsWith('follow_') ||
    clean.startsWith('spytify_dm_auto_delete_') ||
    clean.startsWith('spytify_read_state_') ||
    clean.startsWith('settings_') ||
    clean.startsWith('account_status_') ||
    clean.startsWith('tkt_')
  ) {
    return true;
  }
  return false;
}

export function isUserInDmRoom(roomId, userId) {
  if (typeof roomId !== 'string' || typeof userId !== 'string') return false;
  const cleanRoom = roomId.trim();
  return cleanRoom.startsWith('dm_') && isUserInIdPair(cleanRoom.slice(3), userId);
}

/** The other person in a DM room, or '' when the caller is not one of the two. */
export function dmPartnerOf(roomId, userId) {
  if (!isUserInDmRoom(roomId, userId)) return '';
  const pair = roomId.trim().slice(3);
  const partner = pair.startsWith(`${userId}_`)
    ? pair.slice(userId.length + 1)
    : pair.slice(0, -(userId.length + 1));
  return partner === userId ? '' : partner;
}

export function sanitizeServerSafeUrl(raw, allowDataImage = false) {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 400_000) return null;
  const lower = trimmed.toLowerCase();
  if (lower.startsWith('https://') || lower.startsWith('http://')) {
    return trimmed;
  }
  if (allowDataImage && /^data:image\/(?:png|jpeg|jpg|webp|gif);base64,[a-z0-9+/=\s]+$/i.test(trimmed)) {
    return trimmed;
  }
  return null;
}

export function sanitizeServerIcon(incomingIcon, fallbackIcon = '🎧') {
  if (typeof incomingIcon !== 'string') return fallbackIcon;
  const trimmed = incomingIcon.trim();
  if (!trimmed) return fallbackIcon;
  const safeUrl = sanitizeServerSafeUrl(trimmed, true);
  if (safeUrl) return safeUrl;
  if (/^(?:https?:|data:|blob:|javascript:)/i.test(trimmed)) {
    return fallbackIcon;
  }
  return trimmed.slice(0, 24);
}

function sanitizeServerTrackPathOrUrl(rawPath, source) {
  if (typeof rawPath !== 'string') return null;
  const trimmed = rawPath.trim();
  if (!trimmed || trimmed.startsWith('-') || /[\u0000-\u001f\u007f]/.test(trimmed)) {
    return null;
  }
  if (source === 'soundcloud' || source === 'audius') {
    if (/\s/.test(trimmed) || !/^https:\/\//i.test(trimmed)) return null;
    return trimmed.slice(0, 1024);
  }
  if (source === 'youtube') {
    if (/^https:\/\//i.test(trimmed)) {
      return /\s/.test(trimmed) ? null : trimmed.slice(0, 1024);
    }
    return /^(?:yt_)?[A-Za-z0-9_-]{6,32}$/.test(trimmed) ? trimmed : null;
  }
  return trimmed.slice(0, 1024);
}

export function sanitizeServerTrackEmbed(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  if (typeof raw.title !== 'string' || !raw.title.trim()) return null;
  const allowedSources = new Set(['local', 'youtube', 'soundcloud', 'audius']);
  const source = allowedSources.has(raw.source) ? raw.source : 'youtube';
  const safePathOrUrl = sanitizeServerTrackPathOrUrl(raw.path_or_url, source);
  if (!safePathOrUrl) return null;
  const dur =
    typeof raw.duration_secs === 'number' && Number.isFinite(raw.duration_secs) && raw.duration_secs >= 0
      ? Math.min(raw.duration_secs, 86400 * 7)
      : 0;
  return {
    id: typeof raw.id === 'string' ? raw.id.slice(0, 160) : `tr_${Date.now()}`,
    title: raw.title.slice(0, 200),
    artist: typeof raw.artist === 'string' && raw.artist.trim() ? raw.artist.slice(0, 140) : 'Unknown Artist',
    album: typeof raw.album === 'string' ? raw.album.slice(0, 140) : '',
    duration_secs: dur,
    path_or_url: safePathOrUrl,
    cover_art: sanitizeServerSafeUrl(raw.cover_art, false),
    source,
    is_downloaded: Boolean(raw.is_downloaded),
  };
}

export function sanitizeServerFileAttachment(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  if (
    typeof raw.name !== 'string' ||
    !raw.name.trim() ||
    typeof raw.mime_type !== 'string' ||
    typeof raw.storage_path !== 'string' ||
    !raw.storage_path.trim()
  ) {
    return null;
  }
  if (typeof raw.size !== 'number' || !Number.isFinite(raw.size) || raw.size < 0 || raw.size > 10 * 1024 * 1024) {
    return null;
  }
  const safeUrl = sanitizeServerSafeUrl(raw.url, false);
  const safePublicUrl = sanitizeServerSafeUrl(raw.public_url, false);
  return {
    name: raw.name.slice(0, 255),
    mime_type: raw.mime_type.slice(0, 128),
    size: raw.size,
    storage_path: raw.storage_path.slice(0, 512),
    ...(safeUrl ? { url: safeUrl } : {}),
    ...(safePublicUrl ? { public_url: safePublicUrl } : {}),
  };
}

function normalizeIdList(arr) {
  if (!Array.isArray(arr)) return [];
  return Array.from(
    new Set(
      arr
        .filter((id) => typeof id === 'string' && id.trim().length > 0 && id.trim() !== 'usr_me')
        .map((id) => id.trim().slice(0, 160))
    )
  ).slice(0, 500);
}

function sameIdSet(a, b) {
  const sa = new Set(normalizeIdList(a));
  const sb = new Set(normalizeIdList(b));
  if (sa.size !== sb.size) return false;
  for (const x of sa) {
    if (!sb.has(x)) return false;
  }
  return true;
}

function sanitizeServerChannels(channels) {
  if (!Array.isArray(channels)) return [];
  return channels
    .filter((ch) => ch && typeof ch === 'object' && !Array.isArray(ch) && typeof ch.id === 'string' && typeof ch.name === 'string')
    .slice(0, 100)
    .map((ch) => ({
      ...ch,
      id: ch.id.trim().slice(0, 160),
      name: ch.name.trim().slice(0, 80),
      type: ch.type === 'voice' || ch.type === 'stage' ? ch.type : 'text',
    }));
}

function isBotUserId(id) {
  return typeof id === 'string' && /^usr_(?:music_bot|bot_|dj_|host|agent_01|luna_lofi)/.test(id);
}

function mergePreservedServerMembers(existingMembers, incomingMembers, kickedIds = [], optedOutIds = [], ownerId = '') {
  const excluded = new Set([...normalizeIdList(kickedIds), ...normalizeIdList(optedOutIds)]);
  const next = new Set();
  for (const id of normalizeIdList(incomingMembers)) {
    if (!excluded.has(id)) next.add(id);
  }
  for (const id of normalizeIdList(existingMembers)) {
    if (!excluded.has(id) && !isBotUserId(id)) {
      next.add(id);
    }
  }
  if (typeof ownerId === 'string' && ownerId.trim() && ownerId.trim() !== 'usr_me') {
    next.add(ownerId.trim().slice(0, 160));
  }
  return Array.from(next).slice(0, 500);
}

/** Badges, the creator and the deleted mark are never taken from a client. */
function protectedServerFields(existing, isOfficialAdmin, incoming) {
  const source = isOfficialAdmin ? { ...existing, ...incoming } : existing;
  return {
    is_verified: Boolean(source?.is_verified),
    is_official: Boolean(source?.is_official),
    // Giới hạn số máy chủ tính theo người tạo, nên chuyển chủ không lấy lại được chỗ trống.
    created_by: existing?.created_by || existing?.owner_id,
    deleted: undefined,
  };
}

export function validateServerMutation({
  existingServer,
  incomingServer,
  actorId,
  isOfficialAdmin = false,
  hasInvite = false,
}) {
  const cleanActor = String(actorId || '').trim();
  if (!cleanActor || !incomingServer || typeof incomingServer !== 'object' || Array.isArray(incomingServer)) {
    return { ok: false, status: 400, error: 'Invalid server payload' };
  }
  const serverId = typeof incomingServer.id === 'string' ? incomingServer.id.trim().slice(0, 160) : '';
  if (!serverId || serverId === 'srv_none') {
    return { ok: false, status: 400, error: 'Invalid server ID' };
  }

  // Creating a brand-new server: enforce owner_id = actorId
  if (!existingServer || existingServer.deleted) {
    const serverName = typeof incomingServer.name === 'string' ? incomingServer.name.trim().slice(0, 100) : '';
    if (!serverName) {
      return { ok: false, status: 400, error: 'Server name is required' };
    }
    const members = normalizeIdList(incomingServer.member_ids);
    if (!members.includes(cleanActor)) members.push(cleanActor);
    const mergedServer = {
      ...incomingServer,
      id: serverId,
      name: serverName,
      owner_id: cleanActor,
      member_ids: members,
      moderator_ids: [],
      kicked_ids: [],
      channels: sanitizeServerChannels(incomingServer.channels),
      icon: sanitizeServerIcon(incomingServer.icon, '🎧'),
      banner: sanitizeServerSafeUrl(incomingServer.banner, true) || undefined,
      ...protectedServerFields(null, isOfficialAdmin, incomingServer),
      created_by: cleanActor,
    };
    return { ok: true, mergedServer };
  }

  const isOwner =
    existingServer.owner_id === cleanActor ||
    (serverId === OFFICIAL_SERVER_ID && Boolean(isOfficialAdmin));
  const existingMods = normalizeIdList(existingServer.moderator_ids);
  const existingMembers = normalizeIdList(existingServer.member_ids);
  const existingKicked = normalizeIdList(existingServer.kicked_ids);
  const existingOptedOut = normalizeIdList(existingServer.opted_out_ids);
  const isMod = !isOwner && existingMods.includes(cleanActor);
  const isKicked = !isOwner && existingKicked.includes(cleanActor);

  if (isOwner) {
    const nextOwner =
      typeof incomingServer.owner_id === 'string' && incomingServer.owner_id.trim()
        ? incomingServer.owner_id.trim().slice(0, 160)
        : existingServer.owner_id;
    const nextKicked = normalizeIdList(incomingServer.kicked_ids).filter((id) => id !== nextOwner);
    const nextOptedOut = Array.isArray(incomingServer.opted_out_ids)
      ? normalizeIdList(incomingServer.opted_out_ids).filter((id) => id !== nextOwner)
      : existingOptedOut;
    const nextMembers = mergePreservedServerMembers(
      existingMembers,
      incomingServer.member_ids,
      nextKicked,
      nextOptedOut,
      nextOwner
    );
    const mergedServer = {
      ...existingServer,
      ...incomingServer,
      ...protectedServerFields(existingServer, isOfficialAdmin, incomingServer),
      id: serverId,
      name: typeof incomingServer.name === 'string' && incomingServer.name.trim() ? incomingServer.name.trim().slice(0, 100) : existingServer.name,
      owner_id: nextOwner,
      member_ids: nextMembers,
      moderator_ids: normalizeIdList(incomingServer.moderator_ids).filter((id) => id !== nextOwner),
      kicked_ids: nextKicked,
      ...(serverId === OFFICIAL_SERVER_ID ? { opted_out_ids: nextOptedOut } : {}),
      channels: Array.isArray(incomingServer.channels) ? sanitizeServerChannels(incomingServer.channels) : sanitizeServerChannels(existingServer.channels),
      icon: sanitizeServerIcon(incomingServer.icon, existingServer.icon || '🎧'),
      banner: incomingServer.banner === null ? undefined : (sanitizeServerSafeUrl(incomingServer.banner, true) || existingServer.banner),
    };
    return { ok: true, mergedServer };
  }

  if (isMod) {
    // Moderators cannot transfer ownership or edit moderator roles
    if (
      (typeof incomingServer.owner_id === 'string' && incomingServer.owner_id.trim() && incomingServer.owner_id.trim() !== existingServer.owner_id) ||
      (Array.isArray(incomingServer.moderator_ids) && !sameIdSet(incomingServer.moderator_ids, existingMods))
    ) {
      return { ok: false, status: 403, error: 'Only server owner can modify admin roles or ownership' };
    }
    const nextKicked = normalizeIdList(incomingServer.kicked_ids).filter(
      (id) => id !== existingServer.owner_id && !existingMods.includes(id)
    );
    const nextMembers = mergePreservedServerMembers(
      existingMembers,
      incomingServer.member_ids,
      nextKicked,
      existingOptedOut,
      existingServer.owner_id
    );
    const mergedServer = {
      ...existingServer,
      ...incomingServer,
      ...protectedServerFields(existingServer, isOfficialAdmin, incomingServer),
      id: serverId,
      name: typeof incomingServer.name === 'string' && incomingServer.name.trim() ? incomingServer.name.trim().slice(0, 100) : existingServer.name,
      owner_id: existingServer.owner_id,
      moderator_ids: existingMods,
      kicked_ids: nextKicked,
      member_ids: nextMembers,
      channels: Array.isArray(incomingServer.channels) ? sanitizeServerChannels(incomingServer.channels) : sanitizeServerChannels(existingServer.channels),
      icon: sanitizeServerIcon(incomingServer.icon, existingServer.icon || '🎧'),
      banner: incomingServer.banner === null ? undefined : (sanitizeServerSafeUrl(incomingServer.banner, true) || existingServer.banner),
    };
    return { ok: true, mergedServer };
  }

  // Regular member / joining user: ONLY self-join or self-leave is allowed!
  if (isKicked) {
    return { ok: false, status: 403, error: 'You are banned or kicked from this server' };
  }

  if (
    (typeof incomingServer.owner_id === 'string' && incomingServer.owner_id.trim() && incomingServer.owner_id.trim() !== existingServer.owner_id) ||
    (Array.isArray(incomingServer.moderator_ids) && !sameIdSet(incomingServer.moderator_ids, existingMods)) ||
    (Array.isArray(incomingServer.kicked_ids) && !sameIdSet(incomingServer.kicked_ids, existingKicked)) ||
    (typeof incomingServer.name === 'string' && incomingServer.name.trim() && incomingServer.name.trim() !== String(existingServer.name || '').trim())
  ) {
    return { ok: false, status: 403, error: 'Forbidden: insufficient permissions to modify server settings or roles' };
  }

  const incomingMembers = normalizeIdList(incomingServer.member_ids);
  const actorInIncoming = incomingMembers.includes(cleanActor);
  // Listed communities are visible to everyone, so knowing the ID is not an invitation.
  if (
    existingServer.is_public === true &&
    serverId !== OFFICIAL_SERVER_ID &&
    actorInIncoming &&
    !existingMembers.includes(cleanActor) &&
    !hasInvite
  ) {
    return { ok: false, status: 403, error: 'This community requires approval to join' };
  }
  const nextMembers = existingMembers.filter((id) => id !== cleanActor);
  if (actorInIncoming) {
    nextMembers.push(cleanActor);
  }
  if (existingServer.owner_id && existingServer.owner_id !== 'usr_me' && !nextMembers.includes(existingServer.owner_id)) {
    nextMembers.push(existingServer.owner_id);
  }

  const nextOptedOut =
    serverId === OFFICIAL_SERVER_ID
      ? (() => {
          const incOpted = normalizeIdList(incomingServer.opted_out_ids);
          const filtered = existingOptedOut.filter((id) => id !== cleanActor);
          if (incOpted.includes(cleanActor)) filtered.push(cleanActor);
          return filtered;
        })()
      : existingOptedOut;

  // A member may choose their own interest tags, never anyone else's.
  const memberTags = { ...existingServer.member_tags };
  const ownTags = incomingServer.member_tags?.[cleanActor];
  if (!actorInIncoming) {
    delete memberTags[cleanActor];
  } else if (Array.isArray(ownTags)) {
    memberTags[cleanActor] = normalizeIdList(ownTags).slice(0, MAX_TAGS_PER_MEMBER);
  }

  const mergedServer = {
    ...existingServer,
    member_ids: nextMembers,
    member_tags: memberTags,
    ...(serverId === OFFICIAL_SERVER_ID ? { opted_out_ids: nextOptedOut } : {}),
  };

  return { ok: true, mergedServer };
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

async function fetchProfileBasic(userId) {
  const res = await supabaseServiceFetch(
    `spytify_profiles?select=id,username,display_name&id=eq.${encodeURIComponent(userId)}&limit=1`
  );
  if (!res.ok || !Array.isArray(res.data)) return null;
  return res.data[0] || null;
}

async function fetchServerByIdService(serverId) {
  const cleanId = String(serverId || '').trim();
  if (!cleanId) return null;

  const commRes = await supabaseServiceFetch(
    `spytify_community_servers?select=id,owner_id,server_data,deleted,updated_at&id=eq.${encodeURIComponent(cleanId)}&limit=1`
  );
  if (commRes.ok && Array.isArray(commRes.data) && commRes.data[0]) {
    const row = commRes.data[0];
    if (row.deleted) return { id: cleanId, deleted: true, moderated: Boolean(row.server_data?.moderated) };
    const parsed = typeof row.server_data === 'string' ? JSON.parse(row.server_data) : row.server_data;
    if (parsed?.id) return parsed;
  }

  const legRes = await supabaseServiceFetch(
    `spytify_direct_messages?select=content&id=eq.${encodeURIComponent(`srv_reg_${cleanId}`)}&limit=1`
  );
  if (legRes.ok && Array.isArray(legRes.data) && legRes.data[0]?.content) {
    try {
      const parsed = JSON.parse(legRes.data[0].content);
      if (parsed?.id) return parsed;
    } catch {}
  }

  return null;
}

function isUserInServer(server, userId) {
  if (!server || server.deleted) return false;
  if (server.owner_id === userId) return true;
  if (Array.isArray(server.kicked_ids) && server.kicked_ids.includes(userId)) return false;
  if (server.id === OFFICIAL_SERVER_ID) {
    if (Array.isArray(server.opted_out_ids) && server.opted_out_ids.includes(userId)) return false;
    return true;
  }
  return (
    (Array.isArray(server.member_ids) && server.member_ids.includes(userId)) ||
    (Array.isArray(server.moderator_ids) && server.moderator_ids.includes(userId))
  );
}

function memberCount(server) {
  return normalizeIdList(server?.member_ids).filter((id) => !isBotUserId(id)).length;
}

export function isServerFull(server) {
  const limit = Number(server?.max_members);
  return Number.isFinite(limit) && limit > 0 && memberCount(server) >= limit;
}

/** Public card of a listed community. Null when it is not listed or the caller is banned from it. */
export function toCommunityListing(server, userId, requestedIds = new Set()) {
  if (!server?.id || server.deleted) return null;
  if (server.is_public !== true && server.id !== OFFICIAL_SERVER_ID) return null;
  if (normalizeIdList(server.kicked_ids).includes(userId)) return null;
  const joined = isUserInServer(server, userId);
  return {
    id: server.id,
    name: server.name,
    description: typeof server.description === 'string' ? server.description.slice(0, 300) : '',
    icon: sanitizeServerIcon(server.icon),
    is_verified: Boolean(server.is_verified),
    is_official: server.id === OFFICIAL_SERVER_ID,
    member_count: memberCount(server),
    is_full: isServerFull(server),
    joined,
    requested: !joined && requestedIds.has(server.id),
  };
}

/** What the invite page may show to anyone who has the link, before sign-in. */
export function toInvitePreview(server) {
  if (!server?.id || server.deleted) return null;
  return {
    name: String(server.name || 'Spy Jam').slice(0, 100),
    icon: sanitizeServerIcon(server.icon, ''),
    member_count: memberCount(server),
    is_full: isServerFull(server),
    needs_approval: server.is_public === true && server.id !== OFFICIAL_SERVER_ID,
  };
}

async function handleInvitePreview(req, res) {
  const id = (new URL(req.url, 'http://localhost').searchParams.get('invite') || '').trim();
  if (!/^[\w.-]{1,160}$/.test(id)) return sendJson(res, 404, { ok: false, error: 'Invite not found' });
  if (!process.env.SUPABASE_SERVICE_ROLE_KEY?.trim()) {
    return sendJson(res, 503, { ok: false, error: 'Community service is not configured' });
  }
  if (!(await checkDistributedRateLimit(req, res, { bucket: 'invite_ip', limit: 30, windowMs: 60_000 }))) return;
  try {
    const server = toInvitePreview(await fetchServerByIdService(id));
    if (!server) return sendJson(res, 404, { ok: false, error: 'Invite not found' });
    return sendJson(res, 200, { ok: true, server });
  } catch {
    return sendJson(res, 502, { ok: false, error: 'Unable to load the invite' });
  }
}

/** Decides whether `userId` may ask to join `server`. */
export function validateJoinRequest(server, userId) {
  if (!server || server.deleted || server.is_public !== true) {
    return { ok: false, status: 404, error: 'Community not found' };
  }
  if (isUserInServer(server, userId)) return { ok: false, status: 409, error: 'Already a member' };
  if (normalizeIdList(server.kicked_ids).includes(userId)) {
    return { ok: false, status: 403, error: 'You are banned or kicked from this server' };
  }
  if (isServerFull(server)) return { ok: false, status: 409, error: 'This community is full' };
  return { ok: true };
}

/** Đọc một bản ghi máy chủ; bản ghi hỏng trả về null để không làm hỏng cả danh sách. */
function parseServerRecord(value) {
  try {
    const server = typeof value === 'string' ? JSON.parse(value) : value;
    return server?.id && !server.deleted ? server : null;
  } catch {
    return null;
  }
}

function joinRequestRowId(serverId, userId) {
  return `srv_join_${serverId}_${userId}`;
}

async function hasPendingInvite(serverId, userId) {
  const rowId = encodeURIComponent(`srv_inv_${serverId}_${userId}`);
  const [invite, legacy] = await Promise.all([
    supabaseServiceFetch(`spytify_community_invites?select=id&id=eq.${rowId}&limit=1`),
    supabaseServiceFetch(
      `spytify_direct_messages?select=id&id=eq.${rowId}&room_id=eq.${SERVER_INVITES_ROOM_ID}&limit=1`
    ),
  ]);
  return [invite, legacy].some((r) => r.ok && Array.isArray(r.data) && r.data.length > 0);
}

/** Dòng của máy chủ trong sổ đăng ký. Bản thật lưu mọi máy chủ ở đây. */
function registryRow(server, updatedAt) {
  return {
    id: `srv_reg_${server.id}`,
    room_id: SERVERS_REGISTRY_ROOM_ID,
    sender_id: server.owner_id,
    receiver_id: server.id,
    sender_username: server.name || 'Server',
    sender_display_name: server.name || 'Server',
    sender_avatar: server.icon || '🎧',
    content: JSON.stringify(server),
    created_at: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
    sent_at: updatedAt,
  };
}

/** Bảng này chưa có trên bản thật, khi đó lệnh ghi chỉ trả về lỗi. */
function saveToCommunityTable(server, updatedAt) {
  return supabaseServiceFetch('spytify_community_servers?on_conflict=id', {
    method: 'POST',
    prefer: 'resolution=merge-duplicates',
    body: {
      id: server.id,
      owner_id: server.owner_id,
      server_data: server,
      deleted: false,
      updated_at: updatedAt,
    },
  });
}

/**
 * Tạo máy chủ nếu người này còn chỗ trống. Đếm và ghi nằm chung một hàm SQL có khóa,
 * nên hai yêu cầu cùng lúc không vượt được giới hạn.
 */
async function createServerWithinLimit(server, userId) {
  const unavailable = { status: 503, body: { ok: false, error: 'Unable to create the server right now' } };
  const { known, aiSettings, entitlements } = await loadEntitlements(userId);
  // Không đọc được gói thì báo thử lại, để người có Premium không bị tính theo mức Free.
  if (!known) return unavailable;
  const updatedAt = new Date().toISOString();
  const res = await supabaseServiceFetch('rpc/spytify_create_server', {
    method: 'POST',
    body: { p_user_id: userId, p_row: registryRow(server, updatedAt), p_limit: entitlements.maxServers },
  });
  if (!res.ok || !res.data) {
    console.error('spytify_create_server failed', res.status);
    return unavailable;
  }
  if (res.data.code === 'SERVER_LIMIT_REACHED') {
    return {
      // Lõi Rust bỏ hết chi tiết của câu trả lời khác 2xx, nên trả 200 để app đọc được giới hạn.
      status: 200,
      body: {
        ok: false,
        code: 'SERVER_LIMIT_REACHED',
        error: `Server limit reached (${entitlements.maxServers})`,
        owned: res.data.owned,
        limit: entitlements.maxServers,
        isPremium: entitlements.isPremium,
        premiumLimit: aiSettings.premiumMaxServers,
      },
    };
  }
  if (!res.data.ok) return { status: 409, body: { ok: false, error: 'This server already exists' } };
  await saveToCommunityTable(server, updatedAt).catch(() => {});
  return { status: 200, body: { ok: true, server } };
}

/** Writes a server to both the community table and the legacy registry. */
async function persistServer(server) {
  const updatedAt = new Date().toISOString();
  const [commSave, legSave] = await Promise.all([
    saveToCommunityTable(server, updatedAt),
    supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
      method: 'POST',
      prefer: 'resolution=merge-duplicates',
      body: registryRow(server, updatedAt),
    }),
  ]);
  return commSave.ok || legSave.ok;
}

export function redactServerForNonMember(server, userId) {
  if (!server || server.deleted) return null;
  const cleanUserId = typeof userId === 'string' ? userId.trim() : '';
  const isCallerKicked = Boolean(
    cleanUserId && Array.isArray(server.kicked_ids) && server.kicked_ids.includes(cleanUserId)
  );
  return {
    id: server.id,
    name: server.name,
    description: server.description,
    icon: server.icon,
    ...(server.banner ? { banner: server.banner } : {}),
    accent_color: server.accent_color,
    is_verified: Boolean(server.is_verified),
    is_official: Boolean(server.is_official),
    is_custom: Boolean(server.is_custom),
    owner_id: server.owner_id,
    allow_member_invites: server.allow_member_invites,
    max_members: server.max_members,
    channels: [],
    member_ids: [],
    moderator_ids: [],
    kicked_ids: isCallerKicked ? [cleanUserId] : [],
    opted_out_ids: [],
  };
}

export function filterServerAuditRowsForUser({
  communityRows = [],
  legacyRows = [],
  userId,
  isOfficialAdmin = false,
}) {
  const cleanUserId = typeof userId === 'string' ? userId.trim() : '';
  const parseServerJson = (raw) => {
    if (!raw) return null;
    if (typeof raw === 'object' && !Array.isArray(raw)) return raw;
    if (typeof raw === 'string') {
      try {
        const parsed = JSON.parse(raw);
        return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : null;
      } catch {
        return null;
      }
    }
    return null;
  };

  const isVisibleToCaller = (srv) => {
    if (!srv || !srv.id) return false;
    if (srv.id === OFFICIAL_SERVER_ID) {
      if (isOfficialAdmin) return true;
      const kicked = Array.isArray(srv.kicked_ids) && srv.kicked_ids.includes(cleanUserId);
      const optedOut = Array.isArray(srv.opted_out_ids) && srv.opted_out_ids.includes(cleanUserId);
      return !kicked && !optedOut;
    }
    return Boolean(cleanUserId && isUserInServer(srv, cleanUserId));
  };

  const filteredCommunityRows = [];
  for (const row of Array.isArray(communityRows) ? communityRows : []) {
    if (!row || typeof row !== 'object') continue;
    if (row.deleted) {
      filteredCommunityRows.push({
        id: row.id,
        deleted: true,
        updated_at: row.updated_at,
        server_data: { id: row.id, deleted: true },
      });
      continue;
    }
    const srv = parseServerJson(row.server_data);
    if (!srv) continue;
    if (isVisibleToCaller(srv)) {
      filteredCommunityRows.push(row);
    } else if (cleanUserId && Array.isArray(srv.kicked_ids) && srv.kicked_ids.includes(cleanUserId)) {
      filteredCommunityRows.push({
        id: row.id,
        deleted: false,
        updated_at: row.updated_at,
        server_data: { id: srv.id, kicked_ids: [cleanUserId], member_ids: [] },
      });
    }
  }

  const filteredLegacyRows = [];
  for (const row of Array.isArray(legacyRows) ? legacyRows : []) {
    if (!row || typeof row !== 'object') continue;
    const srv = parseServerJson(row.content);
    if (!srv) continue;
    if (srv.deleted) {
      filteredLegacyRows.push({
        sent_at: row.sent_at,
        content: JSON.stringify({ id: srv.id, deleted: true }),
      });
      continue;
    }
    if (isVisibleToCaller(srv)) {
      filteredLegacyRows.push(row);
    } else if (cleanUserId && Array.isArray(srv.kicked_ids) && srv.kicked_ids.includes(cleanUserId)) {
      filteredLegacyRows.push({
        sent_at: row.sent_at,
        content: JSON.stringify({ id: srv.id, kicked_ids: [cleanUserId], member_ids: [] }),
      });
    }
  }

  return {
    communityRows: filteredCommunityRows,
    legacyRows: filteredLegacyRows,
  };
}

async function acquireOfficialBackfillSlot(ttlSeconds = 300) {
  const upstashUrl = String(process.env.UPSTASH_REDIS_REST_URL || '').trim().replace(/\/+$/, '');
  const upstashToken = String(process.env.UPSTASH_REDIS_REST_TOKEN || '').trim();
  const now = Date.now();
  if (upstashUrl && upstashToken) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 1500);
    try {
      const res = await fetch(upstashUrl, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${upstashToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(['SET', OFFICIAL_BACKFILL_CACHE_KEY, '1', 'EX', String(ttlSeconds), 'NX']),
        signal: controller.signal,
      });
      if (res.ok) {
        const data = await res.json().catch(() => null);
        if (data && 'result' in data) {
          if (data.result === 'OK') {
            lastOfficialBackfillAt = now;
            return true;
          }
          return false;
        }
      }
    } catch {
      // Fallback to in-memory throttle below
    } finally {
      clearTimeout(timer);
    }
  }
  if (now - lastOfficialBackfillAt < ttlSeconds * 1000) {
    return false;
  }
  lastOfficialBackfillAt = now;
  return true;
}

const MESSAGE_FILE_ENVELOPE_PREFIX = '\u001fspytify-file-v1:';
const MESSAGE_V2_ENVELOPE_PREFIX = '\u001fspytify-msg-v2:';

export function applyPinToEncodedContent(rawContent, pinned, pinnedBy, pinnedAt) {
  const text = typeof rawContent === 'string' ? rawContent : '';
  let envelope = null;

  if (text.startsWith(MESSAGE_V2_ENVELOPE_PREFIX)) {
    try {
      const parsed = JSON.parse(text.slice(MESSAGE_V2_ENVELOPE_PREFIX.length));
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed) && typeof parsed.content === 'string') {
        envelope = { ...parsed };
      }
    } catch {}
  } else if (text.startsWith(MESSAGE_FILE_ENVELOPE_PREFIX)) {
    try {
      const parsed = JSON.parse(text.slice(MESSAGE_FILE_ENVELOPE_PREFIX.length));
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed) && typeof parsed.content === 'string') {
        envelope = { content: parsed.content };
        if (parsed.file_attachment) {
          envelope.file_attachment = parsed.file_attachment;
        }
      }
    } catch {}
  }

  if (!envelope) {
    envelope = { content: text };
  }

  if (pinned) {
    envelope.pinned = true;
    if (typeof pinnedBy === 'string' && pinnedBy.trim()) {
      envelope.pinned_by = pinnedBy.trim().slice(0, 160);
    }
    if (typeof pinnedAt === 'string' && pinnedAt.trim()) {
      envelope.pinned_at = pinnedAt.trim().slice(0, 64);
    }
    return `${MESSAGE_V2_ENVELOPE_PREFIX}${JSON.stringify(envelope)}`;
  }

  delete envelope.pinned;
  delete envelope.pinned_by;
  delete envelope.pinned_at;

  const extraKeys = Object.keys(envelope).filter((k) => k !== 'content' && envelope[k] !== undefined && envelope[k] !== null);
  if (extraKeys.length === 0) {
    return envelope.content;
  }
  if (extraKeys.length === 1 && extraKeys[0] === 'file_attachment') {
    return `${MESSAGE_FILE_ENVELOPE_PREFIX}${JSON.stringify({
      content: envelope.content,
      file_attachment: envelope.file_attachment,
    })}`;
  }
  return `${MESSAGE_V2_ENVELOPE_PREFIX}${JSON.stringify(envelope)}`;
}

export function getOfficialAdminUserIds(env = process.env) {
  const raw = String(env?.SPYTIFY_OFFICIAL_ADMIN_IDS || '').trim();
  const configured = raw
    ? raw.split(',').map((id) => id.trim()).filter(Boolean)
    : DEFAULT_OFFICIAL_ADMIN_USER_IDS;
  return new Set([OFFICIAL_ADMIN_USER_ID, ...configured]);
}

async function isVerifiedOfficialAdmin(userId) {
  const clean = String(userId || '').trim();
  if (!clean) return false;
  return getOfficialAdminUserIds().has(clean);
}

function isUserServerManager(server, userId, isOfficialAdmin = false) {
  if (!server || server.deleted) return false;
  if (server.id === OFFICIAL_SERVER_ID && (userId === OFFICIAL_ADMIN_USER_ID || isOfficialAdmin)) return true;
  return server.owner_id === userId || (Array.isArray(server.moderator_ids) && server.moderator_ids.includes(userId));
}

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'GET, POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization, x-spytify-client-ts, x-spytify-client-sig',
  });
  if (cors.handled) return;

  if (req.method === 'GET') return handleInvitePreview(req, res);

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  const attest = verifyClientAttestation(req, '/api/community');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  if (!process.env.SUPABASE_SERVICE_ROLE_KEY?.trim()) {
    return sendJson(res, 503, {
      ok: false,
      configured: false,
      error: 'Community service requires SUPABASE_SERVICE_ROLE_KEY',
    });
  }

  if (!(await checkDistributedRateLimit(req, res, { bucket: 'comm_ip', limit: 120, windowMs: 60_000 }))) {
    return;
  }

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error || 'Unauthorized' });
  }

  const verifiedUserId = await resolveVerifiedSpytifyUserId(auth);
  if (!verifiedUserId) {
    return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
  }

  const communityUserKey = rateLimitAccountKey(verifiedUserId);
  if (
    communityUserKey &&
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'comm_user',
      limit: 90,
      windowMs: 60_000,
      key: communityUserKey,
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

  res.setHeader('Cache-Control', 'no-store');
  const action = typeof body?.action === 'string' ? body.action.trim() : '';

  try {
    if (action === 'send_message') {
      const msg = body?.message;
      const roomId = typeof msg?.room_id === 'string' ? msg.room_id.trim() : '';
      if (!roomId || isReservedSystemRoom(roomId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden room target' });
      }

      const serverId = roomId.startsWith(SERVER_CHAT_ROOM_PREFIX)
        ? roomId.slice(SERVER_CHAT_ROOM_PREFIX.length)
        : null;

      if (serverId) {
        const srv = await fetchServerByIdService(serverId);
        if (srv) {
          if (!isUserInServer(srv, verifiedUserId)) {
            return sendJson(res, 403, { ok: false, error: 'You are not a member of this server' });
          }
        } else if (serverId !== OFFICIAL_SERVER_ID) {
          return sendJson(res, 403, { ok: false, error: 'Server not found' });
        }
      } else if (!isUserInDmRoom(roomId, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'You are not a participant of this DM room' });
      }

      const safeMsgId =
        typeof msg?.id === 'string' && msg.id.trim()
          ? msg.id.trim().slice(0, 160)
          : `msg_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;

      if (isReservedRecordId(safeMsgId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden message ID' });
      }

      const isOfficialWelcomeSeed =
        safeMsgId === 'msg_spytify_official_welcome_v1' && serverId === OFFICIAL_SERVER_ID;

      if (isOfficialWelcomeSeed) {
        const [existingComm, existingDm] = await Promise.all([
          supabaseServiceFetch(
            'spytify_community_messages?select=id,sender_id,sender_display_name,created_at,sent_at&id=eq.msg_spytify_official_welcome_v1&limit=1'
          ),
          supabaseServiceFetch(
            'spytify_direct_messages?select=id,sender_id,sender_display_name,created_at,sent_at&id=eq.msg_spytify_official_welcome_v1&limit=1'
          ),
        ]);
        const existingRow =
          (existingComm.ok && Array.isArray(existingComm.data) && existingComm.data[0]) ||
          (existingDm.ok && Array.isArray(existingDm.data) && existingDm.data[0]) ||
          null;
        if (existingRow) {
          const needsMigration =
            existingRow.sender_id !== OFFICIAL_ADMIN_USER_ID ||
            existingRow.sender_display_name !== OFFICIAL_ADMIN_DISPLAY_NAME ||
            !existingRow.created_at ||
            existingRow.created_at === LEGACY_OFFICIAL_WELCOME_TS;
          if (needsMigration) {
            const publishedAt =
              existingRow.created_at && existingRow.created_at !== LEGACY_OFFICIAL_WELCOME_TS
                ? existingRow.created_at
                : new Date().toISOString();
            const patchBody = {
              sender_id: OFFICIAL_ADMIN_USER_ID,
              sender_username: 'spytify',
              sender_display_name: OFFICIAL_ADMIN_DISPLAY_NAME,
              created_at: publishedAt,
              sent_at: publishedAt,
            };
            await Promise.allSettled([
              supabaseServiceFetch(
                'spytify_community_messages?id=eq.msg_spytify_official_welcome_v1',
                { method: 'PATCH', body: patchBody }
              ),
              supabaseServiceFetch(
                'spytify_direct_messages?id=eq.msg_spytify_official_welcome_v1',
                { method: 'PATCH', body: patchBody }
              ),
            ]);
          }
          return sendJson(res, 200, { ok: true, id: safeMsgId, senderId: OFFICIAL_ADMIN_USER_ID });
        }
      }

      const effectiveSenderId = isOfficialWelcomeSeed ? OFFICIAL_ADMIN_USER_ID : verifiedUserId;
      const profile = isOfficialWelcomeSeed ? null : await fetchProfileBasic(verifiedUserId);
      const safeUsername = isOfficialWelcomeSeed
        ? 'spytify'
        : String(profile?.username || msg?.sender_username || 'operative').slice(0, 80);
      const safeDisplayName = isOfficialWelcomeSeed
        ? OFFICIAL_ADMIN_DISPLAY_NAME
        : String(profile?.display_name || msg?.sender_display_name || safeUsername).slice(0, 100);
      // A future date would push everyone else's messages out of the kept history.
      const claimedSentAt = typeof msg?.sent_at === 'string' ? msg.sent_at.slice(0, 64) : '';
      const rawSentAt = Date.parse(claimedSentAt) <= Date.now() + 60_000 ? claimedSentAt : '';
      const rawCreatedAt = typeof msg?.created_at === 'string' ? msg.created_at.slice(0, 64) : '';
      const nowIso = new Date().toISOString();
      const sentAt = isOfficialWelcomeSeed
        ? (rawSentAt && rawSentAt !== LEGACY_OFFICIAL_WELCOME_TS ? rawSentAt : nowIso)
        : (rawSentAt || nowIso);
      const resolvedCreatedAt = isOfficialWelcomeSeed
        ? (rawCreatedAt && rawCreatedAt !== LEGACY_OFFICIAL_WELCOME_TS ? rawCreatedAt : sentAt)
        : (rawCreatedAt || sentAt);
      const rawContent = typeof body?.encodedContent === 'string'
        ? body.encodedContent.slice(0, MAX_CONTENT_LEN)
        : typeof msg?.content === 'string'
        ? msg.content.slice(0, MAX_CONTENT_LEN)
        : '';
      if (!isOfficialWelcomeSeed && hasPremiumVesperIcon(rawContent)) {
        const { known, entitlements } = await loadEntitlements(verifiedUserId);
        if (known && !entitlements?.isPremium) {
          return sendJson(res, 403, {
            ok: false,
            error: 'Casual Vesper icons require Premium',
            code: 'PREMIUM_REQUIRED',
          });
        }
      }
      const safeTrackEmbed = sanitizeServerTrackEmbed(msg?.track_embed);
      const safeFile = sanitizeServerFileAttachment(msg?.file_attachment);
      const safeImage = sanitizeServerSafeUrl(msg?.image_url, true);

      const legacyRow = {
        id: safeMsgId,
        room_id: roomId,
        sender_id: effectiveSenderId,
        receiver_id: typeof msg?.receiver_id === 'string' ? msg.receiver_id.slice(0, 160) : '',
        sender_username: safeUsername,
        sender_display_name: safeDisplayName,
        sender_avatar: null,
        content: rawContent,
        track_embed: safeTrackEmbed,
        image_url: safeImage,
        created_at: resolvedCreatedAt,
        sent_at: sentAt,
      };

      let legacyInsert = await supabaseServiceFetch('spytify_direct_messages', {
        method: 'POST',
        body: legacyRow,
      });
      if (!legacyInsert.ok && legacyInsert.status !== 409 && String(legacyInsert.rawText || '').includes('image_url')) {
        const { image_url: _omitImg, ...legacyRowNoImg } = legacyRow;
        legacyInsert = await supabaseServiceFetch('spytify_direct_messages', {
          method: 'POST',
          body: legacyRowNoImg,
        });
      }
      if (legacyInsert.status === 409) {
        return sendJson(res, 409, { ok: false, error: 'Message ID already exists' });
      }
      if (!legacyInsert.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to store message' });
      }

      if (serverId) {
        const commInsert = await supabaseServiceFetch('spytify_community_messages', {
          method: 'POST',
          body: {
            id: safeMsgId,
            server_id: serverId,
            channel_id: legacyRow.receiver_id,
            sender_id: effectiveSenderId,
            sender_username: safeUsername,
            sender_display_name: safeDisplayName,
            sender_avatar: null,
            content: rawContent,
            track_embed: safeTrackEmbed,
            image_url: safeImage,
            file_attachment: safeFile,
            created_at: legacyRow.created_at,
            sent_at: sentAt,
          },
        });
        if (commInsert.status === 409) {
          return sendJson(res, 409, { ok: false, error: 'Message ID already exists' });
        }
      }

      // Prune beyond latest 80 messages in background
      const oldLegacy = await supabaseServiceFetch(
        `spytify_direct_messages?select=id&room_id=eq.${encodeURIComponent(roomId)}&order=sent_at.desc&offset=${MAX_CHAT_MESSAGES_LIMIT}&limit=100`
      );
      if (oldLegacy.ok && Array.isArray(oldLegacy.data) && oldLegacy.data.length > 0) {
        const ids = oldLegacy.data.map((r) => r.id).filter(Boolean);
        if (ids.length > 0) {
          await supabaseServiceFetch(
            `spytify_direct_messages?id=in.(${ids.map((id) => `"${String(id).replace(/"/g, '')}"`).join(',')})`,
            { method: 'DELETE' }
          );
        }
      }

      const partnerId = serverId ? '' : dmPartnerOf(roomId, verifiedUserId);
      if (partnerId) {
        await sendToInbox(partnerId, 'dm_message_notify', {
          roomId,
          senderId: verifiedUserId,
          receiverId: partnerId,
        });
      }

      return sendJson(res, 200, { ok: true, id: safeMsgId, senderId: effectiveSenderId });
    }

    if (action === 'realtime_topics') {
      const profile = (await fetchProfileBasic(verifiedUserId)) || {};
      return sendJson(res, 200, {
        ok: true,
        ...realtimeTopicsFor({ ...profile, id: verifiedUserId }, body?.presenceKey),
      });
    }

    if (action === 'ring_dm' || action === 'cancel_ring') {
      const targetUserId = typeof body?.targetUserId === 'string' ? body.targetUserId.trim() : '';
      const callId = typeof body?.callId === 'string' ? body.callId.trim().slice(0, 80) : '';
      const roomId = typeof body?.roomId === 'string' ? body.roomId.trim() : '';
      if (!targetUserId || !callId || dmPartnerOf(roomId, verifiedUserId) !== targetUserId) {
        return sendJson(res, 400, { ok: false, error: 'Invalid call' });
      }
      if (
        !(await checkDistributedRateLimit(req, res, {
          bucket: 'comm_ring',
          limit: 20,
          windowMs: 60_000,
          key: communityUserKey,
        }))
      ) {
        return;
      }
      if (action === 'cancel_ring') {
        const sent = await sendToInbox(targetUserId, 'voice_call_cancel', {
          callId,
          fromUserId: verifiedUserId,
          targetUserId,
        });
        return sendJson(res, 200, { ok: true, sent });
      }
      const caller = await fetchProfileBasic(verifiedUserId);
      const sent = await sendToInbox(targetUserId, 'voice_call_invite', {
        callId,
        fromUserId: verifiedUserId,
        fromUsername: caller?.username || '',
        fromDisplayName: caller?.display_name || caller?.username || 'Operative',
        targetUserId,
        serverId: 'dm_private',
        serverName: '',
        channelId: roomId,
        channelName: '',
        isVoice: true,
        isDmCall: true,
      });
      return sendJson(res, 200, { ok: true, sent });
    }

    if (action === 'fetch_messages') {
      const roomId = typeof body?.roomId === 'string' ? body.roomId.trim() : '';
      if (!roomId || isReservedSystemRoom(roomId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden room access' });
      }
      const serverId = roomId.startsWith(SERVER_CHAT_ROOM_PREFIX)
        ? roomId.slice(SERVER_CHAT_ROOM_PREFIX.length)
        : null;

      if (serverId) {
        const srv = await fetchServerByIdService(serverId);
        if (srv) {
          if (!isUserInServer(srv, verifiedUserId)) {
            return sendJson(res, 403, { ok: false, error: 'Not a member of this server' });
          }
        } else if (serverId !== OFFICIAL_SERVER_ID) {
          return sendJson(res, 200, { ok: true, rows: [] });
        }

        const [commRes, legRes] = await Promise.all([
          supabaseServiceFetch(
            `spytify_community_messages?select=id,server_id,channel_id,sender_id,sender_username,sender_display_name,content,track_embed,image_url,file_attachment,created_at,sent_at&server_id=eq.${encodeURIComponent(serverId)}&order=sent_at.desc&limit=${MAX_CHAT_MESSAGES_LIMIT}`
          ),
          supabaseServiceFetch(
            `spytify_direct_messages?select=id,room_id,sender_id,receiver_id,sender_username,sender_display_name,content,track_embed,image_url,created_at,sent_at&room_id=eq.${encodeURIComponent(roomId)}&order=sent_at.desc&limit=${MAX_CHAT_MESSAGES_LIMIT}`
          ),
        ]);
        const commRows = commRes.ok && Array.isArray(commRes.data) ? commRes.data : [];
        const legRows = legRes.ok && Array.isArray(legRes.data) ? legRes.data : [];
        return sendJson(res, 200, { ok: true, communityRows: commRows, legacyRows: legRows });
      }

      if (!isUserInDmRoom(roomId, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden DM access' });
      }

      let legRes = await supabaseServiceFetch(
        `spytify_direct_messages?select=id,room_id,sender_id,receiver_id,sender_username,sender_display_name,content,track_embed,image_url,created_at,sent_at&room_id=eq.${encodeURIComponent(roomId)}&order=sent_at.desc&limit=${MAX_CHAT_MESSAGES_LIMIT}`
      );
      if (!legRes.ok && String(legRes.rawText || '').includes('image_url')) {
        legRes = await supabaseServiceFetch(
          `spytify_direct_messages?select=id,room_id,sender_id,receiver_id,sender_username,sender_display_name,content,track_embed,created_at,sent_at&room_id=eq.${encodeURIComponent(roomId)}&order=sent_at.desc&limit=${MAX_CHAT_MESSAGES_LIMIT}`
        );
      }
      if (!legRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to load messages' });
      }
      return sendJson(res, 200, { ok: true, legacyRows: Array.isArray(legRes.data) ? legRes.data : [] });
    }

    if (action === 'edit_message') {
      const messageId = typeof body?.messageId === 'string' ? body.messageId.trim() : '';
      const content = typeof body?.content === 'string' ? body.content.slice(0, MAX_CONTENT_LEN) : null;
      if (!messageId || content === null) {
        return sendJson(res, 400, { ok: false, error: 'messageId and content are required' });
      }
      if (isReservedRecordId(messageId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden message ID' });
      }

      const [legCheck, commCheck] = await Promise.all([
        supabaseServiceFetch(`spytify_direct_messages?select=id,room_id,sender_id&id=eq.${encodeURIComponent(messageId)}&limit=1`),
        supabaseServiceFetch(`spytify_community_messages?select=id,server_id,sender_id&id=eq.${encodeURIComponent(messageId)}&limit=1`),
      ]);
      const legRow = legCheck.data?.[0] || null;
      const commRow = commCheck.data?.[0] || null;
      if (!legRow && !commRow) {
        return sendJson(res, 404, { ok: false, error: 'Message not found' });
      }
      if (legRow && isReservedSystemRoom(legRow.room_id)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden room target' });
      }
      if ((legRow && legRow.sender_id !== verifiedUserId) || (commRow && commRow.sender_id !== verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'You can only edit your own messages' });
      }
      if (hasPremiumVesperIcon(content)) {
        const { known, entitlements } = await loadEntitlements(verifiedUserId);
        if (known && !entitlements?.isPremium) {
          return sendJson(res, 403, {
            ok: false,
            error: 'Casual Vesper icons require Premium',
            code: 'PREMIUM_REQUIRED',
          });
        }
      }

      const patchOps = [];
      if (legRow) {
        patchOps.push(
          supabaseServiceFetch(
            `spytify_direct_messages?id=eq.${encodeURIComponent(messageId)}&sender_id=eq.${encodeURIComponent(verifiedUserId)}`,
            { method: 'PATCH', body: { content } }
          )
        );
      }
      if (commRow) {
        patchOps.push(
          supabaseServiceFetch(
            `spytify_community_messages?id=eq.${encodeURIComponent(messageId)}&sender_id=eq.${encodeURIComponent(verifiedUserId)}`,
            { method: 'PATCH', body: { content } }
          )
        );
      }
      await Promise.all(patchOps);
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'pin_message') {
      const messageId = typeof body?.messageId === 'string' ? body.messageId.trim() : '';
      const pinned = Boolean(body?.pinned);
      if (!messageId) {
        return sendJson(res, 400, { ok: false, error: 'messageId is required' });
      }
      if (isReservedRecordId(messageId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden message ID' });
      }

      const [legCheck, commCheck] = await Promise.all([
        supabaseServiceFetch(`spytify_direct_messages?select=id,room_id,sender_id,content&id=eq.${encodeURIComponent(messageId)}&limit=1`),
        supabaseServiceFetch(`spytify_community_messages?select=id,server_id,sender_id,content&id=eq.${encodeURIComponent(messageId)}&limit=1`),
      ]);
      const legRow = legCheck.data?.[0] || null;
      const commRow = commCheck.data?.[0] || null;
      if (!legRow && !commRow) {
        return sendJson(res, 404, { ok: false, error: 'Message not found' });
      }
      if (legRow && isReservedSystemRoom(legRow.room_id)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden room target' });
      }

      const canPinRow = async (row) => {
        if (!row) return true;
        if (typeof row.room_id === 'string' && isUserInDmRoom(row.room_id, verifiedUserId)) {
          return true;
        }
        const srvId =
          row.server_id ||
          (typeof row.room_id === 'string' && row.room_id.startsWith(SERVER_CHAT_ROOM_PREFIX)
            ? row.room_id.slice(SERVER_CHAT_ROOM_PREFIX.length)
            : null);
        if (srvId) {
          if (srvId === OFFICIAL_SERVER_ID && (await isVerifiedOfficialAdmin(verifiedUserId))) {
            return true;
          }
          const srv = await fetchServerByIdService(srvId);
          return isUserServerManager(srv, verifiedUserId);
        }
        return false;
      };

      const [legAllowed, commAllowed] = await Promise.all([canPinRow(legRow), canPinRow(commRow)]);
      if (!legAllowed || !commAllowed) {
        return sendJson(res, 403, { ok: false, error: 'Insufficient permissions to pin this message' });
      }

      const pinnedAt = pinned ? new Date().toISOString() : null;
      const pinnedBy = pinned ? verifiedUserId : null;
      const patchOps = [];
      if (legRow) {
        patchOps.push(
          supabaseServiceFetch(`spytify_direct_messages?id=eq.${encodeURIComponent(messageId)}`, {
            method: 'PATCH',
            body: { content: applyPinToEncodedContent(legRow.content, pinned, pinnedBy, pinnedAt) },
          })
        );
      }
      if (commRow) {
        patchOps.push(
          supabaseServiceFetch(`spytify_community_messages?id=eq.${encodeURIComponent(messageId)}`, {
            method: 'PATCH',
            body: { content: applyPinToEncodedContent(commRow.content, pinned, pinnedBy, pinnedAt) },
          })
        );
      }
      await Promise.all(patchOps);
      return sendJson(res, 200, { ok: true, pinned, pinned_by: pinnedBy, pinned_at: pinnedAt });
    }

    if (action === 'delete_message') {
      const messageId = typeof body?.messageId === 'string' ? body.messageId.trim() : '';
      if (!messageId) {
        return sendJson(res, 400, { ok: false, error: 'messageId is required' });
      }
      if (isReservedRecordId(messageId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden message ID' });
      }
      const [legCheck, commCheck] = await Promise.all([
        supabaseServiceFetch(`spytify_direct_messages?select=id,room_id,sender_id&id=eq.${encodeURIComponent(messageId)}&limit=1`),
        supabaseServiceFetch(`spytify_community_messages?select=id,server_id,sender_id&id=eq.${encodeURIComponent(messageId)}&limit=1`),
      ]);
      const legRow = legCheck.data?.[0] || null;
      const commRow = commCheck.data?.[0] || null;
      if (!legRow && !commRow) {
        return sendJson(res, 200, { ok: true });
      }
      if (legRow && isReservedSystemRoom(legRow.room_id)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden room target' });
      }
      const canDeleteRow = async (row) => {
        if (!row) return true;
        if (row.sender_id === verifiedUserId) return true;
        const srvId =
          row.server_id ||
          (typeof row.room_id === 'string' && row.room_id.startsWith(SERVER_CHAT_ROOM_PREFIX)
            ? row.room_id.slice(SERVER_CHAT_ROOM_PREFIX.length)
            : null);
        if (srvId) {
          if (srvId === OFFICIAL_SERVER_ID && (await isVerifiedOfficialAdmin(verifiedUserId))) {
            return true;
          }
          const srv = await fetchServerByIdService(srvId);
          return isUserServerManager(srv, verifiedUserId);
        }
        return false;
      };
      const [legAllowed, commAllowed] = await Promise.all([
        canDeleteRow(legRow),
        canDeleteRow(commRow),
      ]);
      if (!legAllowed || !commAllowed) {
        return sendJson(res, 403, { ok: false, error: 'Insufficient permissions to delete this message' });
      }
      const deleteOps = [];
      if (legRow) {
        deleteOps.push(
          supabaseServiceFetch(`spytify_direct_messages?id=eq.${encodeURIComponent(messageId)}`, { method: 'DELETE' })
        );
      }
      if (commRow) {
        deleteOps.push(
          supabaseServiceFetch(`spytify_community_messages?id=eq.${encodeURIComponent(messageId)}`, { method: 'DELETE' })
        );
      }
      await Promise.all(deleteOps);
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'clear_dm') {
      const roomId = typeof body?.roomId === 'string' ? body.roomId.trim() : '';
      if (!isUserInDmRoom(roomId, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden DM room clear' });
      }
      await supabaseServiceFetch(
        `spytify_direct_messages?room_id=eq.${encodeURIComponent(roomId)}`,
        { method: 'DELETE' }
      );
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'purge_expired_messages') {
      const roomId = typeof body?.roomId === 'string' ? body.roomId.trim() : '';
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      const thresholdIso = typeof body?.thresholdIso === 'string' ? body.thresholdIso.trim() : '';
      if (!thresholdIso) {
        return sendJson(res, 400, { ok: false, error: 'thresholdIso is required' });
      }
      const thresholdMs = Date.parse(thresholdIso);
      if (!Number.isFinite(thresholdMs) || thresholdMs > Date.now() + 60_000) {
        return sendJson(res, 400, { ok: false, error: 'thresholdIso must be a valid past timestamp' });
      }
      if (serverId) {
        const srv = await fetchServerByIdService(serverId);
        const isOfficialAdmin =
          serverId === OFFICIAL_SERVER_ID ? await isVerifiedOfficialAdmin(verifiedUserId) : false;
        if (!isUserServerManager(srv, verifiedUserId, isOfficialAdmin)) {
          return sendJson(res, 403, {
            ok: false,
            error: 'Only server managers can purge server messages',
          });
        }
        await Promise.all([
          supabaseServiceFetch(
            `spytify_community_messages?server_id=eq.${encodeURIComponent(serverId)}&created_at=lt.${encodeURIComponent(thresholdIso)}`,
            { method: 'DELETE' }
          ),
          supabaseServiceFetch(
            `spytify_direct_messages?room_id=eq.${encodeURIComponent(`${SERVER_CHAT_ROOM_PREFIX}${serverId}`)}&sent_at=lt.${encodeURIComponent(thresholdIso)}`,
            { method: 'DELETE' }
          ),
        ]);
        return sendJson(res, 200, { ok: true });
      }
      if (!isUserInDmRoom(roomId, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden DM purge' });
      }
      await supabaseServiceFetch(
        `spytify_direct_messages?room_id=eq.${encodeURIComponent(roomId)}&sent_at=lt.${encodeURIComponent(thresholdIso)}`,
        { method: 'DELETE' }
      );
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'delete_channel_messages') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      const channelId = typeof body?.channelId === 'string' ? body.channelId.trim() : '';
      if (!serverId || !channelId) {
        return sendJson(res, 400, { ok: false, error: 'serverId and channelId required' });
      }
      const srv = await fetchServerByIdService(serverId);
      const isOfficialAdmin = serverId === OFFICIAL_SERVER_ID ? await isVerifiedOfficialAdmin(verifiedUserId) : false;
      if (!isUserServerManager(srv, verifiedUserId, isOfficialAdmin)) {
        return sendJson(res, 403, { ok: false, error: 'Only server managers can delete channel messages' });
      }
      await Promise.all([
        supabaseServiceFetch(
          `spytify_community_messages?server_id=eq.${encodeURIComponent(serverId)}&channel_id=eq.${encodeURIComponent(channelId)}`,
          { method: 'DELETE' }
        ),
        supabaseServiceFetch(
          `spytify_direct_messages?room_id=eq.${encodeURIComponent(`${SERVER_CHAT_ROOM_PREFIX}${serverId}`)}&receiver_id=eq.${encodeURIComponent(channelId)}`,
          { method: 'DELETE' }
        ),
      ]);
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'set_dm_auto_delete') {
      const roomId = typeof body?.roomId === 'string' ? body.roomId.trim() : '';
      const hours = Number(body?.hours) || 0;
      if (!isUserInDmRoom(roomId, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden DM settings' });
      }
      await supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates',
        body: {
          id: `dm_autodel_${roomId}`,
          room_id: `settings_${roomId}`,
          sender_id: 'system',
          receiver_id: roomId,
          content: JSON.stringify({ roomId, autoDeleteHours: hours }),
          sent_at: new Date().toISOString(),
        },
      });
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'get_dm_auto_delete') {
      const roomId = typeof body?.roomId === 'string' ? body.roomId.trim() : '';
      if (!isUserInDmRoom(roomId, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'Forbidden DM settings' });
      }
      const r = await supabaseServiceFetch(
        `spytify_direct_messages?select=content&id=eq.${encodeURIComponent(`dm_autodel_${roomId}`)}&limit=1`
      );
      let hours = 0;
      if (r.ok && Array.isArray(r.data) && r.data[0]?.content) {
        try {
          hours = Number(JSON.parse(r.data[0].content).autoDeleteHours) || 0;
        } catch {}
      }
      return sendJson(res, 200, { ok: true, hours });
    }

    if (action === 'fetch_dm_partners') {
      const [incRes, outRes] = await Promise.all([
        supabaseServiceFetch(
          `spytify_direct_messages?select=sender_id&receiver_id=eq.${encodeURIComponent(verifiedUserId)}&room_id=like.dm_*&order=sent_at.desc&limit=200`
        ),
        supabaseServiceFetch(
          `spytify_direct_messages?select=receiver_id&sender_id=eq.${encodeURIComponent(verifiedUserId)}&room_id=like.dm_*&order=sent_at.desc&limit=200`
        ),
      ]);
      const set = new Set();
      (incRes.data || []).forEach((r) => {
        if (r?.sender_id && r.sender_id !== verifiedUserId) set.add(String(r.sender_id));
      });
      (outRes.data || []).forEach((r) => {
        if (r?.receiver_id && r.receiver_id !== verifiedUserId) set.add(String(r.receiver_id));
      });
      return sendJson(res, 200, { ok: true, partnerIds: Array.from(set) });
    }

    if (action === 'fetch_incoming_dms') {
      const since = typeof body?.since === 'string' ? body.since.trim() : '';
      const orderClause = since ? `sent_at=gt.${encodeURIComponent(since)}&order=sent_at.asc` : 'order=sent_at.desc';
      const r = await supabaseServiceFetch(
        `spytify_direct_messages?select=id,room_id,sender_id,receiver_id,sender_username,sender_display_name,content,track_embed,created_at,sent_at&receiver_id=eq.${encodeURIComponent(verifiedUserId)}&room_id=like.dm_*&sender_id=neq.${encodeURIComponent(verifiedUserId)}&${orderClause}&limit=${MAX_CHAT_MESSAGES_LIMIT}`
      );
      return sendJson(res, 200, { ok: r.ok, rows: Array.isArray(r.data) ? r.data : [] });
    }

    if (action === 'save_server') {
      const incoming = body?.server;
      const serverId = typeof incoming?.id === 'string' ? incoming.id.trim() : '';
      const existing = serverId ? await fetchServerByIdService(serverId) : null;
      // Máy chủ bị admin ẩn: app của chủ phòng tự lưu lại cũng không được mở ra.
      if (existing?.moderated && existing.deleted) {
        return sendJson(res, 403, { ok: false, error: 'This server was hidden by Spytify administration' });
      }
      const isOfficialAdmin = serverId === OFFICIAL_SERVER_ID ? await isVerifiedOfficialAdmin(verifiedUserId) : false;
      if (serverId === OFFICIAL_SERVER_ID && (!existing || existing.deleted) && !isOfficialAdmin) {
        return sendJson(res, 403, {
          ok: false,
          error: 'Only Spytify administration can initialize the official server',
        });
      }
      const validation = validateServerMutation({
        existingServer: existing,
        incomingServer: incoming,
        actorId: verifiedUserId,
        isOfficialAdmin,
        hasInvite: existing?.is_public === true && (await hasPendingInvite(serverId, verifiedUserId)),
      });
      if (!validation.ok) {
        return sendJson(res, validation.status || 403, { ok: false, error: validation.error });
      }
      const cleanServer = validation.mergedServer;
      if (!cleanServer.owner_id) cleanServer.owner_id = verifiedUserId;
      if ((!existing || existing.deleted) && serverId !== OFFICIAL_SERVER_ID) {
        const created = await createServerWithinLimit(cleanServer, verifiedUserId);
        return sendJson(res, created.status, created.body);
      }
      return sendJson(res, 200, {
        ok: await persistServer(cleanServer),
        server: cleanServer,
      });
    }

    if (action === 'delete_server') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      if (!serverId) {
        return sendJson(res, 400, { ok: false, error: 'serverId is required' });
      }
      if (serverId === OFFICIAL_SERVER_ID) {
        return sendJson(res, 403, { ok: false, error: 'Official community server cannot be deleted' });
      }
      const existing = await fetchServerByIdService(serverId);
      // Nothing to delete. Never run the queries below for an ID that has no server.
      if (!existing || existing.deleted) return sendJson(res, 200, { ok: true });
      if (existing.owner_id !== verifiedUserId) {
        return sendJson(res, 403, { ok: false, error: 'Only the server owner can delete this server' });
      }
      const updatedAt = new Date().toISOString();
      await Promise.all([
        supabaseServiceFetch(`spytify_community_messages?server_id=eq.${encodeURIComponent(serverId)}`, { method: 'DELETE' }),
        supabaseServiceFetch(`spytify_direct_messages?room_id=eq.${encodeURIComponent(`${SERVER_CHAT_ROOM_PREFIX}${serverId}`)}`, { method: 'DELETE' }),
        supabaseServiceFetch(`spytify_direct_messages?room_id=eq.${SERVER_INVITES_ROOM_ID}&id=like.${encodeURIComponent(`${escapeLikePattern(`srv_inv_${serverId}_`)}%`)}`, { method: 'DELETE' }),
        supabaseServiceFetch(`spytify_direct_messages?room_id=eq.${JOIN_REQUESTS_ROOM_ID}&receiver_id=eq.${encodeURIComponent(serverId)}`, { method: 'DELETE' }),
        supabaseServiceFetch('spytify_community_servers?on_conflict=id', {
          method: 'POST',
          prefer: 'resolution=merge-duplicates',
          body: {
            id: serverId,
            owner_id: '',
            server_data: { id: serverId, deleted: true },
            deleted: true,
            updated_at: updatedAt,
          },
        }),
        supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
          method: 'POST',
          prefer: 'resolution=merge-duplicates',
          body: {
            id: `srv_reg_${serverId}`,
            room_id: SERVERS_REGISTRY_ROOM_ID,
            sender_id: 'system',
            receiver_id: serverId,
            sender_username: 'System',
            sender_display_name: 'System',
            content: JSON.stringify({ id: serverId, deleted: true }),
            sent_at: updatedAt,
          },
        }),
      ]);
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'fetch_server_by_id') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      const server = await fetchServerByIdService(serverId);
      if (!server || server.deleted) {
        return sendJson(res, 200, { ok: true, server: null });
      }
      const isOfficialAdmin = serverId === OFFICIAL_SERVER_ID ? await isVerifiedOfficialAdmin(verifiedUserId) : false;
      let resolvedServer = server;
      if (serverId === OFFICIAL_SERVER_ID && (await acquireOfficialBackfillSlot(300))) {
        try {
          const profilesRes = await supabaseServiceFetch('spytify_profiles?select=id&limit=500');
          if (profilesRes.ok && Array.isArray(profilesRes.data)) {
            const existingMembers = normalizeIdList(server.member_ids);
            const excluded = new Set([
              ...normalizeIdList(server.kicked_ids),
              ...normalizeIdList(server.opted_out_ids),
            ]);
            const allProfileIds = profilesRes.data
              .map((row) => (typeof row?.id === 'string' ? row.id.trim() : ''))
              .filter((id) => id && id !== 'usr_me' && !excluded.has(id));
            const merged = Array.from(new Set([...existingMembers, 'usr_music_bot', ...allProfileIds])).slice(0, 500);
            if (merged.length !== existingMembers.length || merged.some((id, idx) => existingMembers[idx] !== id)) {
              const updatedServer = { ...server, member_ids: merged };
              resolvedServer = updatedServer;
              const updatedAt = new Date().toISOString();
              await Promise.all([
                supabaseServiceFetch('spytify_community_servers?on_conflict=id', {
                  method: 'POST',
                  prefer: 'resolution=merge-duplicates',
                  body: {
                    id: updatedServer.id,
                    owner_id: updatedServer.owner_id || OFFICIAL_ADMIN_USER_ID,
                    server_data: updatedServer,
                    deleted: false,
                    updated_at: updatedAt,
                  },
                }),
                supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
                  method: 'POST',
                  prefer: 'resolution=merge-duplicates',
                  body: {
                    id: `srv_reg_${updatedServer.id}`,
                    room_id: SERVERS_REGISTRY_ROOM_ID,
                    sender_id: updatedServer.owner_id || OFFICIAL_ADMIN_USER_ID,
                    receiver_id: updatedServer.id,
                    sender_username: updatedServer.name || 'Server',
                    sender_display_name: updatedServer.name || 'Server',
                    sender_avatar: updatedServer.icon || '🎧',
                    content: JSON.stringify(updatedServer),
                    created_at: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
                    sent_at: updatedAt,
                  },
                }),
              ]).catch(() => {});
            }
          }
        } catch {}
      }
      if (!isOfficialAdmin && !isUserInServer(resolvedServer, verifiedUserId)) {
        return sendJson(res, 200, {
          ok: true,
          server: redactServerForNonMember(resolvedServer, verifiedUserId),
        });
      }
      return sendJson(res, 200, { ok: true, server: resolvedServer });
    }

    if (action === 'fetch_servers_audit') {
      const since = typeof body?.since === 'string' ? body.since.trim() : '';
      const commPath = since
        ? `spytify_community_servers?select=id,server_data,deleted,updated_at&updated_at=gt.${encodeURIComponent(since)}&order=updated_at.asc`
        : 'spytify_community_servers?select=id,server_data,deleted,updated_at&order=updated_at.asc';
      const commRes = await supabaseServiceFetch(commPath);
      const commRows = commRes.ok && Array.isArray(commRes.data) ? commRes.data : [];

      let legRows = [];
      if (!commRes.ok || (!since && commRows.length === 0)) {
        const legPath = since
          ? `spytify_direct_messages?select=content,sent_at&room_id=eq.${SERVERS_REGISTRY_ROOM_ID}&sent_at=gt.${encodeURIComponent(since)}&order=sent_at.asc`
          : `spytify_direct_messages?select=content,sent_at&room_id=eq.${SERVERS_REGISTRY_ROOM_ID}&order=sent_at.asc`;
        const legRes = await supabaseServiceFetch(legPath);
        if (legRes.ok && Array.isArray(legRes.data)) legRows = legRes.data;
      }

      const isOfficialAdmin = await isVerifiedOfficialAdmin(verifiedUserId);
      const scoped = filterServerAuditRowsForUser({
        communityRows: commRows,
        legacyRows: legRows,
        userId: verifiedUserId,
        isOfficialAdmin,
      });

      return sendJson(res, 200, {
        ok: true,
        communityRows: scoped.communityRows,
        legacyRows: scoped.legacyRows,
      });
    }

    if (action === 'list_communities') {
      const [communityRows, requests] = await Promise.all([
        supabaseServiceFetch(
          `spytify_community_servers?select=id,server_data&deleted=eq.false&or=(id.eq.${OFFICIAL_SERVER_ID},server_data->>is_public.eq.true)&order=updated_at.desc&limit=200`
        ),
        supabaseServiceFetch(
          `spytify_direct_messages?select=receiver_id&room_id=eq.${JOIN_REQUESTS_ROOM_ID}&sender_id=eq.${encodeURIComponent(verifiedUserId)}`
        ),
      ]);
      let servers = communityRows.ok && Array.isArray(communityRows.data) ? communityRows.data.map((row) => row.server_data) : [];
      if (servers.length === 0) {
        // Bảng cộng đồng chưa có hoặc còn trống: đọc sổ đăng ký máy chủ cũ.
        const registry = await supabaseServiceFetch(
          `spytify_direct_messages?select=content&room_id=eq.${SERVERS_REGISTRY_ROOM_ID}&order=sent_at.desc&limit=1000`
        );
        if (!registry.ok || !Array.isArray(registry.data)) {
          return sendJson(res, 502, { ok: false, error: 'Unable to load communities' });
        }
        servers = registry.data.map((row) => row.content);
      }
      const requestedIds = new Set((Array.isArray(requests.data) ? requests.data : []).map((row) => row.receiver_id));
      const communities = servers
        .map(parseServerRecord)
        .map((server) => toCommunityListing(server, verifiedUserId, requestedIds))
        .filter(Boolean)
        .sort((a, b) => Number(b.is_official) - Number(a.is_official) || b.member_count - a.member_count);
      return sendJson(res, 200, { ok: true, communities });
    }

    if (action === 'request_join') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      const check = validateJoinRequest(await fetchServerByIdService(serverId), verifiedUserId);
      if (!check.ok) return sendJson(res, check.status, { ok: false, error: check.error });
      const profile = await fetchProfileBasic(verifiedUserId);
      const saved = await supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates',
        body: {
          id: joinRequestRowId(serverId, verifiedUserId),
          room_id: JOIN_REQUESTS_ROOM_ID,
          sender_id: verifiedUserId,
          receiver_id: serverId,
          sender_username: profile?.username || 'operative',
          sender_display_name: profile?.display_name || profile?.username || 'Operative',
          sender_avatar: null,
          content: 'JOIN_REQUEST',
          created_at: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
          sent_at: new Date().toISOString(),
        },
      });
      return sendJson(res, saved.ok ? 200 : 502, { ok: saved.ok });
    }

    if (action === 'cancel_join_request') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      if (!serverId) return sendJson(res, 400, { ok: false, error: 'serverId is required' });
      const removed = await supabaseServiceFetch(
        `spytify_direct_messages?id=eq.${encodeURIComponent(joinRequestRowId(serverId, verifiedUserId))}`,
        { method: 'DELETE' }
      );
      return sendJson(res, removed.ok ? 200 : 502, { ok: removed.ok });
    }

    if (action === 'fetch_join_requests' || action === 'resolve_join_request') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      const server = await fetchServerByIdService(serverId);
      if (!isUserServerManager(server, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'Only the owner or a moderator can review requests' });
      }

      if (action === 'fetch_join_requests') {
        const rows = await supabaseServiceFetch(
          `spytify_direct_messages?select=sender_id,sender_username,sender_display_name,sent_at&room_id=eq.${JOIN_REQUESTS_ROOM_ID}&receiver_id=eq.${encodeURIComponent(serverId)}&order=sent_at.asc&limit=100`
        );
        if (!rows.ok || !Array.isArray(rows.data)) {
          return sendJson(res, 502, { ok: false, error: 'Unable to load requests' });
        }
        return sendJson(res, 200, {
          ok: true,
          requests: rows.data
            .filter((row) => !isUserInServer(server, row.sender_id))
            .map((row) => ({
              user_id: row.sender_id,
              username: row.sender_username,
              display_name: row.sender_display_name,
              sent_at: row.sent_at,
            })),
        });
      }

      const targetUserId = typeof body?.targetUserId === 'string' ? body.targetUserId.trim() : '';
      const rowPath = `spytify_direct_messages?id=eq.${encodeURIComponent(joinRequestRowId(serverId, targetUserId))}`;
      const pending = await supabaseServiceFetch(`${rowPath}&select=id&limit=1`);
      if (!targetUserId || !Array.isArray(pending.data) || pending.data.length === 0) {
        return sendJson(res, 404, { ok: false, error: 'This request was withdrawn or already answered' });
      }
      if (body?.accept === true && !isUserInServer(server, targetUserId)) {
        const check = validateJoinRequest(server, targetUserId);
        if (!check.ok) return sendJson(res, check.status, { ok: false, error: check.error });
        const saved = await persistServer({
          ...server,
          member_ids: [...normalizeIdList(server.member_ids), targetUserId],
        });
        if (!saved) return sendJson(res, 502, { ok: false, error: 'Unable to add the member' });
      }
      await supabaseServiceFetch(rowPath, { method: 'DELETE' });
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'send_invite') {
      const invite = body?.invite;
      const serverId = typeof invite?.serverId === 'string' ? invite.serverId.trim() : '';
      const targetUserId = typeof invite?.targetUserId === 'string' ? invite.targetUserId.trim() : '';
      if (!serverId || !targetUserId) {
        return sendJson(res, 400, { ok: false, error: 'serverId and targetUserId are required' });
      }
      const srv = await fetchServerByIdService(serverId);
      if (!srv && serverId !== OFFICIAL_SERVER_ID) {
        return sendJson(res, 404, { ok: false, error: 'Server not found' });
      }
      if (srv && !isUserInServer(srv, verifiedUserId)) {
        return sendJson(res, 403, { ok: false, error: 'Must be a server member to send invites' });
      }
      const isServerModerator = Boolean(
        srv && Array.isArray(srv.moderator_ids) && srv.moderator_ids.includes(verifiedUserId)
      );
      if (
        srv &&
        srv.allow_member_invites === false &&
        srv.owner_id !== verifiedUserId &&
        !isServerModerator
      ) {
        return sendJson(res, 403, {
          ok: false,
          error: 'Member invites are disabled for this server',
        });
      }
      const profile = await fetchProfileBasic(verifiedUserId);
      const rowId = `srv_inv_${serverId}_${targetUserId}`;
      const updatedAt = new Date().toISOString();
      const safeInvite = {
        ...invite,
        id: rowId,
        serverId,
        targetUserId,
        inviterId: verifiedUserId,
        inviterUsername: profile?.username || invite?.inviterUsername || 'operative',
        inviterDisplayName: profile?.display_name || invite?.inviterDisplayName || 'Operative',
        inviterAvatar: null,
        createdAt: typeof invite?.createdAt === 'string' ? invite.createdAt : updatedAt,
      };

      await Promise.all([
        supabaseServiceFetch('spytify_community_invites?on_conflict=id', {
          method: 'POST',
          prefer: 'resolution=merge-duplicates',
          body: {
            id: rowId,
            server_id: serverId,
            sender_id: verifiedUserId,
            receiver_id: targetUserId,
            invite_data: safeInvite,
            created_at: safeInvite.createdAt,
            updated_at: updatedAt,
          },
        }),
        supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
          method: 'POST',
          prefer: 'resolution=merge-duplicates',
          body: {
            id: rowId,
            room_id: SERVER_INVITES_ROOM_ID,
            sender_id: verifiedUserId,
            receiver_id: targetUserId,
            sender_username: safeInvite.inviterUsername,
            sender_display_name: safeInvite.inviterDisplayName,
            sender_avatar: null,
            content: JSON.stringify(safeInvite),
            created_at: safeInvite.createdAt,
            sent_at: updatedAt,
          },
        }),
      ]);
      await sendToInbox(targetUserId, 'voice_call_invite', {
        callId: `invite_${Date.now()}`,
        fromUserId: verifiedUserId,
        fromUsername: safeInvite.inviterUsername,
        fromDisplayName: safeInvite.inviterDisplayName,
        targetUserId,
        serverId,
        serverName: String(srv?.name || 'Spy Jam').slice(0, 100),
        channelId: String(invite?.channelId || '').slice(0, 160),
        channelName: String(invite?.channelName || '').slice(0, 100),
        isVoice: invite?.isVoice !== false,
        isDmCall: false,
      });
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'remove_invite') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      const targetUserId = typeof body?.targetUserId === 'string' ? body.targetUserId.trim() : '';
      if (!serverId || !targetUserId) {
        return sendJson(res, 400, { ok: false, error: 'serverId and targetUserId are required' });
      }
      const rowId = `srv_inv_${serverId}_${targetUserId}`;
      let allowed = targetUserId === verifiedUserId;
      if (!allowed) {
        const srv = await fetchServerByIdService(serverId);
        const isOfficialAdmin = serverId === OFFICIAL_SERVER_ID ? await isVerifiedOfficialAdmin(verifiedUserId) : false;
        if (isUserServerManager(srv, verifiedUserId, isOfficialAdmin)) {
          allowed = true;
        } else {
          const check = await supabaseServiceFetch(
            `spytify_direct_messages?select=sender_id&id=eq.${encodeURIComponent(rowId)}&limit=1`
          );
          if (check.data?.[0]?.sender_id === verifiedUserId) allowed = true;
        }
      }
      if (!allowed) {
        return sendJson(res, 403, { ok: false, error: 'Insufficient permissions to remove invite' });
      }
      await Promise.all([
        supabaseServiceFetch(`spytify_community_invites?id=eq.${encodeURIComponent(rowId)}`, { method: 'DELETE' }),
        supabaseServiceFetch(`spytify_direct_messages?id=eq.${encodeURIComponent(rowId)}`, { method: 'DELETE' }),
      ]);
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'fetch_invites') {
      const [commRes, legRes] = await Promise.all([
        supabaseServiceFetch(
          `spytify_community_invites?select=id,sender_id,receiver_id,invite_data&or=(sender_id.eq.${encodeURIComponent(verifiedUserId)},receiver_id.eq.${encodeURIComponent(verifiedUserId)})`
        ),
        supabaseServiceFetch(
          `spytify_direct_messages?select=sender_id,receiver_id,content&room_id=eq.${SERVER_INVITES_ROOM_ID}&or=(sender_id.eq.${encodeURIComponent(verifiedUserId)},receiver_id.eq.${encodeURIComponent(verifiedUserId)})`
        ),
      ]);
      return sendJson(res, 200, {
        ok: true,
        communityRows: commRes.ok && Array.isArray(commRes.data) ? commRes.data : [],
        legacyRows: legRes.ok && Array.isArray(legRes.data) ? legRes.data : [],
      });
    }

    if (action === 'fetch_follow_graph') {
      const r = await supabaseServiceFetch(
        `spytify_direct_messages?select=sender_id,receiver_id,sender_username,sender_display_name,created_at&room_id=eq.${FOLLOW_GRAPH_ROOM_ID}&or=(sender_id.eq.${encodeURIComponent(verifiedUserId)},receiver_id.eq.${encodeURIComponent(verifiedUserId)})`
      );
      const myFollowingIds = [];
      const followersOfMe = [];
      if (r.ok && Array.isArray(r.data)) {
        for (const row of r.data) {
          if (row?.sender_id === verifiedUserId && row?.receiver_id) {
            myFollowingIds.push(row.receiver_id);
          } else if (row?.receiver_id === verifiedUserId && row?.sender_id) {
            followersOfMe.push({
              followerId: row.sender_id,
              targetId: row.receiver_id,
              followerUsername: row.sender_username || 'operative',
              followerDisplayName: row.sender_display_name || row.sender_username || 'Operative',
              followerAvatar: null,
              createdAt: row.created_at || '',
            });
          }
        }
      }
      return sendJson(res, 200, { ok: r.ok, myFollowingIds, followersOfMe });
    }

    if (action === 'push_follow') {
      const targetId = typeof body?.targetId === 'string' ? body.targetId.trim() : '';
      if (!targetId || targetId === verifiedUserId) {
        return sendJson(res, 400, { ok: false, error: 'Valid targetId is required' });
      }
      const profile = await fetchProfileBasic(verifiedUserId);
      const r = await supabaseServiceFetch('spytify_direct_messages?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates',
        body: {
          id: `follow_${verifiedUserId}_${targetId}`,
          room_id: FOLLOW_GRAPH_ROOM_ID,
          sender_id: verifiedUserId,
          receiver_id: targetId,
          sender_username: profile?.username || 'operative',
          sender_display_name: profile?.display_name || profile?.username || 'Operative',
          sender_avatar: null,
          content: 'FOLLOW',
          created_at: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
          sent_at: new Date().toISOString(),
        },
      });
      return sendJson(res, r.ok ? 200 : 502, { ok: r.ok });
    }

    if (action === 'remove_follow') {
      const targetId = typeof body?.targetId === 'string' ? body.targetId.trim() : '';
      if (!targetId) {
        return sendJson(res, 400, { ok: false, error: 'targetId is required' });
      }
      const r = await supabaseServiceFetch(
        `spytify_direct_messages?id=eq.${encodeURIComponent(`follow_${verifiedUserId}_${targetId}`)}`,
        { method: 'DELETE' }
      );
      return sendJson(res, r.ok ? 200 : 502, { ok: r.ok });
    }

    return sendJson(res, 400, { ok: false, error: 'Unknown community action' });
  } catch (err) {
    return sendJson(res, 502, {
      ok: false,
      error: err?.message || 'Community service request failed',
    });
  }
}
