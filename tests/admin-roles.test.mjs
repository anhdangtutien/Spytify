// Chạy: node --test tests/admin-roles.test.mjs
// Cơ sở dữ liệu là giả, không chạm máy chủ thật.
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { beforeEach, test } from 'node:test';
import { resetRateLimiterForTests, signSpytifySessionToken } from '../website/api/_security.js';
import {
  ADMIN_CONFIRM_HEADER,
  ADMIN_SESSION_HEADER,
  signAdminToken,
} from '../website/api/_admin-access.js';
import adminConfig from '../website/api/admin-config.js';
import account from '../website/api/account.js';

process.env.SUPABASE_URL = 'https://db.test';
process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-only';
process.env.SPYTIFY_SESSION_SECRET = 'test-only-session-secret';

const OWNER = 'usr_ea9b7b2f6f64c38be1';
const ADMIN2 = 'usr_admin2_000000000001';
const MOD = 'usr_mod_000000000000001';
const CLAIMED = 'usr_claimed_00000000001';
const USER = 'usr_user_00000000000001';
const MOD_SECRET = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';
const REQ_ID = '11111111-1111-4111-8111-111111111111';

let profiles;
let members;
let requests;
let devices;
let auditLogs;
let pools;
let remoteConfig;
let googleUsers;

function makeGoogleJwt(payload) {
  const b64 = (obj) => Buffer.from(JSON.stringify(obj)).toString('base64url');
  return `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(payload)}.sig`;
}

function parseFilter(target) {
  const query = target.split('?')[1] || '';
  const params = new URLSearchParams(query);
  return params;
}

globalThis.fetch = async (url, options = {}) => {
  const target = decodeURIComponent(String(url));
  const method = options.method || 'GET';
  const body = options.body ? JSON.parse(options.body) : null;
  let data = [];

  if (target.includes('/auth/v1/user')) {
    const authHeader = String(options.headers?.Authorization || options.headers?.authorization || '');
    const token = authHeader.replace(/^Bearer\s+/i, '');
    const user = googleUsers[token];
    if (!user) {
      return { ok: false, status: 401, json: async () => ({ error: 'invalid' }), text: async () => '{"error":"invalid"}' };
    }
    return { ok: true, status: 200, json: async () => user, text: async () => JSON.stringify(user) };
  }

  const params = parseFilter(target);

  if (target.includes('spytify_profiles')) {
    if (method === 'GET') {
      const idEq = params.get('id')?.replace(/^eq\./, '');
      const googleEq = params.get('google_id')?.replace(/^eq\./, '');
      const emailEq = params.get('email')?.replace(/^eq\./, '');
      data = Object.values(profiles).filter((p) => {
        if (idEq && p.id !== idEq) return false;
        if (googleEq && p.google_id !== googleEq) return false;
        if (emailEq && String(p.email || '').toLowerCase() !== emailEq.toLowerCase()) return false;
        return true;
      });
    } else if (method === 'PATCH') {
      const idEq = params.get('id')?.replace(/^eq\./, '');
      if (idEq && profiles[idEq]) {
        profiles[idEq] = { ...profiles[idEq], ...body };
        data = [profiles[idEq]];
      }
    }
  } else if (target.includes('spytify_admin_members')) {
    const emailEq = params.get('email')?.startsWith('eq.') ? params.get('email').slice(3) : null;
    const userIdEq = params.get('user_id')?.startsWith('eq.') ? params.get('user_id').slice(3) : null;
    const userIdIsNull = params.get('user_id') === 'is.null';
    const revokedIsNull = params.get('revoked_at') === 'is.null';
    if (method === 'GET') {
      data = members.filter((m) => {
        if (revokedIsNull && m.revoked_at !== null) return false;
        if (emailEq && m.email !== emailEq) return false;
        if (userIdEq && m.user_id !== userIdEq) return false;
        if (userIdIsNull && m.user_id !== null) return false;
        return true;
      });
    } else if (method === 'POST') {
      const idx = members.findIndex((m) => m.email === body.email);
      if (idx >= 0) members[idx] = { ...members[idx], ...body };
      else members.push({ ...body });
      data = [members.find((m) => m.email === body.email)];
    } else if (method === 'PATCH') {
      const matched = members.filter((m) => {
        if (revokedIsNull && m.revoked_at !== null) return false;
        if (emailEq && m.email !== emailEq) return false;
        if (userIdIsNull && m.user_id !== null) return false;
        return true;
      });
      for (const m of matched) Object.assign(m, body);
      data = matched;
    }
  } else if (target.includes('spytify_admin_requests')) {
    const idEq = params.get('id')?.replace(/^eq\./, '');
    const statusEq = params.get('status')?.replace(/^eq\./, '');
    const reqEq = params.get('requester_id')?.replace(/^eq\./, '');
    if (method === 'GET') {
      data = requests.filter((r) => {
        if (idEq && r.id !== idEq) return false;
        if (statusEq && r.status !== statusEq) return false;
        if (reqEq && r.requester_id !== reqEq) return false;
        return true;
      });
    } else if (method === 'POST') {
      const row = {
        id: REQ_ID,
        status: 'pending',
        created_at: new Date().toISOString(),
        ...body,
      };
      requests.push(row);
      data = [row];
    } else if (method === 'PATCH') {
      const matched = requests.filter((r) => {
        if (idEq && r.id !== idEq) return false;
        if (statusEq && r.status !== statusEq) return false;
        if (reqEq && r.requester_id !== reqEq) return false;
        return true;
      });
      for (const r of matched) Object.assign(r, body);
      data = matched;
    }
  } else if (target.includes('spytify_admin_devices')) {
    if (method === 'POST') devices.push(body);
    else if (method === 'DELETE') {
      const idEq = params.get('user_id')?.replace(/^eq\./, '');
      devices = devices.filter((d) => d.user_id !== idEq);
    }
    data = devices;
  } else if (target.includes('spytify_admin_audit_logs')) {
    if (method === 'POST') auditLogs.push(body);
    data = auditLogs;
  } else if (target.includes('spytify_livekit_pools')) {
    if (method === 'POST') {
      pools.push(body);
      data = [body];
    } else {
      data = pools;
    }
  } else if (target.includes('spytify_direct_messages')) {
    if (method === 'GET') {
      data = [{ id: 'remote_config_current', content: JSON.stringify(remoteConfig) }];
    } else {
      remoteConfig = JSON.parse(body.content);
      data = [{ id: 'remote_config_current' }];
    }
  }

  return {
    ok: true,
    status: 200,
    headers: new Headers({ 'content-range': `0-0/${data.length}` }),
    json: async () => data,
    text: async () => JSON.stringify(data),
  };
};

beforeEach(() => {
  resetRateLimiterForTests();
  profiles = {
    [OWNER]: { id: OWNER, username: 'owner', email: 'lenguyenminhtriet2077@gmail.com', google_id: 'g_owner', token_version: 1, two_factor_enabled: false, two_factor_secret: null },
    [ADMIN2]: { id: ADMIN2, username: 'admin2', email: 'scoutinghawk2077@gmail.com', google_id: 'g_admin2', token_version: 1, two_factor_enabled: false, two_factor_secret: null },
    [MOD]: { id: MOD, username: 'mod1', email: 'mod@example.com', google_id: 'g_mod', token_version: 1, two_factor_enabled: true, two_factor_secret: MOD_SECRET },
    [CLAIMED]: { id: CLAIMED, username: 'attacker', email: 'waiting-admin@example.com', google_id: null, token_version: 1, two_factor_enabled: false, two_factor_secret: null },
    [USER]: { id: USER, username: 'user1', email: 'user@example.com', token_version: 1, plan_tier: 'free' },
  };
  members = [
    { email: 'scoutinghawk2077@gmail.com', role: 'admin', user_id: ADMIN2, granted_by: 'system', granted_at: new Date().toISOString(), revoked_at: null },
    { email: 'mod@example.com', role: 'mod', user_id: MOD, granted_by: OWNER, granted_at: new Date().toISOString(), revoked_at: null },
    { email: 'waiting-admin@example.com', role: 'admin', user_id: null, granted_by: OWNER, granted_at: new Date().toISOString(), revoked_at: null },
  ];
  requests = [];
  devices = [];
  auditLogs = [];
  pools = [];
  remoteConfig = { version: '2.0.9', updatedAt: '2026-12-30T00:00:00.000Z' };
  googleUsers = {};
});

async function callApi(handler, body, { userId, adminSession = false, adminConfirm = false, method = 'POST' } = {}) {
  const res = {
    statusCode: 200,
    headers: {},
    setHeader(k, v) {
      this.headers[k.toLowerCase()] = v;
    },
    end(text) {
      this.raw = text;
      try {
        this.body = JSON.parse(text);
      } catch {
        this.body = text;
      }
    },
  };
  const headers = {};
  if (userId) {
    const token = signSpytifySessionToken({ userId, secret: process.env.SPYTIFY_SESSION_SECRET });
    headers.authorization = `Bearer ${token}`;
  }
  if (adminSession && userId) {
    headers[ADMIN_SESSION_HEADER] = signAdminToken('session', profiles[userId]);
  }
  if (adminConfirm && userId) {
    headers[ADMIN_CONFIRM_HEADER] = signAdminToken('confirm', profiles[userId]);
  }
  await handler({ method, url: '/', query: {}, body, headers, socket: { remoteAddress: '192.0.2.1' } }, res);
  return res;
}

test('chỉ có mật khẩu không gọi được API quản trị; cần phiên bước hai', async () => {
  const res = await callApi(adminConfig, { action: 'stats' }, { userId: OWNER, adminSession: false });
  assert.equal(res.statusCode, 403);
  assert.equal(res.body.code, 'ADMIN_SESSION_REQUIRED');
});

test('mod gửi yêu cầu cho thao tác nhạy cảm và khóa LiveKit không bị lộ trong danh sách yêu cầu', async () => {
  // Mod bị chặn đọc nhật ký
  const blocked = await callApi(adminConfig, { action: 'list_audit_logs' }, { userId: MOD, adminSession: true });
  assert.equal(blocked.statusCode, 403);
  assert.equal(blocked.body.code, 'ADMIN_ONLY');

  // Mod thêm node LiveKit -> tạo yêu cầu pending thay vì ghi thẳng
  const submitted = await callApi(
    adminConfig,
    {
      action: 'upsert_livekit_pool',
      pool: { name: 'SG Node', url: 'wss://sg.livekit.example.com', apiKey: 'APIKEY_SECRET_1', apiSecret: 'SUPER_SECRET_2' },
    },
    { userId: MOD, adminSession: true }
  );
  assert.equal(submitted.statusCode, 200);
  assert.equal(submitted.body.pending, true);
  assert.equal(pools.length, 0);

  // Danh sách yêu cầu không được lộ apiKey / apiSecret
  const list = await callApi(adminConfig, { action: 'list_admin_requests' }, { userId: OWNER, adminSession: true });
  assert.equal(list.statusCode, 200);
  const raw = JSON.stringify(list.body);
  assert.ok(!raw.includes('APIKEY_SECRET_1'));
  assert.ok(!raw.includes('SUPER_SECRET_2'));
  assert.equal(list.body.requests[0].payload.pool.hasNewKey, true);
});

test('hai người duyệt cùng lúc chỉ chạy một lần', async () => {
  await callApi(
    adminConfig,
    {
      action: 'upsert_livekit_pool',
      pool: { name: 'JP Node', url: 'wss://jp.livekit.example.com', apiKey: 'k1', apiSecret: 's1' },
    },
    { userId: MOD, adminSession: true }
  );
  const [r1, r2] = await Promise.all([
    callApi(adminConfig, { action: 'review_admin_request', id: REQ_ID, approve: true }, { userId: OWNER, adminSession: true, adminConfirm: true }),
    callApi(adminConfig, { action: 'review_admin_request', id: REQ_ID, approve: true }, { userId: ADMIN2, adminSession: true, adminConfirm: true }),
  ]);
  const statuses = [r1.statusCode, r2.statusCode].sort();
  assert.deepEqual(statuses, [200, 409]);
  assert.equal(pools.length, 1);
});

test('thu hồi quyền có hiệu lực ngay và không gỡ được tài khoản gốc', async () => {
  // Không gỡ được owner
  const grantOwner = await callApi(
    adminConfig,
    { action: 'grant_admin_role', email: 'lenguyenminhtriet2077@gmail.com', role: 'mod' },
    { userId: ADMIN2, adminSession: true, adminConfirm: true }
  );
  assert.equal(grantOwner.statusCode, 400);

  // Thu hồi mod -> yêu cầu pending bị hủy và gọi tiếp bị từ chối ngay
  await callApi(
    adminConfig,
    { action: 'grant_premium', userId: USER, mode: 'days', days: 7 },
    { userId: MOD, adminSession: true }
  );
  const revoked = await callApi(
    adminConfig,
    { action: 'revoke_admin_role', email: 'mod@example.com' },
    { userId: OWNER, adminSession: true, adminConfirm: true }
  );
  assert.equal(revoked.statusCode, 200);
  assert.equal(requests[0].status, 'cancelled');

  const after = await callApi(adminConfig, { action: 'stats' }, { userId: MOD, adminSession: true });
  assert.equal(after.statusCode, 403);
});

test('email tự khai chưa xác nhận Google không dùng được quyền; Google của người khác bị từ chối', async () => {
  const verify = await callApi(adminConfig, { action: 'verify_admin' }, { userId: CLAIMED });
  assert.equal(verify.statusCode, 200);
  assert.equal(verify.body.admin.waiting, true);
  assert.equal(verify.body.adminSession, true);

  // Dùng token phiên giả chưa qua Google vẫn bị chặn
  const blocked = await callApi(adminConfig, { action: 'stats' }, { userId: CLAIMED, adminSession: true });
  assert.equal(blocked.statusCode, 403);
  assert.equal(blocked.body.code, 'ADMIN_SESSION_REQUIRED');

  // Google của người khác bị từ chối
  const wrongJwt = makeGoogleJwt({ iat: Math.floor(Date.now() / 1000) });
  googleUsers[wrongJwt] = { id: 'g_other', email: 'other@example.com', email_confirmed_at: new Date().toISOString() };
  const wrong = await callApi(
    adminConfig,
    { action: 'start_admin_session', googleToken: wrongJwt, deviceId: 'dev_1234567890123456', deviceName: 'Test PC' },
    { userId: CLAIMED }
  );
  assert.equal(wrong.statusCode, 403);
});

test('tài khoản admin chưa bật 2FA không được tự gắn 2FA bằng phiên mật khẩu', async () => {
  const res = await callApi(
    account,
    { action: 'set_two_factor', userId: OWNER, enabled: true, secret: 'JBSWY3DPEHPK3PXP', code: '000000' },
    { userId: OWNER }
  );
  assert.equal(res.statusCode, 403);
});

function totp(secret) {
  const bits = [...secret].map((c) => 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(c).toString(2).padStart(5, '0')).join('');
  const key = Buffer.from(bits.match(/.{8}/g).map((b) => parseInt(b, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30_000)));
  const hmac = crypto.createHmac('sha1', key).update(counter).digest();
  return String((hmac.readUInt32BE(hmac.at(-1) & 15) & 0x7fffffff) % 1_000_000).padStart(6, '0');
}

function googleLogin(id, email) {
  const jwt = makeGoogleJwt({ iat: Math.floor(Date.now() / 1000), sub: id });
  googleUsers[jwt] = { id, email, email_confirmed_at: new Date().toISOString() };
  return jwt;
}

const device = { deviceId: 'dev_1234567890123456', deviceName: 'Test PC' };
const withoutTwoFactor = (id) => Object.assign(profiles[id], { two_factor_enabled: false, two_factor_secret: null });

test('tài khoản gốc, admin và mod chưa bật 2FA vẫn vào được bằng Google', async () => {
  for (const [id, google, email] of [
    [OWNER, 'g_owner', 'lenguyenminhtriet2077@gmail.com'],
    [ADMIN2, 'g_admin2', 'scoutinghawk2077@gmail.com'],
    [MOD, 'g_mod', 'mod@example.com'],
  ]) {
    withoutTwoFactor(id);
    const verify = await callApi(adminConfig, { action: 'verify_admin' }, { userId: id });
    assert.equal(verify.body.admin.twoFactorEnabled, false);
    const started = await callApi(
      adminConfig,
      { action: 'start_admin_session', googleToken: googleLogin(google, email), ...device },
      { userId: id }
    );
    assert.equal(started.statusCode, 200);
    assert.equal((await callApi(adminConfig, { action: 'stats' }, { userId: id, adminSession: true })).statusCode, 200);
  }
});

test('mod đã có 2FA: lần đầu phải xác nhận Google đúng email, sau đó mới dùng được mã của mình', async () => {
  const member = members.find((m) => m.role === 'mod');
  member.user_id = null;
  const call = (body) => callApi(adminConfig, { action: 'start_admin_session', ...device, ...body }, { userId: MOD });

  assert.equal((await call({ code: totp(MOD_SECRET) })).statusCode, 403);
  assert.equal(member.user_id, null);
  assert.equal((await call({ googleToken: googleLogin('g_mod', 'mod@example.com') })).statusCode, 200);
  assert.equal(member.user_id, MOD);
  assert.equal((await call({ code: totp(MOD_SECRET) })).statusCode, 200);
});

async function withAdminToken(body, token) {
  const res = { statusCode: 200, setHeader() {}, end(raw) { this.body = JSON.parse(raw); } };
  const headers = { authorization: `Bearer ${token}`, [ADMIN_SESSION_HEADER]: token };
  await adminConfig({ method: 'POST', url: '/', query: {}, body, headers, socket: { remoteAddress: '192.0.2.1' } }, res);
  return res;
}

test('đăng nhập thẳng bằng Google: không cần mật khẩu hay mã, kể cả khi tài khoản đang bật 2FA', async () => {
  Object.assign(profiles[OWNER], { two_factor_enabled: true, two_factor_secret: MOD_SECRET });
  const member = members.find((m) => m.role === 'mod');
  member.user_id = null;
  for (const [id, google, email, role] of [
    [OWNER, 'g_owner', 'lenguyenminhtriet2077@gmail.com', 'owner'],
    [MOD, 'g_mod', 'mod@example.com', 'mod'],
  ]) {
    const login = await callApi(adminConfig, { action: 'login_with_google', googleToken: googleLogin(google, email), ...device });
    assert.equal(login.statusCode, 200);
    assert.equal(login.body.admin.id, id);
    assert.equal(login.body.role, role);
    assert.ok(!JSON.stringify(login.body).includes(MOD_SECRET));
    const token = login.body.adminSession;
    assert.equal((await withAdminToken({ action: 'stats' }, token)).statusCode, 200);
    // Phiên quản trị không dùng được cho API tài khoản của app nghe nhạc.
    const res = { statusCode: 200, setHeader() {}, end() {} };
    await account({ method: 'POST', url: '/', query: {}, body: { action: 'get_security_status' }, headers: { authorization: `Bearer ${token}` }, socket: { remoteAddress: '192.0.2.1' } }, res);
    assert.equal(res.statusCode, 401);
    // Đăng xuất tất cả thì phiên hết hiệu lực.
    profiles[id].token_version = 2;
    assert.equal((await withAdminToken({ action: 'stats' }, token)).body.code, 'ADMIN_SESSION_REQUIRED');
  }
  assert.equal(member.user_id, MOD);
});

test('đăng nhập Google bị từ chối khi không có quyền, sai người, hết hạn hoặc email chưa xác minh', async () => {
  const login = (googleToken, extra) => callApi(adminConfig, { action: 'login_with_google', googleToken, ...device, ...extra });
  assert.equal((await login('')).statusCode, 403);
  assert.equal((await login(googleLogin('g_user', 'user@example.com'))).statusCode, 403);
  assert.equal((await login(googleLogin('g_mod', 'mod@example.com'), { userId: OWNER })).statusCode, 403);
  const old = makeGoogleJwt({ iat: Math.floor(Date.now() / 1000) - 3600, sub: 'g_mod' });
  googleUsers[old] = { id: 'g_mod', email: 'mod@example.com', email_confirmed_at: new Date().toISOString() };
  assert.equal((await login(old)).statusCode, 403);
  const unverified = makeGoogleJwt({ iat: Math.floor(Date.now() / 1000), sub: 'x' });
  googleUsers[unverified] = { id: 'g_x', email: 'mod@example.com' };
  assert.equal((await login(unverified)).statusCode, 403);
  // Mật khẩu một mình, hoặc phiên Spytify, không thành phiên quản trị.
  profiles[MOD].suspended_until = new Date(Date.now() + 1e6).toISOString();
  assert.equal((await login(googleLogin('g_mod', 'mod@example.com'))).statusCode, 403);
});

test('đăng nhập Google không gắn quyền vào tài khoản người khác đăng ký trước bằng email được cấp', async () => {
  const email = profiles[CLAIMED].email;
  const member = members.find((m) => m.email === email);
  const google = () => googleLogin('g_real', email);
  const login = () => callApi(adminConfig, { action: 'login_with_google', googleToken: google(), ...device });
  assert.equal((await login()).statusCode, 401);
  assert.equal(member.user_id, null);
  // Có cả mật khẩu của tài khoản lẫn Google của email thì mới gắn quyền; sau đó Google vào thẳng được.
  const start = { action: 'start_admin_session', googleToken: google(), ...device };
  assert.equal((await callApi(adminConfig, start, { userId: CLAIMED })).statusCode, 200);
  assert.equal(member.user_id, CLAIMED);
  assert.equal((await login()).statusCode, 200);
});
