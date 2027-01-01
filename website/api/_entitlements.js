// Quyền lợi Free và Premium. Mọi hạn mức AI ở đây tính bằng token mỗi ngày. Mọi API đều tính quyền ở đây để không nơi nào lệch nơi nào.
import { buildSupabaseRestHeaders, getSupabaseServerConfig } from './_security.js';

export const DAY_MS = 24 * 60 * 60 * 1000;
export const MAX_AI_DAILY_LIMIT = 500_000;
export const MAX_FREE_AI_DAILY_LIMIT = 50_000;
export const MAX_SERVERS_LIMIT = 50;
export const ENTITLEMENT_COLUMNS =
  'id,plan_tier,premium_expires_at,premium_lifetime,ai_daily_limit_override,suspended_until,suspended_reason';

// Khóa không thời hạn lưu bằng mốc này, để mọi nơi chỉ cần so một ngày.
export const SUSPENDED_FOREVER = '9999-12-31T00:00:00.000Z';

export const DEFAULT_AI_SETTINGS = Object.freeze({
  aiEnabled: true,
  premiumDailyAiLimit: 60_000,
  freeDailyAiLimit: 5_000,
  freeMaxScreenShare: '720p60',
  premiumMaxScreenShare: '1080p60',
  // Số máy chủ Spy Jam mỗi người tự tạo được. Máy chủ của người khác không tính.
  freeMaxServers: 2,
  premiumMaxServers: 5,
  testerIds: [],
});

const SCREEN_SHARE_PRESETS = ['720p30', '720p60', '1080p30', '1080p60'];
const AI_SETTINGS_ID = 'ai';
const AI_SETTINGS_TTL_MS = 30_000;
// Hạn mức token AI tính lại lúc 0 giờ Việt Nam.
const VIETNAM_OFFSET_MS = 7 * 60 * 60 * 1000;

let cachedSettings = null;
let cachedSettingsAt = 0;

export function resetEntitlementsCacheForTests() {
  cachedSettings = null;
  cachedSettingsAt = 0;
}

/** Ngày đang tính token và lúc hạn mức được làm mới. */
export function aiUsageDay(now = Date.now()) {
  const day = new Date(now + VIETNAM_OFFSET_MS).toISOString().slice(0, 10);
  return { day, resetsAt: new Date(Date.parse(`${day}T00:00:00Z`) + DAY_MS - VIETNAM_OFFSET_MS).toISOString() };
}

export function isSuspended(profile, now = Date.now()) {
  return Boolean(profile?.suspended_until) && Date.parse(profile.suspended_until) > now;
}

/** Nội dung trả về khi tài khoản đang bị khóa. */
export function suspendedPayload(profile) {
  const forever = profile.suspended_until >= '9999';
  const reason = String(profile.suspended_reason || '').trim();
  const until = forever
    ? ''
    : ` đến ${new Date(profile.suspended_until).toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}`;
  return {
    ok: false,
    code: 'ACCOUNT_SUSPENDED',
    error: `Tài khoản đang bị khóa${until}.${reason ? ` Lý do: ${reason}` : ''}`,
    suspendedReason: reason,
    suspendedUntil: forever ? null : profile.suspended_until,
  };
}

function parsePreset(preset) {
  const [height, fps] = preset.split('p').map(Number);
  return { height, fps };
}

export function resolveEntitlements(profile, { aiSettings, now = Date.now() } = {}) {
  const settings = { ...DEFAULT_AI_SETTINGS, ...aiSettings };
  const suspended = isSuspended(profile, now);
  const hasPlan = profile?.plan_tier === 'premium' && !suspended;
  const premiumLifetime = Boolean(hasPlan && profile.premium_lifetime);
  const isPremium = Boolean(hasPlan && (premiumLifetime || Date.parse(profile.premium_expires_at) > now));

  // Mức riêng đi theo gói: hết hạn Premium thì mức riêng cũng hết, nếu không
  // tài khoản được cấp mức cao sẽ giữ mức đó mãi mãi.
  const override = profile?.ai_daily_limit_override;
  const premiumLimit = Number.isInteger(override) && override >= 0 ? override : settings.premiumDailyAiLimit;
  const aiDailyLimit = suspended ? 0 : isPremium ? premiumLimit : settings.freeDailyAiLimit;

  const max = parsePreset(isPremium ? settings.premiumMaxScreenShare : settings.freeMaxScreenShare);
  return {
    tier: isPremium ? 'premium' : 'free',
    isPremium,
    isSuspended: suspended,
    premiumExpiresAt: isPremium && !premiumLifetime ? profile.premium_expires_at : null,
    premiumLifetime,
    aiDailyLimit,
    maxServers: isPremium ? settings.premiumMaxServers : settings.freeMaxServers,
    maxScreenShareResolution: `${max.height}p`,
    maxScreenShareFps: max.fps,
    allowedScreenSharePresets: SCREEN_SHARE_PRESETS.filter((preset) => {
      const { height, fps } = parsePreset(preset);
      return height <= max.height && fps <= max.fps;
    }),
  };
}

/**
 * Hạn Premium mới. Cộng dồn thì tính từ hạn đang có, để người gia hạn sớm không mất ngày.
 * Trả về `{ error }` khi yêu cầu không hợp lệ.
 */
export function computePremiumGrant(profile, { mode, days, untilIso, extendFromCurrent } = {}, now = Date.now()) {
  if (mode === 'lifetime') return { premium_lifetime: true, premium_expires_at: null };
  const current = resolveEntitlements({ ...profile, suspended_until: null }, { now });
  if (current.premiumLifetime && extendFromCurrent) {
    return { error: 'Tài khoản đang có Premium vĩnh viễn nên không cộng thêm ngày được.' };
  }
  let expires;
  if (mode === 'days') {
    if (!Number.isInteger(days) || days < 1 || days > 3650) return { error: 'Số ngày phải từ 1 đến 3650.' };
    const from = extendFromCurrent && current.isPremium ? Date.parse(profile.premium_expires_at) : now;
    expires = from + days * DAY_MS;
  } else if (mode === 'until') {
    expires = Date.parse(untilIso);
    if (!(expires > now)) return { error: 'Ngày hết hạn phải ở tương lai.' };
  } else {
    return { error: 'mode phải là days, until hoặc lifetime.' };
  }
  return { premium_lifetime: false, premium_expires_at: new Date(expires).toISOString() };
}

/** Gộp thay đổi vào cấu hình AI hiện có. Trả về `{ error }` khi có giá trị sai. */
export function mergeAiSettings(current, changes) {
  if (!changes || typeof changes !== 'object' || Array.isArray(changes)) return { error: 'Thiếu settings.' };
  const next = { ...DEFAULT_AI_SETTINGS, ...current };
  for (const key of Object.keys(DEFAULT_AI_SETTINGS)) {
    const value = changes[key];
    if (value === undefined) continue;
    const valid =
      key === 'aiEnabled'
        ? typeof value === 'boolean'
        : key === 'testerIds'
          ? Array.isArray(value) && value.length <= 100 && value.every((id) => /^usr_[\w-]{2,64}$/.test(id))
          : key.endsWith('ScreenShare')
            ? SCREEN_SHARE_PRESETS.includes(value)
            : key.endsWith('MaxServers')
              ? Number.isInteger(value) && value >= 1 && value <= MAX_SERVERS_LIMIT
              : Number.isInteger(value) &&
                value >= 0 &&
                value <= (key === 'freeDailyAiLimit' ? MAX_FREE_AI_DAILY_LIMIT : MAX_AI_DAILY_LIMIT);
    if (!valid) return { error: `Giá trị ${key} không hợp lệ.` };
    next[key] = value;
  }
  return { settings: next };
}

/** Gọi Supabase bằng service_role. Không ném lỗi: mất mạng cũng trả `ok: false`. */
export async function serviceFetch(path, { method = 'GET', body, prefer } = {}) {
  const { url } = getSupabaseServerConfig();
  const key = String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim();
  if (!url || !key) return { ok: false, status: 503, data: null };
  try {
    const res = await fetch(`${url}/rest/v1/${path}`, {
      method,
      headers: buildSupabaseRestHeaders(key, {
        ...(prefer && { Prefer: prefer }),
        ...(body !== undefined && { 'Content-Type': 'application/json' }),
      }),
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(7000),
    });
    const text = await res.text();
    return { ok: res.ok, status: res.status, data: text ? JSON.parse(text) : null };
  } catch {
    return { ok: false, status: 502, data: null };
  }
}

export async function loadAiSettings({ fresh = false } = {}) {
  if (!fresh && cachedSettings && Date.now() - cachedSettingsAt < AI_SETTINGS_TTL_MS) return cachedSettings;
  const res = await serviceFetch(`spytify_admin_settings?select=value&id=eq.${AI_SETTINGS_ID}&limit=1`);
  // Đọc lỗi thì giữ cấu hình gần nhất, để nút tắt AI khẩn cấp không tự bật lại.
  if (!res.ok) return cachedSettings || DEFAULT_AI_SETTINGS;
  cachedSettings = { ...DEFAULT_AI_SETTINGS, ...res.data?.[0]?.value };
  cachedSettingsAt = Date.now();
  return cachedSettings;
}

export async function saveAiSettings(settings, adminId) {
  const res = await serviceFetch('spytify_admin_settings?on_conflict=id', {
    method: 'POST',
    prefer: 'resolution=merge-duplicates',
    body: { id: AI_SETTINGS_ID, value: settings, updated_by: adminId, updated_at: new Date().toISOString() },
  });
  if (res.ok) {
    cachedSettings = settings;
    cachedSettingsAt = Date.now();
  }
  return res.ok;
}

/** Quyền của một tài khoản. Không đọc được hồ sơ thì trả quyền Free và `known: false`. */
export async function loadEntitlements(userId) {
  const [aiSettings, res] = await Promise.all([
    loadAiSettings(),
    serviceFetch(`spytify_profiles?select=${ENTITLEMENT_COLUMNS}&id=eq.${encodeURIComponent(userId)}&limit=1`),
  ]);
  const profile = (res.ok && res.data?.[0]) || null;
  return { known: res.ok, aiSettings, entitlements: resolveEntitlements(profile, { aiSettings }) };
}

export async function readAiUsage(userId) {
  const { day } = aiUsageDay();
  const res = await serviceFetch(
    `spytify_ai_usage_daily?select=used&user_id=eq.${encodeURIComponent(userId)}&day=eq.${day}&limit=1`
  );
  if (!res.ok) return null;
  return Number(res.data?.[0]?.used) || 0;
}

/** Trừ số token AI đã dùng. Trả về tổng token đã dùng, -1 khi hết hạn mức, null khi không đếm được. */
export async function consumeAiTokens(userId, limit, day, amount = 1) {
  const step = Math.max(1, Math.floor(Number(amount) || 1));
  const res = await serviceFetch('rpc/spytify_ai_consume', {
    method: 'POST',
    body: { p_user_id: userId, p_day: day, p_limit: limit, p_amount: step },
  });
  return res.ok && Number.isInteger(res.data) ? res.data : null;
}

export async function refundAiTokens(userId, day, amount = 1) {
  const step = Math.max(1, Math.floor(Number(amount) || 1));
  await serviceFetch('rpc/spytify_ai_refund', {
    method: 'POST',
    body: { p_user_id: userId, p_day: day, p_amount: step },
  });
}
