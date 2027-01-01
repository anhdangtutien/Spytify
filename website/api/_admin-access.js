// Ai được vào Spytify Admin và được làm gì.
//
// - Tài khoản gốc: khai trên máy chủ, không gỡ được từ app.
// - admin: ngang quyền tài khoản gốc, nằm trong bảng spytify_admin_members.
// - mod: làm trực tiếp vài việc hằng ngày; việc nhạy cảm phải gửi yêu cầu chờ duyệt.
//
// Mật khẩu là bước một. Phiên quản trị chỉ được cấp sau bước hai: Google của đúng
// tài khoản đó, hoặc mã 2FA đang bật trên máy chủ.
import crypto from 'node:crypto';
import { generateTotpSecret, verifyTotpCode } from './account.js';
import { AdminError, audit, endSessions } from './_admin-actions.js';
import { loadAiSettings, serviceFetch } from './_entitlements.js';
import {
  authenticateApiCaller,
  getClientIp,
  getSessionSecret,
  isSameEmail,
  timingSafeEqualStrings,
} from './_security.js';

export const ADMIN_SESSION_HEADER = 'x-spytify-admin-session';
export const ADMIN_CONFIRM_HEADER = 'x-spytify-admin-confirm';

const SESSION_TTL_SEC = 12 * 3600;
const CONFIRM_TTL_SEC = 5 * 60;
const SETUP_TTL_SEC = 15 * 60;
const LOGOUT_LINK_TTL_SEC = 7 * 24 * 3600;
const GOOGLE_MAX_AGE_SEC = 10 * 60;
const MAX_PENDING_PER_MOD = 20;
const REQUEST_MAIL_GAP_MS = 10 * 60_000;
const SITE = 'https://www.spytify.stream';
const DEFAULT_FROM = 'Spytify <onboarding@resend.dev>';

/** Thao tác phải xác nhận lại bằng Google hoặc 2FA ngay trước khi làm. */
const CONFIRM_ACTIONS = new Set([
  'publish_config',
  'create_gift_code',
  'upsert_livekit_pool',
  'delete_livekit_pool',
  'grant_admin_role',
  'revoke_admin_role',
]);

/** Mod làm thẳng, không cần duyệt. Không có danh sách giftcode và nhật ký vì cả hai chứa mã còn dùng được. */
const MOD_ACTIONS = new Set([
  'stats',
  'list_users',
  'list_support_tickets',
  'update_support_ticket',
  'moderate_server',
  'inspect_data',
  'get_ai_settings',
  'get_theme_schedule',
  'list_livekit_pools',
  'list_admin_requests',
  'cancel_admin_request',
  'logout_all_admin_devices',
  'confirm_admin_action',
]);

/** Mod gửi yêu cầu, máy chủ chỉ chạy khi được duyệt. */
const REQUEST_ACTIONS = new Set([
  'publish_config',
  'upsert_livekit_pool',
  'delete_livekit_pool',
  'grant_premium',
  'revoke_premium',
  'reset_user_ai_quota',
  'create_gift_code',
  'revoke_gift_code',
  'update_ai_settings',
  'update_theme_schedule',
  'force_logout_user',
  'suspend_user',
  'unsuspend_user',
]);

const fail = (status, message, code) => {
  throw Object.assign(new AdminError(status, message), { code });
};
const eq = (value) => `eq.${encodeURIComponent(value)}`;
const text = (value, max) => (typeof value === 'string' ? value.trim().slice(0, max) : '');
const nowIso = () => new Date().toISOString();
const isManager = (access) => access.role === 'owner' || access.role === 'admin';

async function query(path, options) {
  const res = await serviceFetch(path, options);
  if (!res.ok) fail(502, 'Supabase từ chối yêu cầu. Kiểm tra đã chạy supabase_admin_roles.sql chưa.');
  return res.data || [];
}

/* ---------- Token ký bằng khóa máy chủ ---------- */

const mac = (kind, body) =>
  crypto.createHmac('sha256', getSessionSecret()).update(`spytify_admin_${kind}_v1.${body}`).digest('base64url');

export function signAdminToken(kind, profile, ttlSec = SESSION_TTL_SEC, extra = {}) {
  if (!getSessionSecret()) fail(503, 'Máy chủ chưa có khóa ký phiên.');
  const body = Buffer.from(
    JSON.stringify({
      ...extra,
      sub: profile.id,
      ver: Number(profile.token_version) || 1,
      exp: Math.floor(Date.now() / 1000) + ttlSec,
    })
  ).toString('base64url');
  return `${body}.${mac(kind, body)}`;
}

function readAdminToken(kind, token) {
  const [body, signature, extra] = String(token || '').split('.');
  if (!body || !signature || extra !== undefined || !getSessionSecret()) return null;
  if (!timingSafeEqualStrings(signature, mac(kind, body))) return null;
  const payload = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
  return payload.exp > Date.now() / 1000 ? payload : null;
}

/** Token còn hạn, đúng người, và chưa bị "đăng xuất tất cả". */
function holdsToken(kind, token, profile) {
  const payload = readAdminToken(kind, token);
  return Boolean(payload && payload.sub === profile.id && payload.ver === (Number(profile.token_version) || 1));
}

/* ---------- Vai trò ---------- */

/**
 * Vai trò của người gọi, hoặc null. `waiting` nghĩa là quyền đã cấp cho email này
 * nhưng chưa ai chứng minh mình giữ email: tài khoản mật khẩu tự khai email được.
 */
export async function resolveAccess(profile, auth, isOwner) {
  if (!profile?.id) return null;
  if (isOwner) return { role: 'owner' };
  const active = 'spytify_admin_members?select=email,role,user_id&revoked_at=is.null&limit=1';
  const [bound] = await query(`${active}&user_id=${eq(profile.id)}`);
  if (bound) return { role: bound.role, member: bound };
  const email = text(auth?.authType === 'supabase' ? auth.emailVerified && auth.email : profile.email, 160).toLowerCase();
  if (!email) return null;
  const [waiting] = await query(`${active}&user_id=is.null&email=${eq(email)}`);
  return waiting ? { role: waiting.role, member: waiting, waiting: true } : null;
}

/** Dùng ở nơi chỉ cần biết tài khoản có phải của ban quản trị không. */
export async function isAdminMember(userId) {
  const res = await serviceFetch(
    `spytify_admin_members?select=email&revoked_at=is.null&user_id=${eq(userId)}&limit=1`
  );
  return Boolean(res.ok && res.data?.[0]?.email);
}

/* ---------- Bước hai ---------- */

const hasTwoFactor = (profile) => Boolean(profile.two_factor_enabled && profile.two_factor_secret);

/** Mod phải có 2FA của chính mình. Tài khoản gốc và admin vẫn được dùng Google, để không tự khóa mình ở ngoài. */
export const needsTwoFactorSetup = (access, profile) => access.role === 'mod' && !hasTwoFactor(profile);

/** Lúc đăng nhập Google thật sự diễn ra. `iat` đổi mỗi lần làm mới phiên nên chỉ là dự phòng. */
function signedInAt(token) {
  try {
    const claims = JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString('utf8'));
    const times = (Array.isArray(claims.amr) ? claims.amr : []).map((m) => Number(m?.timestamp)).filter(Boolean);
    return times.length ? Math.max(...times) : Number(claims.iat) || 0;
  } catch {
    return 0;
  }
}

async function proveSecondStep({ body, profile, access }) {
  const googleToken = text(body.googleToken, 8192);
  if (googleToken) {
    const google = await authenticateApiCaller({ headers: { authorization: `Bearer ${googleToken}` } });
    const owns =
      google.ok &&
      google.authType === 'supabase' &&
      google.emailVerified === true &&
      (access.waiting
        ? isSameEmail(google.email, access.member.email)
        : google.googleId === profile.google_id || isSameEmail(google.email, profile.email));
    if (!owns) fail(403, `Tài khoản Google này không phải của ${profile.username || 'tài khoản đang đăng nhập'}.`);
    if (Date.now() / 1000 - signedInAt(googleToken) > GOOGLE_MAX_AGE_SEC) {
      fail(403, 'Xác nhận Google đã quá 10 phút. Hãy xác nhận lại.');
    }
    return;
  }
  if (access.waiting) fail(403, 'Lần đầu vào Admin phải xác nhận bằng Google của email được cấp quyền.');
  if (!hasTwoFactor(profile)) {
    fail(403, 'Tài khoản này chưa bật 2FA trên máy chủ. Hãy xác nhận bằng Google.');
  }
  if (!verifyTotpCode(profile.two_factor_secret, body.code)) fail(403, 'Mã 6 số không đúng hoặc đã hết hạn.');
}

/** Gắn quyền vào tài khoản. Chỉ gọi sau khi đã xác nhận Google của đúng email được cấp. */
async function claimRole({ profile, access }) {
  if (!access.waiting) return;
  const claimed = await query(
    `spytify_admin_members?email=${eq(access.member.email)}&user_id=is.null&revoked_at=is.null`,
    { method: 'PATCH', prefer: 'return=representation', body: { user_id: profile.id } }
  );
  if (!claimed[0]) fail(409, 'Quyền của email này vừa thay đổi. Hãy đăng nhập lại.');
}

const requirePasswordSession = (auth) =>
  auth.authType === 'spytify_session' || fail(403, 'Hãy nhập mật khẩu trước khi xác nhận bước hai.');

/**
 * Cấp khóa 2FA mới cho mod chưa có. Phải xác nhận Google trước: nếu không, kẻ chỉ có
 * mật khẩu sẽ tự gắn khóa của mình. Khóa chưa được lưu cho tới khi nhập đúng mã.
 */
async function beginTwoFactor({ body, profile, auth, access }) {
  requirePasswordSession(auth);
  if (!needsTwoFactorSetup(access, profile)) fail(409, 'Tài khoản này không cần cài 2FA. Hãy đăng nhập lại.');
  if (!body.googleToken) fail(403, 'Hãy xác nhận bằng Google trước khi cài 2FA.');
  await proveSecondStep({ body, profile, access });
  await claimRole({ profile, access });
  const secret = generateTotpSecret();
  return { secret, setupToken: signAdminToken('setup', profile, SETUP_TTL_SEC, { secret }) };
}

async function finishTwoFactor({ body, profile, access }) {
  if (access.waiting || !holdsToken('setup', body.setupToken, profile)) {
    fail(403, 'Lượt cài 2FA đã hết hạn. Hãy đăng nhập lại.');
  }
  const { secret } = readAdminToken('setup', body.setupToken);
  if (!verifyTotpCode(secret, body.code)) fail(403, 'Mã 6 số không đúng hoặc đã hết hạn.');
  const saved = await query(
    `spytify_profiles?id=${eq(profile.id)}&or=(two_factor_enabled.is.false,two_factor_secret.is.null)`,
    {
      method: 'PATCH',
      prefer: 'return=representation',
      body: { two_factor_enabled: true, two_factor_secret: secret, updated_at: nowIso() },
    }
  );
  if (!saved[0]) fail(409, 'Tài khoản này vừa được bật 2FA ở nơi khác. Hãy đăng nhập lại.');
}

async function startSession({ req, body, profile, auth, access }) {
  requirePasswordSession(auth);
  if (needsTwoFactorSetup(access, profile)) {
    if (!body.setupToken) {
      fail(
        403,
        'Tài khoản mod phải cài 2FA trước khi vào. Hãy cập nhật Spytify Admin rồi đăng nhập lại.',
        'TWO_FACTOR_SETUP_REQUIRED'
      );
    }
    await finishTwoFactor({ body, profile, access });
  } else {
    await proveSecondStep({ body, profile, access });
    await claimRole({ profile, access });
  }
  const newDevice = await noteDevice({ req, body, profile, email: access.member?.email || profile.email });
  return { adminSession: signAdminToken('session', profile), role: access.role, newDevice };
}

/* ---------- Thiết bị và email ---------- */

const escapeHtml = (value) =>
  String(value ?? '').replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

async function sendMail(to, subject, lines, link) {
  const key = String(process.env.RESEND_API_KEY || '').trim();
  const recipients = [...new Set(to.filter(Boolean))];
  if (!key || !recipients.length) return false;
  const html = `<div style="font:15px/1.6 system-ui,sans-serif;max-width:520px;margin:auto;padding:24px;background:#121212;color:#f4f4f5;border-radius:16px">
<h2 style="margin:0 0 12px;color:#ff4163">${escapeHtml(subject)}</h2>
${lines.map((line) => `<p style="margin:0 0 8px">${escapeHtml(line)}</p>`).join('')}
${link ? `<p style="margin:20px 0 0"><a href="${escapeHtml(link.url)}" style="display:inline-block;padding:12px 20px;border-radius:99px;background:#ff4163;color:#000;font-weight:700;text-decoration:none">${escapeHtml(link.label)}</a></p>` : ''}</div>`;
  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        from: String(process.env.RESEND_FROM_EMAIL || '').trim() || DEFAULT_FROM,
        to: recipients,
        subject,
        text: [...lines, ...(link ? [`${link.label}: ${link.url}`] : [])].join('\n'),
        html,
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!res.ok) console.error('[admin-mail] Resend từ chối:', res.status);
    return res.ok;
  } catch (err) {
    console.error('[admin-mail] Không gọi được Resend:', err?.name);
    return false;
  }
}

/** Ghi thiết bị vừa vào. Máy lạ, hoặc máy không chịu khai danh tính, thì gửi email cảnh báo. */
async function noteDevice({ req, body, profile, email }) {
  const deviceId = /^[\w-]{16,64}$/.test(body.deviceId) ? body.deviceId : '';
  const name = text(body.deviceName, 80) || 'Không rõ thiết bị';
  const ip = getClientIp(req);
  const hash = crypto.createHash('sha256').update(deviceId || crypto.randomUUID()).digest('hex');
  const found = await serviceFetch(
    `spytify_admin_devices?select=device_hash&user_id=${eq(profile.id)}&device_hash=eq.${hash}&limit=1`
  );
  const isNew = !(found.ok && found.data?.[0]);
  await serviceFetch('spytify_admin_devices?on_conflict=user_id,device_hash', {
    method: 'POST',
    prefer: 'resolution=merge-duplicates',
    body: { user_id: profile.id, device_hash: hash, device_name: name, last_ip: ip, last_seen_at: nowIso() },
  });
  if (isNew) {
    const time = new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' });
    const country = text(req?.headers?.['cf-ipcountry'], 2);
    await sendMail(
      [email],
      'Có thiết bị mới vào Spytify Admin',
      [
        `Tài khoản ${profile.username || email} vừa vào Spytify Admin từ một thiết bị mới.`,
        `Thiết bị: ${name}`,
        `Địa chỉ mạng: ${ip}${country ? ` (${country})` : ''}`,
        `Thời gian: ${time} (giờ Việt Nam)`,
        'Nếu là bạn thì không cần làm gì. Nếu không phải, hãy đăng xuất tất cả rồi đổi mật khẩu Spytify.',
      ],
      // Token nằm sau dấu # nên không lọt vào nhật ký máy chủ.
      { label: 'Đăng xuất tất cả', url: `${SITE}/api/admin-config#${signAdminToken('logout', profile, LOGOUT_LINK_TTL_SEC)}` }
    );
  }
  return isNew;
}

/** Trang mở từ email. Phải bấm nút mới đăng xuất, vì hộp thư hay tự mở thử đường dẫn. */
export const LOGOUT_PAGE = `<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><meta name="robots" content="noindex"><title>Spytify Admin</title>
<body style="margin:0;min-height:100vh;display:grid;place-items:center;background:#000;color:#fff;font:16px/1.6 system-ui;text-align:center">
<main style="padding:24px;max-width:420px"><h1 style="font-size:24px">Đăng xuất tất cả thiết bị</h1>
<p id="t">Mọi phiên của tài khoản này sẽ kết thúc, cả trong app Spytify.</p>
<button id="b" style="padding:14px 24px;border:0;border-radius:99px;background:#ff4163;font:700 16px system-ui;cursor:pointer">Đăng xuất tất cả</button></main>
<script>
const token = location.hash.slice(1), t = document.getElementById('t'), b = document.getElementById('b');
history.replaceState(null, '', location.pathname);
b.onclick = async () => {
  b.disabled = true;
  try {
    const res = await fetch(location.pathname, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ action: 'logout_all_by_link', token }) });
    const data = await res.json();
    t.textContent = data.ok ? 'Đã đăng xuất tất cả. Hãy đổi mật khẩu Spytify ngay.' : data.error;
    if (data.ok) b.remove(); else b.disabled = false;
  } catch { t.textContent = 'Không kết nối được. Hãy thử lại.'; b.disabled = false; }
};
</script></body></html>`;

async function logoutEverywhere(profile) {
  const { googleSessionsRevoked } = await endSessions(profile);
  // Quên mọi thiết bị, để kẻ lạ đăng nhập lại vẫn bị báo.
  await serviceFetch(`spytify_admin_devices?user_id=${eq(profile.id)}`, { method: 'DELETE' });
  return { ...(googleSessionsRevoked === undefined ? {} : { googleSessionsRevoked }) };
}

export async function logoutByLink(token) {
  const payload = readAdminToken('logout', token);
  if (!payload) fail(400, 'Đường dẫn không đúng hoặc đã quá 7 ngày.');
  const [profile] = await query(
    `spytify_profiles?select=id,username,google_id,token_version&id=${eq(payload.sub)}&limit=1`
  );
  // Phiên bản đã đổi nghĩa là đã đăng xuất tất cả sau khi email này được gửi.
  if (!profile || payload.ver !== (Number(profile.token_version) || 1)) return {};
  const result = await logoutEverywhere(profile);
  await audit(profile, 'logout_all_admin_devices', 'user', profile.id, { note: 'Từ email cảnh báo' });
  return result;
}

/* ---------- Thành viên ---------- */

async function ownerProfiles({ ids, emails }) {
  const list = (values) => values.map((v) => encodeURIComponent(`"${v.replace(/[\\"]/g, '\\$&')}"`)).join(',');
  const rows = await Promise.all(
    [ids.length && `id=in.(${list(ids)})`, emails.length && `email=in.(${list(emails)})`]
      .filter(Boolean)
      .map((filter) => query(`spytify_profiles?select=id,username,email,two_factor_enabled&${filter}`))
  );
  return [...new Map(rows.flat().map((row) => [row.id, row])).values()];
}

async function listMembers({ profile, owners }) {
  const [roots, members] = await Promise.all([
    ownerProfiles(owners),
    query('spytify_admin_members?select=*&revoked_at=is.null&order=role.asc,granted_at.asc'),
  ]);
  const ids = [...roots.map((r) => r.id), ...members.map((m) => m.user_id)].filter(Boolean);
  const inIds = ids.map((id) => encodeURIComponent(`"${id}"`)).join(',');
  const [profiles, devices] = await Promise.all([
    query(`spytify_profiles?select=id,username,two_factor_enabled&id=in.(${inIds})`),
    query(
      `spytify_admin_devices?select=user_id,device_name,last_seen_at&user_id=in.(${inIds})&order=last_seen_at.desc&limit=1000`
    ),
  ]);
  const row = (id, email, role, extra) => {
    const account = profiles.find((p) => p.id === id);
    const last = devices.find((d) => d.user_id === id);
    return {
      email,
      role,
      username: account?.username || '',
      twoFactorEnabled: Boolean(account?.two_factor_enabled),
      lastLoginAt: last?.last_seen_at || null,
      lastDevice: last?.device_name || null,
      isSelf: id === profile.id,
      ...extra,
    };
  };
  return {
    members: [
      ...roots.map((r) => row(r.id, r.email || '', 'owner', { waiting: false })),
      ...members.map((m) => row(m.user_id, m.email, m.role, { waiting: !m.user_id, grantedAt: m.granted_at })),
    ],
  };
}

function memberEmail(body) {
  const email = text(body.email, 160).toLowerCase();
  if (!/^[^\s@,()"\\]+@[^\s@,()"\\]+\.[^\s@,()"\\]{2,}$/.test(email)) fail(400, 'Email không hợp lệ.');
  return email;
}

async function grantRole({ body, profile, access, owners }) {
  const email = memberEmail(body);
  if (!['admin', 'mod'].includes(body.role)) fail(400, 'Vai trò phải là admin hoặc mod.');
  if (isSameEmail(email, access.member?.email)) fail(400, 'Bạn không tự đổi quyền của mình được.');
  if ((await ownerProfiles(owners)).some((r) => isSameEmail(r.email, email)) || owners.emails.includes(email)) {
    fail(400, 'Đây là tài khoản gốc, đã có toàn quyền.');
  }
  const [before] = await query(`spytify_admin_members?select=*&email=${eq(email)}&limit=1`);
  const [saved] = await query('spytify_admin_members?on_conflict=email', {
    method: 'POST',
    prefer: 'resolution=merge-duplicates,return=representation',
    body: {
      email,
      role: body.role,
      // Cấp lại sau khi thu hồi thì phải xác nhận Google lại từ đầu.
      user_id: before && !before.revoked_at ? before.user_id : null,
      granted_by: profile.id,
      granted_at: nowIso(),
      revoked_at: null,
    },
  });
  const accounts = await query(`spytify_profiles?select=password_hash&email=${eq(email)}&limit=1`);
  const logged = await audit(profile, 'grant_admin_role', 'admin', email, {
    before: { role: before && !before.revoked_at ? before.role : null },
    after: { role: body.role },
  });
  return {
    email,
    role: saved?.role || body.role,
    hasAccount: Boolean(accounts[0]),
    hasPassword: Boolean(accounts[0]?.password_hash && accounts[0].password_hash !== 'GOOGLE_OAUTH'),
    ...logged,
  };
}

async function revokeRole({ body, profile, access }) {
  const email = memberEmail(body);
  if (isSameEmail(email, access.member?.email)) fail(400, 'Bạn không tự thu hồi quyền của mình được.');
  const [gone] = await query(`spytify_admin_members?email=${eq(email)}&revoked_at=is.null`, {
    method: 'PATCH',
    prefer: 'return=representation',
    body: { revoked_at: nowIso() },
  });
  if (!gone) fail(404, 'Email này không có trong danh sách thu hồi được.');
  if (gone.user_id) {
    await query(`spytify_admin_requests?requester_id=${eq(gone.user_id)}&status=eq.pending`, {
      method: 'PATCH',
      body: { status: 'cancelled', review_note: 'Người gửi đã bị thu hồi quyền', reviewed_at: nowIso() },
    });
  }
  const logged = await audit(profile, 'revoke_admin_role', 'admin', email, {
    before: { role: gone.role },
    after: { role: null },
  });
  return { email, ...logged };
}

/* ---------- Yêu cầu chờ duyệt ---------- */

async function currentConfig() {
  const [row] = await query('spytify_direct_messages?select=content&id=eq.remote_config_current&limit=1');
  try {
    return typeof row?.content === 'string' ? JSON.parse(row.content) : row?.content || null;
  } catch {
    return null;
  }
}

const currentBase = (action) =>
  action === 'publish_config'
    ? currentConfig()
    : action === 'update_ai_settings'
      ? loadAiSettings({ fresh: true })
      : null;

const sameBase = (action, a, b) => {
  if (action === 'publish_config') return (a?.updatedAt || null) === (b?.updatedAt || null);
  if (action !== 'update_ai_settings') return true;
  return Object.keys({ ...a, ...b }).every((key) => JSON.stringify(a?.[key]) === JSON.stringify(b?.[key]));
};

/** Bỏ khóa LiveKit khỏi mọi thứ trả ra ngoài. */
function publicPayload(payload) {
  const { apiKey, apiSecret, pool, ...rest } = payload || {};
  if (!pool || typeof pool !== 'object') return rest;
  const { apiKey: key, apiSecret: secret, ...visible } = pool;
  return { ...rest, pool: { ...visible, hasNewKey: Boolean(key || secret) } };
}

async function describeTarget(body) {
  if (typeof body.userId === 'string') {
    const [user] = await query(`spytify_profiles?select=username&id=${eq(body.userId.trim())}&limit=1`);
    return user ? `@${user.username}` : fail(404, 'Không tìm thấy tài khoản.');
  }
  return text(body.pool?.name || body.code || body.id || body.config?.version, 160) || null;
}

async function submitRequest({ action, body, profile, owners, validate }) {
  const { action: _action, ...payload } = body;
  const invalid = validate(action, payload);
  if (invalid) fail(400, invalid);
  const waiting = await query(
    `spytify_admin_requests?select=created_at&requester_id=${eq(profile.id)}&status=eq.pending&order=created_at.desc`
  );
  if (waiting.length >= MAX_PENDING_PER_MOD) fail(429, 'Bạn đang có quá nhiều yêu cầu chờ duyệt.');
  const [target, base] = await Promise.all([describeTarget(payload), currentBase(action)]);
  const [saved] = await query('spytify_admin_requests', {
    method: 'POST',
    prefer: 'return=representation',
    body: { requester_id: profile.id, requester_username: profile.username || null, action, target, payload, base },
  });
  // Gửi dồn nhiều yêu cầu thì chỉ một email, để không cạn hạn mức gửi thư.
  if (!(Date.now() - Date.parse(waiting[0]?.created_at) < REQUEST_MAIL_GAP_MS)) {
    const admins = await query('spytify_admin_members?select=email&role=eq.admin&revoked_at=is.null&user_id=not.is.null');
    const roots = await ownerProfiles(owners);
    await sendMail(
      [...roots, ...admins].map((r) => r.email),
      'Có yêu cầu chờ duyệt trong Spytify Admin',
      [
        `${profile.username || profile.id} vừa gửi một yêu cầu: ${ACTION_LABELS[action]}${target ? ` (${target})` : ''}.`,
        'Mở Spytify Admin, vào Thành viên & Duyệt để xem và quyết định. Chưa có gì thay đổi cho tới khi bạn duyệt.',
      ]
    );
  }
  return { pending: true, requestId: saved?.id };
}

const ACTION_LABELS = {
  publish_config: 'phát hành hoặc đổi cấu hình, thông báo',
  upsert_livekit_pool: 'thêm hoặc sửa node LiveKit',
  delete_livekit_pool: 'xóa node LiveKit',
  grant_premium: 'cấp Premium',
  revoke_premium: 'thu hồi Premium',
  reset_user_ai_quota: 'reset lượt AI',
  create_gift_code: 'tạo Giftcode',
  revoke_gift_code: 'thu hồi Giftcode',
  update_ai_settings: 'sửa cấu hình AI',
  update_theme_schedule: 'sửa lịch theme',
  force_logout_user: 'buộc đăng xuất',
  suspend_user: 'khóa tài khoản',
  unsuspend_user: 'mở khóa tài khoản',
};

async function listRequests({ profile, access }) {
  const rows = await query(
    'spytify_admin_requests?select=*' +
      (isManager(access) ? '' : `&requester_id=${eq(profile.id)}`) +
      '&order=created_at.desc&limit=100'
  );
  return { requests: rows.map((row) => ({ ...row, payload: publicPayload(row.payload) })) };
}

const requestId = (body) =>
  /^[0-9a-f-]{36}$/i.test(body.id) ? body.id : fail(400, 'Mã yêu cầu không hợp lệ.');

/** Đổi trạng thái chỉ khi yêu cầu còn ở `from`, nên hai người bấm cùng lúc không chạy hai lần. */
async function moveRequest(id, from, fields, filter = '') {
  const [row] = await query(`spytify_admin_requests?id=eq.${id}&status=eq.${from}${filter}`, {
    method: 'PATCH',
    prefer: 'return=representation',
    body: fields,
  });
  return row || fail(409, 'Yêu cầu này đã được xử lý rồi.');
}

async function cancelRequest({ body, profile }) {
  const row = await moveRequest(
    requestId(body),
    'pending',
    { status: 'cancelled', reviewed_at: nowIso() },
    `&requester_id=${eq(profile.id)}`
  );
  return { id: row.id };
}

async function reviewRequest({ body, profile, execute }) {
  const id = requestId(body);
  if (typeof body.approve !== 'boolean') fail(400, 'Thiếu quyết định duyệt hay từ chối.');
  const review = {
    reviewer_id: profile.id,
    reviewer_username: profile.username || null,
    review_note: text(body.note, 500) || null,
    reviewed_at: nowIso(),
  };
  const log = (row, action) =>
    audit(profile, action, 'request', id, {
      after: { action: row.action, target: row.target, requester: row.requester_username || row.requester_id },
      note: body.note,
    });
  if (!body.approve) {
    const row = await moveRequest(id, 'pending', { status: 'rejected', ...review });
    await moveRequest(id, 'rejected', { payload: publicPayload(row.payload) });
    return { id, status: 'rejected', ...(await log(row, 'reject_admin_request')) };
  }

  const [asked] = await query(`spytify_admin_requests?select=*&id=eq.${id}&limit=1`);
  if (!asked) fail(404, 'Không tìm thấy yêu cầu.');
  if (!(await isAdminMember(asked.requester_id))) fail(409, 'Người gửi không còn quyền trong Admin.');
  if (!sameBase(asked.action, asked.base, await currentBase(asked.action))) {
    fail(409, 'Cấu hình đã đổi sau khi yêu cầu này được gửi. Hãy từ chối và nhờ người gửi làm lại trên bản mới.');
  }
  const row = await moveRequest(id, 'pending', { status: 'running', ...review });
  let outcome;
  try {
    outcome = await execute(row.action, { ...row.payload, action: row.action });
  } catch (err) {
    outcome = { status: 502, payload: { ok: false, error: err?.message || 'Không thực hiện được.' } };
  }
  const { ok, ...result } = outcome.payload;
  const status = outcome.status === 200 && ok ? 'approved' : 'failed';
  await moveRequest(id, 'running', { status, result, payload: publicPayload(row.payload) });
  const logged = await log(row, 'approve_admin_request');
  if (status === 'failed') fail(outcome.status >= 400 ? outcome.status : 502, `Đã duyệt nhưng chưa làm được: ${result.error}`);
  return { id, status, action: row.action, result, ...logged };
}

const MANAGE_ACTIONS = {
  list_admin_members: listMembers,
  grant_admin_role: grantRole,
  revoke_admin_role: revokeRole,
  review_admin_request: reviewRequest,
};
const OPEN_ACTIONS = {
  list_admin_requests: listRequests,
  cancel_admin_request: cancelRequest,
  logout_all_admin_devices: async ({ profile }) => {
    const result = await logoutEverywhere(profile);
    return { ...result, ...(await audit(profile, 'logout_all_admin_devices', 'user', profile.id)) };
  },
  confirm_admin_action: async (context) => {
    await proveSecondStep(context);
    return { confirmToken: signAdminToken('confirm', context.profile, CONFIRM_TTL_SEC), expiresInSec: CONFIRM_TTL_SEC };
  },
};

/** Thao tác có kiểm tra Google hoặc mã 6 số, cần giới hạn số lần thử. */
export const PROOF_ACTIONS = new Set([
  'start_admin_session',
  'begin_admin_two_factor',
  'confirm_admin_action',
]);

/**
 * Cổng duy nhất vào các thao tác quản trị. Trả về payload đã xử lý xong, hoặc null
 * khi người gọi được phép chạy thẳng `action`.
 */
export async function gateAdminAction(context) {
  const { req, action, body, profile, access } = context;
  if (action === 'start_admin_session') return startSession(context);
  if (action === 'begin_admin_two_factor') return beginTwoFactor(context);
  if (access.waiting || !holdsToken('session', req.headers?.[ADMIN_SESSION_HEADER], profile)) {
    fail(403, 'Phiên quản trị đã hết hạn. Hãy đăng nhập lại.', 'ADMIN_SESSION_REQUIRED');
  }
  // Phiên cấp từ trước, hoặc mod vừa tắt 2FA: không cho dùng tiếp.
  if (needsTwoFactorSetup(access, profile)) {
    fail(403, 'Tài khoản mod phải bật 2FA. Hãy đăng nhập lại để cài.', 'ADMIN_SESSION_REQUIRED');
  }
  if (!isManager(access) && !MOD_ACTIONS.has(action)) {
    if (REQUEST_ACTIONS.has(action)) return submitRequest(context);
    fail(403, 'Chỉ tài khoản admin làm được việc này.', 'ADMIN_ONLY');
  }
  const needsConfirm = CONFIRM_ACTIONS.has(action) || (action === 'review_admin_request' && body.approve === true);
  if (needsConfirm && !holdsToken('confirm', req.headers?.[ADMIN_CONFIRM_HEADER], profile)) {
    fail(403, 'Hãy xác nhận lại danh tính để tiếp tục.', 'CONFIRM_REQUIRED');
  }
  const run = Object.hasOwn(OPEN_ACTIONS, action)
    ? OPEN_ACTIONS[action]
    : Object.hasOwn(MANAGE_ACTIONS, action)
      ? MANAGE_ACTIONS[action]
      : null;
  return run ? run(context) : null;
}
