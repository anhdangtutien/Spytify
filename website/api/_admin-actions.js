// Thao tác quản trị người dùng, Premium, mã quà, ticket, AI và nhật ký.
// admin-config.js đã xác thực admin trước khi gọi vào đây.
import crypto from 'node:crypto';
import { escapeLikePattern, invalidateTokenVersionCache } from './_security.js';
import {
  DAY_MS,
  ENTITLEMENT_COLUMNS,
  MAX_AI_DAILY_LIMIT,
  SUSPENDED_FOREVER,
  aiUsageDay,
  computePremiumGrant,
  loadAiSettings,
  mergeAiSettings,
  resolveEntitlements,
  saveAiSettings,
  serviceFetch,
} from './_entitlements.js';
import { sendToInbox } from './_realtime.js';
import { CONFIG_ID, mergeThemeSchedule, readThemeSchedule } from './_theme-schedule.js';

const TICKETS_ROOM = 'spytify_support_tickets';
const SERVERS_ROOM = 'spytify_servers_registry';
const OFFICIAL_SERVER_ID = 'srv_spytify_official';
const TICKET_STATUSES = ['open', 'in_progress', 'resolved'];
const MAX_SCANNED = 1000;
const MAX_INLINE_AVATAR = 100_000;
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const USER_COLUMNS = `${ENTITLEMENT_COLUMNS},username,display_name,email,avatar,google_id,two_factor_enabled,token_version,premium_source,premium_note,premium_granted_at,updated_at`;
// Phần hồ sơ được chép vào nhật ký. Không có email, mật khẩu hay khóa 2FA.
const AUDITED_FIELDS = [
  'plan_tier',
  'premium_expires_at',
  'premium_lifetime',
  'premium_source',
  'premium_note',
  'ai_daily_limit_override',
  'suspended_until',
  'suspended_reason',
  'token_version',
];

export class AdminError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}
const fail = (status, message) => {
  throw new AdminError(status, message);
};

const cleanText = (value, max) => (typeof value === 'string' ? value.trim().slice(0, max) : '');
const eq = (value) => `eq.${encodeURIComponent(value)}`;
const clampInt = (value, min, max, fallback) =>
  Number.isFinite(Number(value)) && value !== null && value !== ''
    ? Math.max(min, Math.min(max, Math.floor(Number(value))))
    : fallback;
/** Giá trị trong ngoặc kép của bộ lọc PostgREST. */
const quoted = (value) => `"${String(value).replace(/[\\"]/g, '\\$&')}"`;
const contains = (columns, search) =>
  `or(${columns.map((column) => `${column}.ilike.${quoted(`%${escapeLikePattern(search)}%`)}`).join(',')})`;

function parseJson(value) {
  if (value && typeof value === 'object') return value;
  try {
    const parsed = JSON.parse(value);
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch {
    return null;
  }
}

async function query(path, options) {
  const res = await serviceFetch(path, options);
  if (!res.ok) fail(502, 'Supabase từ chối yêu cầu. Kiểm tra đã chạy supabase_premium_and_admin.sql chưa.');
  return res.data;
}

/** Bảng cộng đồng chưa có trên bản thật. Thiếu bảng thì trả null, lỗi khác vẫn báo như thường. */
async function queryCommunityServers(path, options) {
  const res = await serviceFetch(`spytify_community_servers?${path}`, options);
  if (!res.ok && res.status !== 404) fail(502, 'Supabase từ chối yêu cầu. Thử lại sau ít phút.');
  return res.ok ? res.data : null;
}

const setProfile = async (userId, fields) => {
  const rows = await query(`spytify_profiles?id=${eq(userId)}&select=${USER_COLUMNS}`, {
    method: 'PATCH',
    prefer: 'return=representation',
    body: fields,
  });
  return rows?.[0] || fail(404, 'Không tìm thấy tài khoản.');
};

async function findUser(userId) {
  const id = cleanText(userId, 160);
  if (!id) fail(400, 'Thiếu userId.');
  const rows = await query(`spytify_profiles?select=${USER_COLUMNS}&id=${eq(id)}&limit=1`);
  return rows?.[0] || fail(404, 'Không tìm thấy tài khoản.');
}

function userRow(row, aiSettings, aiUsedToday, ownedServers) {
  const rights = resolveEntitlements(row, { aiSettings });
  const avatar = String(row.avatar || '');
  return {
    id: row.id,
    username: row.username || '',
    display_name: row.display_name || '',
    email: row.email || '',
    // Ảnh nhúng quá lớn làm cả bảng nặng, để giao diện hiện chữ cái thay thế.
    avatar: avatar.startsWith('data:') && avatar.length > MAX_INLINE_AVATAR ? '' : avatar,
    hasGoogle: Boolean(row.google_id),
    twoFactorEnabled: Boolean(row.two_factor_enabled),
    plan_tier: row.plan_tier,
    isPremium: rights.isPremium,
    premium_expires_at: row.premium_expires_at,
    premium_lifetime: row.premium_lifetime,
    premium_source: row.premium_source,
    premium_note: row.premium_note,
    ai_daily_limit_override: row.ai_daily_limit_override,
    aiDailyLimit: rights.aiDailyLimit,
    aiUsedToday,
    maxScreenShareResolution: rights.maxScreenShareResolution,
    ownedServers,
    maxServers: rights.maxServers,
    suspended_until: row.suspended_until,
    suspended_reason: row.suspended_reason,
    updated_at: row.updated_at,
  };
}

async function usageOf(userIds) {
  if (userIds.length === 0) return new Map();
  const list = userIds.map((id) => encodeURIComponent(quoted(id))).join(',');
  const rows = await query(
    `spytify_ai_usage_daily?select=user_id,used&day=eq.${aiUsageDay().day}&user_id=in.(${list})`
  );
  return new Map(rows.map((row) => [row.user_id, row.used]));
}

/** Số máy chủ mỗi người đang có. Trả null khi chưa đếm được, để trang Người dùng vẫn mở. */
async function serverCountsOf(userIds) {
  if (userIds.length === 0) return new Map();
  const res = await serviceFetch('rpc/spytify_server_counts', { method: 'POST', body: { p_user_ids: userIds } });
  return res.ok && Array.isArray(res.data) ? new Map(res.data.map((row) => [row.user_id, row.owned])) : null;
}

const audited = (row) => Object.fromEntries(AUDITED_FIELDS.map((key) => [key, row?.[key] ?? null]));

/** Ghi nhật ký. Thao tác đã xong nên lỗi ở đây được báo lại chứ không đảo ngược. */
export async function audit(admin, action, targetType, targetId, { before = null, after = null, note } = {}) {
  const res = await serviceFetch('spytify_admin_audit_logs', {
    method: 'POST',
    body: {
      admin_id: admin.id,
      admin_username: admin.username || null,
      action,
      target_type: targetType,
      target_id: targetId,
      before_data: before,
      after_data: after,
      note: cleanText(note, 1000) || null,
    },
  });
  return res.ok ? {} : { auditLogged: false };
}

const activePremium = (now) =>
  `and(plan_tier.eq.premium,or(premium_lifetime.is.true,premium_expires_at.gt.${quoted(now)}))`;

const expiringSoon = (now) =>
  `and(plan_tier.eq.premium,premium_lifetime.is.false,premium_expires_at.gt.${quoted(now)},premium_expires_at.lte.${quoted(
    new Date(Date.parse(now) + 7 * DAY_MS).toISOString()
  )})`;

function userFilter(filter, now) {
  if (filter === 'premium') return activePremium(now);
  if (filter === 'expiring_soon') return expiringSoon(now);
  if (filter === 'suspended') return `suspended_until.gt.${quoted(now)}`;
  if (filter === 'free') {
    return `or(plan_tier.eq.free,and(premium_lifetime.is.false,or(premium_expires_at.is.null,premium_expires_at.lte.${quoted(now)})))`;
  }
  return '';
}

async function listUsers({ body, fetchPage }) {
  const search = cleanText(body.search, 80).replace(/^@/, '');
  const conditions = [
    userFilter(body.filter, new Date().toISOString()),
    search && contains(['id', 'username', 'display_name', 'email'], search),
  ].filter(Boolean);
  const { rows, total } = await fetchPage(
    `spytify_profiles?select=${USER_COLUMNS}` +
      (conditions.length ? `&and=${encodeURIComponent(`(${conditions.join(',')})`)}` : '') +
      `&order=updated_at.desc.nullslast,id.asc&limit=${clampInt(body.limit, 1, 100, 50)}` +
      `&offset=${clampInt(body.offset, 0, 1_000_000, 0)}`
  );
  const ids = rows.map((row) => row.id);
  const [aiSettings, usage, servers] = await Promise.all([loadAiSettings(), usageOf(ids), serverCountsOf(ids)]);
  return {
    total,
    rows: rows.map((row) =>
      userRow(row, aiSettings, usage.get(row.id) || 0, servers && (servers.get(row.id) || 0))
    ),
  };
}

/** Báo gói mới cho app đang mở để quyền đổi ngay. Gửi hỏng thì app biết ở lần hỏi gói kế tiếp. */
async function tellPlan(saved, aiSettings) {
  const entitlements = resolveEntitlements(saved, { aiSettings });
  await sendToInbox(saved.id, 'entitlements_changed', { entitlements });
  return entitlements;
}

async function grantPremium({ body, admin }) {
  const user = await findUser(body.userId);
  const grant = computePremiumGrant(user, body);
  if (grant.error) fail(400, grant.error);
  const limit = body.dailyAiLimitOverride;
  if (limit != null && !(Number.isInteger(limit) && limit >= 0 && limit <= MAX_AI_DAILY_LIMIT)) {
    fail(400, `Giới hạn AI phải từ 0 đến ${MAX_AI_DAILY_LIMIT}.`);
  }
  const source = body.source || 'manual';
  if (!['manual', 'promo', 'payment', 'tester'].includes(source)) fail(400, 'Nguồn cấp không hợp lệ.');
  const aiSettings = await loadAiSettings();
  const wasPremium = resolveEntitlements(user, { aiSettings }).isPremium;
  const saved = await setProfile(user.id, {
    plan_tier: 'premium',
    ...grant,
    premium_granted_at: new Date().toISOString(),
    premium_granted_by: admin.id,
    premium_source: source,
    premium_note: cleanText(body.note, 1000) || null,
    // Không gửi thì giữ mức riêng của gói đang chạy; gói đã hết hạn thì bỏ mức cũ.
    ai_daily_limit_override: limit === undefined ? (wasPremium ? user.ai_daily_limit_override : null) : limit,
  });
  const logged = await audit(admin, 'grant_premium', 'user', user.id, {
    before: audited(user),
    after: audited(saved),
    note: body.note,
  });
  const [usage, servers, entitlements] = await Promise.all([
    usageOf([user.id]),
    serverCountsOf([user.id]),
    tellPlan(saved, aiSettings),
  ]);
  return {
    user: userRow(saved, aiSettings, usage.get(user.id) || 0, servers && (servers.get(user.id) || 0)),
    entitlements,
    ...logged,
  };
}

async function revokePremium({ body, admin }) {
  const user = await findUser(body.userId);
  const saved = await setProfile(user.id, {
    plan_tier: 'free',
    premium_expires_at: null,
    premium_lifetime: false,
    ai_daily_limit_override: null,
  });
  const logged = await audit(admin, 'revoke_premium', 'user', user.id, {
    before: audited(user),
    after: audited(saved),
    note: body.note,
  });
  return { userId: user.id, entitlements: await tellPlan(saved, await loadAiSettings()), ...logged };
}

async function resetUserAiQuota({ body, admin }) {
  const user = await findUser(body.userId);
  const before = (await usageOf([user.id])).get(user.id) || 0;
  await query(`spytify_ai_usage_daily?user_id=${eq(user.id)}&day=eq.${aiUsageDay().day}`, { method: 'DELETE' });
  const logged = await audit(admin, 'reset_user_ai_quota', 'user', user.id, {
    before: { usedToday: before },
    after: { usedToday: 0 },
    note: body.note,
  });
  const { aiDailyLimit } = resolveEntitlements(user, { aiSettings: await loadAiSettings() });
  return { userId: user.id, usedToday: 0, remainingToday: aiDailyLimit, ...logged };
}

/** Làm mọi phiên đang mở hết hiệu lực, cả phiên Google do Supabase giữ. */
export async function endSessions(user, fields = {}) {
  const saved = await setProfile(user.id, { ...fields, token_version: (Number(user.token_version) || 1) + 1 });
  invalidateTokenVersionCache(user.id);
  if (!user.google_id) return { saved };
  const res = await serviceFetch('rpc/spytify_revoke_google_sessions', {
    method: 'POST',
    body: { p_auth_user_id: user.google_id },
  });
  return { saved, googleSessionsRevoked: res.ok && res.data === true };
}

async function forceLogout({ body, admin }) {
  const user = await findUser(body.userId);
  const { saved, ...google } = await endSessions(user);
  const logged = await audit(admin, 'force_logout_user', 'user', user.id, {
    before: audited(user),
    after: audited(saved),
    note: body.note,
  });
  return { userId: user.id, tokenVersion: saved.token_version, ...google, ...logged };
}

async function suspendUser({ body, admin, isAdminProfile }) {
  const user = await findUser(body.userId);
  if (isAdminProfile(user)) fail(403, 'Không khóa được tài khoản admin.');
  const reason = cleanText(body.reason, 500);
  if (!reason) fail(400, 'Cần nhập lý do khóa.');
  let until = SUSPENDED_FOREVER;
  if (body.untilIso !== null) {
    const time = Date.parse(body.untilIso);
    if (!(time > Date.now())) fail(400, 'Thời điểm mở khóa phải ở tương lai.');
    until = new Date(time).toISOString();
  }
  const { saved, ...google } = await endSessions(user, { suspended_until: until, suspended_reason: reason });
  const logged = await audit(admin, 'suspend_user', 'user', user.id, {
    before: audited(user),
    after: audited(saved),
    note: reason,
  });
  await tellPlan(saved, await loadAiSettings());
  return { userId: user.id, suspendedUntil: until, ...google, ...logged };
}

async function unsuspendUser({ body, admin }) {
  const user = await findUser(body.userId);
  const saved = await setProfile(user.id, { suspended_until: null, suspended_reason: null });
  const logged = await audit(admin, 'unsuspend_user', 'user', user.id, {
    before: audited(user),
    after: audited(saved),
    note: body.note,
  });
  await tellPlan(saved, await loadAiSettings());
  return { userId: user.id, ...logged };
}

export function giftCodeStatus(row, now = Date.now()) {
  if (row.revoked) return 'revoked';
  if (row.used_count >= row.max_uses) return 'exhausted';
  if (row.expires_at && Date.parse(row.expires_at) <= now) return 'expired';
  return 'active';
}

const withStatus = (row) => ({ ...row, status: giftCodeStatus(row) });

async function listGiftCodes({ body }) {
  const rows = (await query(`spytify_premium_codes?select=*&order=created_at.desc,code.asc&limit=${MAX_SCANNED}`)).map(
    withStatus
  );
  const wanted = body.status || 'all';
  return { codes: wanted === 'all' ? rows : rows.filter((row) => row.status === wanted) };
}

function randomCode(prefix) {
  const part = () => Array.from({ length: 4 }, () => CODE_ALPHABET[crypto.randomInt(CODE_ALPHABET.length)]).join('');
  return `${prefix}-${part()}-${part()}-${part()}`;
}

async function createGiftCodes({ body, admin }) {
  const whole = (value, min, max, fallback, label) => {
    if (value == null) return fallback;
    return Number.isInteger(value) && value >= min && value <= max
      ? value
      : fail(400, `${label} phải từ ${min} đến ${max}.`);
  };
  const prefix = (cleanText(body.prefix, 20) || 'SPY').toUpperCase();
  if (!/^[A-Z0-9]{2,8}$/.test(prefix)) fail(400, 'Tiền tố chỉ gồm 2 đến 8 chữ cái hoặc số.');
  const lifetime = body.isLifetime === true;
  const days = whole(body.durationDays, 1, 3650, null, 'Số ngày');
  if (!lifetime && !days) fail(400, 'Cần chọn thời hạn hoặc vĩnh viễn.');
  let expiresAt = null;
  if (body.expiresAt) {
    const time = Date.parse(body.expiresAt);
    if (!(time > Date.now())) fail(400, 'Hạn của mã phải ở tương lai.');
    expiresAt = new Date(time).toISOString();
  }
  const fields = {
    duration_days: lifetime ? null : days,
    is_lifetime: lifetime,
    daily_ai_limit: whole(body.dailyAiLimit, 0, MAX_AI_DAILY_LIMIT, null, 'Giới hạn AI'),
    max_uses: whole(body.maxUses, 1, 10_000, 1, 'Số lượt dùng'),
    expires_at: expiresAt,
    created_by: admin.id,
    note: cleanText(body.note, 1000) || null,
  };
  const count = whole(body.count, 1, 20, 1, 'Số mã');
  const saved = await query('spytify_premium_codes', {
    method: 'POST',
    prefer: 'return=representation',
    body: Array.from({ length: count }, () => ({ code: randomCode(prefix), ...fields })),
  });
  const logged = await audit(admin, 'create_gift_code', 'gift_code', saved.map((row) => row.code).join(', '), {
    after: { count, ...fields },
    note: body.note,
  });
  return { codes: saved.map(withStatus), ...logged };
}

async function revokeGiftCode({ body, admin }) {
  const code = cleanText(body.code, 60).toUpperCase();
  if (!code) fail(400, 'Thiếu mã.');
  const rows = await query(`spytify_premium_codes?code=${eq(code)}`, {
    method: 'PATCH',
    prefer: 'return=representation',
    body: { revoked: true },
  });
  if (!rows?.[0]) fail(404, 'Không tìm thấy mã.');
  const logged = await audit(admin, 'revoke_gift_code', 'gift_code', code, {
    after: { revoked: true, used_count: rows[0].used_count, max_uses: rows[0].max_uses },
    note: body.note,
  });
  return { code, ...logged };
}

export function ticketRow(row) {
  const data = parseJson(row.content);
  if (!data) return null;
  return {
    id: row.id,
    ticketId: data.ticketId || row.id,
    source: data.source || 'app',
    contentHidden: Boolean(data.contentHidden),
    status: TICKET_STATUSES.includes(data.status) ? data.status : 'open',
    category: data.category || 'other',
    categoryLabel: data.categoryLabel || '',
    title: data.title || '',
    description: data.description || '',
    email: data.email || '',
    username: data.username || '',
    verifiedUserId: data.verifiedUserId || null,
    appVersion: data.appVersion || '',
    platform: data.platform || '',
    attachments: Array.isArray(data.attachments) ? data.attachments : [],
    adminNote: data.adminNote || '',
    createdAt: data.createdAt || row.sent_at,
    updatedAt: data.updatedAt || data.createdAt || row.sent_at,
  };
}

// Trạng thái nằm trong nội dung JSON dạng chữ nên phải lọc sau khi đọc.
const loadTickets = async () =>
  (
    await query(
      `spytify_direct_messages?select=id,content,sent_at&room_id=eq.${TICKETS_ROOM}&order=sent_at.desc&limit=${MAX_SCANNED}`
    )
  )
    .map(ticketRow)
    .filter(Boolean);

async function listTickets({ body }) {
  const search = cleanText(body.search, 80).toLowerCase();
  const rows = (await loadTickets()).filter(
    (row) =>
      (!body.status || body.status === 'all' || row.status === body.status) &&
      (!body.category || body.category === 'all' || row.category === body.category) &&
      (!search ||
        [row.ticketId, row.title, row.description, row.email, row.username].some((text) =>
          String(text).toLowerCase().includes(search)
        ))
  );
  return { total: rows.length, rows: rows.slice(0, clampInt(body.limit, 1, 200, 100)) };
}

async function updateTicket({ body, admin }) {
  const wanted = cleanText(body.ticketId, 80);
  if (!/^[\w-]{3,80}$/.test(wanted)) fail(400, 'Mã ticket không hợp lệ.');
  if (!TICKET_STATUSES.includes(body.status)) fail(400, 'Trạng thái ticket không hợp lệ.');
  const lookup = wanted.startsWith('TKT-')
    ? `content=like.${encodeURIComponent(`*"ticketId":"${escapeLikePattern(wanted)}"*`)}`
    : `id=${eq(wanted)}`;
  const rows = await query(
    `spytify_direct_messages?select=id,content,sent_at&room_id=eq.${TICKETS_ROOM}&${lookup}&limit=1`
  );
  const data = parseJson(rows?.[0]?.content) || fail(404, 'Không tìm thấy ticket.');
  const next = {
    ...data,
    status: body.status,
    ...(typeof body.adminNote === 'string' && { adminNote: cleanText(body.adminNote, 3000) }),
    updatedAt: new Date().toISOString(),
  };
  const content = JSON.stringify(next);
  await query(`spytify_direct_messages?id=${eq(rows[0].id)}&room_id=eq.${TICKETS_ROOM}`, {
    method: 'PATCH',
    body: { content },
  });
  const summary = ({ status = 'open', adminNote = '' }) => ({ status, adminNote });
  const logged = await audit(admin, 'update_support_ticket', 'ticket', data.ticketId || rows[0].id, {
    before: summary(data),
    after: summary(next),
  });
  return { ticket: ticketRow({ ...rows[0], content }), ...logged };
}

/** Ẩn hoặc mở lại máy chủ ở cả hai nơi app đọc: bảng cộng đồng và sổ đăng ký cũ. */
async function moderateServer({ body, admin }) {
  const serverId = cleanText(body.serverId, 160);
  if (!serverId || typeof body.deleted !== 'boolean') fail(400, 'Thiếu serverId hoặc deleted.');
  if (serverId === OFFICIAL_SERVER_ID) fail(403, 'Không ẩn được máy chủ chính thức.');
  const [community, registry] = await Promise.all([
    queryCommunityServers(`select=server_data,deleted&id=${eq(serverId)}&limit=1`),
    query(
      `spytify_direct_messages?select=id,content&id=${eq(`srv_reg_${serverId}`)}&room_id=eq.${SERVERS_ROOM}&limit=1`
    ),
  ]);
  const legacy = parseJson(registry?.[0]?.content);
  const stored = parseJson(community?.[0]?.server_data) || legacy;
  if (!stored) fail(404, 'Không tìm thấy máy chủ.');
  const wasDeleted = Boolean(community?.[0]?.deleted ?? stored.deleted);
  // Chủ phòng tự xóa thì dữ liệu đã mất, không phải bị admin ẩn.
  if (!stored.owner_id || (wasDeleted && !stored.moderated)) {
    fail(409, 'Chủ máy chủ đã tự xóa máy chủ này nên không ẩn hay khôi phục được.');
  }
  const { deleted: _deleted, moderated: _moderated, ...server } = stored;
  const next = body.deleted ? { ...server, deleted: true, moderated: true } : server;
  const now = new Date().toISOString();
  await queryCommunityServers('on_conflict=id', {
    method: 'POST',
    prefer: 'resolution=merge-duplicates',
    body: { id: serverId, owner_id: server.owner_id, server_data: next, deleted: body.deleted, updated_at: now },
  });
  if (registry?.[0]) {
    await query(`spytify_direct_messages?id=${eq(registry[0].id)}`, {
      method: 'PATCH',
      body: { content: JSON.stringify(next), sent_at: now },
    });
  }
  const logged = await audit(admin, 'moderate_server', 'server', serverId, {
    before: { name: server.name, deleted: wasDeleted },
    after: { name: server.name, deleted: body.deleted },
    note: body.reason,
  });
  return { serverId, deleted: body.deleted, ...logged };
}

async function updateAiSettings({ body, admin }) {
  const before = await loadAiSettings({ fresh: true });
  const { settings, error } = mergeAiSettings(before, body.settings);
  if (error) fail(400, error);
  if (!(await saveAiSettings(settings, admin.id))) fail(502, 'Chưa lưu được cấu hình AI.');
  const logged = await audit(admin, 'update_ai_settings', 'settings', 'ai', { before, after: settings });
  return { settings, ...logged };
}

async function loadRemoteConfig() {
  const rows = await query(`spytify_direct_messages?select=content&id=eq.${CONFIG_ID}&limit=1`);
  return parseJson(rows?.[0]?.content) || fail(409, 'Chưa có cấu hình trên máy chủ. Hãy bấm Đồng bộ Cloud một lần trước.');
}

/** Chỉ sửa phần lịch theme, không đụng thông báo, phiên bản hay bảo trì. */
async function updateThemeSchedule({ body, admin }) {
  const config = await loadRemoteConfig();
  const before = readThemeSchedule(config.themeSchedule);
  const { schedule, error } = mergeThemeSchedule(before, body.changes);
  if (error) fail(400, error);
  const now = new Date().toISOString();
  const rows = await query(`spytify_direct_messages?id=eq.${CONFIG_ID}&select=id`, {
    method: 'PATCH',
    prefer: 'return=representation',
    body: { content: JSON.stringify({ ...config, themeSchedule: schedule, updatedAt: now }), sent_at: now },
  });
  if (!rows?.[0]) fail(502, 'Chưa lưu được lịch theme.');
  const logged = await audit(admin, 'update_theme_schedule', 'settings', Object.keys(body.changes).join(', '), {
    before,
    after: schedule,
  });
  return { schedule, ...logged };
}

async function listAuditLogs({ body, fetchPage }) {
  const action = cleanText(body.actionFilter, 60);
  const search = cleanText(body.search, 80);
  const { rows, total } = await fetchPage(
    'spytify_admin_audit_logs?select=*' +
      (action && action !== 'all' ? `&action=${eq(action)}` : '') +
      (search
        ? `&and=${encodeURIComponent(`(${contains(['admin_username', 'admin_id', 'target_id', 'note'], search)})`)}`
        : '') +
      `&order=created_at.desc,id.desc&limit=${clampInt(body.limit, 1, 200, 50)}` +
      `&offset=${clampInt(body.offset, 0, 1_000_000, 0)}`
  );
  return { total, rows };
}

/** Số liệu thêm cho trang Tổng quan. Số nào không đọc được thì trả null. */
export async function premiumStats(count) {
  const now = new Date().toISOString();
  const users = (condition) =>
    count(`spytify_profiles?select=id&and=${encodeURIComponent(`(${condition})`)}&limit=1`);
  const [premiumActiveCount, premiumExpiring7dCount, openTicketsCount, aiTokensToday] = await Promise.all([
    users(activePremium(now)),
    users(expiringSoon(now)),
    loadTickets().then(
      (rows) => rows.filter((row) => row.status === 'open').length,
      () => null
    ),
    serviceFetch('rpc/spytify_ai_total', { method: 'POST', body: { p_day: aiUsageDay().day } }).then((res) =>
      res.ok ? Number(res.data) : null
    ),
  ]);
  // Spytify Admin bản cũ đọc `aiChatsToday` như số lượt, nên trả null để không hiện số token dưới nhãn đó.
  return { premiumActiveCount, premiumExpiring7dCount, openTicketsCount, aiTokensToday, aiChatsToday: null };
}

export const ADMIN_READ_ACTIONS = {
  list_users: listUsers,
  list_gift_codes: listGiftCodes,
  list_support_tickets: listTickets,
  get_ai_settings: async () => ({ settings: await loadAiSettings({ fresh: true }) }),
  list_audit_logs: listAuditLogs,
  get_theme_schedule: async () => ({ schedule: readThemeSchedule((await loadRemoteConfig()).themeSchedule) }),
};

export const ADMIN_WRITE_ACTIONS = {
  grant_premium: grantPremium,
  revoke_premium: revokePremium,
  reset_user_ai_quota: resetUserAiQuota,
  create_gift_code: createGiftCodes,
  revoke_gift_code: revokeGiftCode,
  force_logout_user: forceLogout,
  suspend_user: suspendUser,
  unsuspend_user: unsuspendUser,
  update_support_ticket: updateTicket,
  moderate_server: moderateServer,
  update_ai_settings: updateAiSettings,
  update_theme_schedule: updateThemeSchedule,
};

/** Chạy một thao tác và trả về `{ status, payload }`. */
export async function runAdminAction(run, context) {
  try {
    return { status: 200, payload: { ok: true, ...(await run(context)) } };
  } catch (err) {
    if (!(err instanceof AdminError)) throw err;
    return {
      status: err.status,
      payload: { ok: false, error: err.message, ...(err.code ? { code: err.code } : {}) },
    };
  }
}
