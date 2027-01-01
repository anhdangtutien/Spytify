// Chạy: node --test tests/*.test.mjs
// Cơ sở dữ liệu là giả: mọi lệnh fetch đều bị thay, không chạm máy chủ thật.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { hashPasswordPbkdf2, resetRateLimiterForTests, signSpytifySessionToken } from '../website/api/_security.js';
import {
  DAY_MS,
  aiUsageDay,
  computePremiumGrant,
  mergeAiSettings,
  resetEntitlementsCacheForTests,
  resolveEntitlements,
} from '../website/api/_entitlements.js';
import { giftCodeStatus, ticketRow } from '../website/api/_admin-actions.js';
import { ADMIN_SESSION_HEADER, signAdminToken } from '../website/api/_admin-access.js';
import account from '../website/api/account.js';
import adminConfig from '../website/api/admin-config.js';
import ai, { setAiService } from '../website/api/ai.js';
import authSession from '../website/api/auth-session.js';
import livekitToken from '../website/api/livekit-token.js';

process.env.SUPABASE_URL = 'https://db.test';
process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-only';
process.env.SPYTIFY_SESSION_SECRET = 'test-only-session-secret';
process.env.LIVEKIT_URL = 'wss://sfu.test';
process.env.LIVEKIT_API_KEY = 'key';
process.env.LIVEKIT_API_SECRET = 'secret';

const ADMIN = 'usr_ea9b7b2f6f64c38be1';
const AN = `usr_${'a'.repeat(18)}`;
const NOW = Date.now();
const later = (days) => new Date(NOW + days * DAY_MS).toISOString();
const PREMIUM = { id: AN, username: 'an', plan_tier: 'premium', premium_expires_at: later(10), token_version: 1 };
const CHAT = { action: 'chat', messages: [{ role: 'user', content: 'nhạc mưa' }] };

let profile;
let used;
let servers;
let registry;
let brokenStatus;
let calls;
let broken;

globalThis.fetch = async (url, options = {}) => {
  const target = decodeURIComponent(String(url));
  const body = options.body && JSON.parse(options.body);
  const method = options.method || 'GET';
  calls.push({ method, target, body });
  let data = [];
  if (target.includes('rpc/spytify_ai_consume')) {
    const step = Number(body.p_amount) || 1;
    data = used < body.p_limit ? (used += step) : -1;
  } else if (target.includes('rpc/spytify_ai_refund')) {
    used = Math.max(0, used - (Number(body.p_amount) || 1));
  } else if (target.includes('rpc/spytify_server_counts')) data = servers;
  else if (target.includes('srv_reg_')) {
    if (method === 'PATCH') registry = registry.map((row) => ({ ...row, ...body }));
    data = registry;
  }
  else if (target.includes('spytify_ai_usage_daily')) data = [{ user_id: AN, used }];
  else if (target.includes('spytify_profiles')) {
    if (target.includes(`eq.${ADMIN}`)) data = [{ id: ADMIN, username: 'admin' }];
    else {
      if (method === 'PATCH') profile = { ...profile, ...body };
      data = profile ? [profile] : [];
    }
  }
  const ok = !(broken && target.includes(broken));
  return { ok, status: ok ? 200 : brokenStatus, json: async () => data, text: async () => JSON.stringify(data) };
};

beforeEach(() => {
  resetRateLimiterForTests();
  resetEntitlementsCacheForTests();
  profile = { ...PREMIUM };
  used = 0;
  servers = [];
  registry = [];
  brokenStatus = 400;
  calls = [];
  broken = null;
  setAiService({ fetch: async () => Response.json({ ok: true, reply: 'Có ngay' }) });
});

async function call(handler, body, userId) {
  const res = {
    setHeader() {},
    end(text) {
      this.body = JSON.parse(text);
    },
  };
  const token = userId && signSpytifySessionToken({ userId, secret: process.env.SPYTIFY_SESSION_SECRET });
  const headers = token ? { authorization: `Bearer ${token}` } : {};
  if (handler === adminConfig && userId === ADMIN) {
    headers[ADMIN_SESSION_HEADER] = signAdminToken('session', { id: ADMIN, token_version: 1 });
  }
  await handler({ method: 'POST', url: '/', query: {}, body, headers, socket: { remoteAddress: '192.0.2.1' } }, res);
  return res;
}

test('Free chia sẻ tới 720p 60 hình và có 5.000 token AI/ngày', () => {
  for (const free of [null, {}, { plan_tier: 'free', premium_lifetime: true, premium_expires_at: later(9) }]) {
    const rights = resolveEntitlements(free);
    assert.equal(rights.tier, 'free');
    assert.equal(rights.aiDailyLimit, 5000);
    assert.equal(rights.maxScreenShareResolution, '720p');
    assert.equal(rights.maxScreenShareFps, 60);
    assert.deepEqual(rights.allowedScreenSharePresets, ['720p30', '720p60']);
  }
});

test('Premium còn hạn hoặc vĩnh viễn có 60.000 token và 1080p 60 hình', () => {
  for (const row of [PREMIUM, { plan_tier: 'premium', premium_lifetime: true, premium_expires_at: null }]) {
    const rights = resolveEntitlements(row);
    assert.ok(rights.isPremium);
    assert.equal(rights.aiDailyLimit, 60000);
    assert.equal(rights.maxScreenShareResolution, '1080p');
    assert.ok(rights.allowedScreenSharePresets.includes('1080p60'));
  }
});

test('hết hạn thì về Free (5.000 token) và mất luôn mức AI riêng', () => {
  for (const premium_expires_at of [later(-1), null]) {
    const rights = resolveEntitlements({ ...PREMIUM, premium_expires_at, ai_daily_limit_override: 100000 });
    assert.equal(rights.tier, 'free');
    assert.equal(rights.aiDailyLimit, 5000);
    assert.equal(rights.maxScreenShareResolution, '720p');
  }
  assert.equal(resolveEntitlements({ ...PREMIUM, ai_daily_limit_override: 100000 }).aiDailyLimit, 100000);
});

test('gia hạn cộng dồn không mất ngày còn lại', () => {
  const days = (row, extra) => {
    const grant = computePremiumGrant(row, { mode: 'days', days: 30, extendFromCurrent: true, ...extra }, NOW);
    return (Date.parse(grant.premium_expires_at) - NOW) / DAY_MS;
  };
  assert.equal(days(PREMIUM), 40);
  assert.equal(days(PREMIUM, { extendFromCurrent: false }), 30);
  assert.equal(days({ ...PREMIUM, premium_expires_at: later(-5) }), 30);
  assert.equal(days({ ...PREMIUM, suspended_until: later(1) }), 40);
  const lifetime = { plan_tier: 'premium', premium_lifetime: true };
  assert.ok(computePremiumGrant(lifetime, { mode: 'days', days: 7, extendFromCurrent: true }).error);
  for (const bad of [{}, { mode: 'days', days: 0 }, { mode: 'days', days: '7' }, { mode: 'until', untilIso: later(-1) }]) {
    assert.ok(computePremiumGrant(PREMIUM, bad).error);
  }
});

test('lượt AI làm mới lúc 0 giờ Việt Nam', () => {
  assert.deepEqual(aiUsageDay(Date.parse('2026-12-30T16:59:59Z')), {
    day: '2026-12-30',
    resetsAt: '2026-12-30T17:00:00.000Z',
  });
  assert.equal(aiUsageDay(Date.parse('2026-12-30T17:00:00Z')).day, '2026-12-31');
});

test('Premium trừ theo token thực tế, AI hỏng thì không trừ token', async () => {
  used = 59000;
  setAiService({ fetch: async () => Response.json({ ok: false }, { status: 503 }) });
  assert.equal((await call(ai, CHAT, AN)).statusCode, 503);
  assert.equal(used, 59000);
  setAiService({
    fetch: async () => Response.json({ ok: true, reply: 'Có ngay', usage: { total_tokens: 1000 } }),
  });
  const okRes = await call(ai, CHAT, AN);
  assert.equal(okRes.body.tokensUsed, 1000);
  assert.equal(okRes.body.remainingToday, 0);
  const over = await call(ai, CHAT, AN);
  assert.equal(over.statusCode, 429);
  assert.equal(over.body.code, 'DAILY_LIMIT');
  const status = (await call(ai, { action: 'status' }, AN)).body;
  assert.deepEqual([status.enabled, status.dailyLimit, status.usedToday, status.remainingToday], [true, 60000, 60000, 0]);
});

test('trừ đúng số token mô hình báo, dù cao hay thấp hơn phần giữ chỗ', async () => {
  for (const total_tokens of [300, 9000]) {
    used = 100;
    setAiService({ fetch: async () => Response.json({ ok: true, reply: 'Có ngay', usage: { total_tokens } }) });
    const { body } = await call(ai, CHAT, AN);
    assert.equal(used, 100 + total_tokens);
    assert.deepEqual([body.tokensUsed, body.usedToday, body.tokensEstimated], [total_tokens, used, false]);
    assert.equal(body.usage, undefined);
  }
});

test('tin cuối vượt hạn mức vẫn được trả lời, tin sau bị chặn mà không gọi AI', async () => {
  used = 59_999;
  let asked = 0;
  setAiService({
    fetch: async () => {
      asked++;
      return Response.json({ ok: true, reply: 'Có ngay', usage: { total_tokens: 2500 } });
    },
  });
  const last = await call(ai, CHAT, AN);
  assert.deepEqual([last.statusCode, last.body.reply, last.body.remainingToday, used], [200, 'Có ngay', 0, 62_499]);
  assert.equal((await call(ai, CHAT, AN)).statusCode, 429);
  assert.equal(asked, 1);
});

test('gửi nhiều tin cùng lúc không vượt hạn mức', async () => {
  profile = { id: AN, plan_tier: 'free' };
  let asked = 0;
  setAiService({
    fetch: async () => {
      asked++;
      await new Promise((done) => setTimeout(done, 20));
      return Response.json({ ok: true, reply: 'Có ngay', usage: { total_tokens: 1000 } });
    },
  });
  const codes = (await Promise.all(Array.from({ length: 15 }, () => call(ai, CHAT, AN)))).map((r) => r.statusCode);
  assert.ok(asked <= 5, `đã gọi AI ${asked} lần`);
  assert.equal(codes.filter((code) => code === 200).length, asked);
  assert.equal(used, asked * 1000);
});

test('Worker AI bản cũ không báo token thì dùng số ước lượng; mất mạng thì trả lại', async () => {
  const { body } = await call(ai, CHAT, AN);
  assert.equal(body.tokensEstimated, true);
  assert.ok(body.tokensUsed > 500 && body.tokensUsed === used);
  used = 10;
  setAiService({ fetch: async () => { throw new Error('mất mạng'); } });
  assert.equal((await call(ai, CHAT, AN)).statusCode, 503);
  assert.equal(used, 10);
});

test('không đếm được token thì không cho nhắn; Free khi hạn mức 0 nhận PREMIUM_REQUIRED', async () => {
  broken = 'rpc/spytify_ai_consume';
  assert.equal((await call(ai, CHAT, AN)).statusCode, 503);
  broken = null;
  profile = { id: AN, plan_tier: 'free' };
  const freeOk = await call(ai, CHAT, AN);
  assert.equal(freeOk.statusCode, 200);
  assert.equal(freeOk.body.dailyLimit, 5000);
});

test('tài khoản bị khóa không dùng được AI và không đăng nhập được', async () => {
  profile = {
    ...PREMIUM,
    suspended_until: later(1),
    suspended_reason: 'spam',
    salt: 'muoi',
    password_hash: hashPasswordPbkdf2('matkhau1', 'muoi'),
  };
  assert.equal((await call(ai, CHAT, AN)).statusCode, 403);
  const login = { action: 'login', identifier: 'an', password: 'matkhau1' };
  for (const handler of [account, authSession]) {
    const res = await call(handler, login);
    assert.equal(res.statusCode, 403);
    assert.equal(res.body.suspendedReason, 'spam');
    assert.equal(res.body.token, undefined);
    // Sai mật khẩu thì không để lộ là tài khoản đang bị khóa.
    assert.equal((await call(handler, { ...login, password: 'sai' })).statusCode, 401);
  }
  profile.suspended_until = later(-1);
  assert.equal((await call(account, login)).body.entitlements.tier, 'premium');
});

test('người dùng không tự nâng gói qua update_profile', async () => {
  await call(account, { action: 'update_profile', fields: { bio: 'a', plan_tier: 'premium', premium_lifetime: true, ai_daily_limit_override: 9 } }, AN);
  const patch = calls.find((c) => c.method === 'PATCH');
  assert.deepEqual(Object.keys(patch.body).sort(), ['bio', 'updated_at']);
});

test('token phòng thoại kèm quyền chia sẻ; đọc gói lỗi vẫn vào được phòng ở mức Free', async () => {
  const body = { roomName: `spytify_dm_dm_${AN}_usr_${'b'.repeat(18)}` };
  assert.equal((await call(livekitToken, body, AN)).body.entitlements.maxScreenShareResolution, '1080p');
  broken = 'plan_tier';
  const res = await call(livekitToken, body, AN);
  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body.entitlements.allowedScreenSharePresets, ['720p30', '720p60']);
});

test('chỉ admin gọi được thao tác quản trị, và cấp Premium có ghi nhật ký không chứa bí mật', async () => {
  const grant = { action: 'grant_premium', userId: AN, mode: 'days', days: 30, note: 'tặng' };
  assert.equal((await call(adminConfig, grant, AN)).statusCode, 403);
  assert.ok(!calls.some((c) => c.method !== 'GET'));
  Object.assign(profile, { password_hash: 'bi-mat', email: 'an@x.vn' });
  const res = await call(adminConfig, grant, ADMIN);
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.entitlements.aiDailyLimit, 60000);
  assert.ok(!JSON.stringify(res.body).includes('bi-mat'));
  const log = calls.find((c) => c.target.endsWith('spytify_admin_audit_logs')).body;
  assert.deepEqual([log.admin_id, log.action, log.target_id, log.note], [ADMIN, 'grant_premium', AN, 'tặng']);
  assert.ok(!JSON.stringify(log).match(/bi-mat|an@x\.vn/));
  assert.equal((await call(adminConfig, { action: 'suspend_user', userId: ADMIN, untilIso: null, reason: 'x' }, ADMIN)).statusCode, 403);
  assert.equal((await call(adminConfig, { action: 'constructor' }, ADMIN)).statusCode, 400);
});

test('cấp, thu hồi, khóa và mở khóa đều báo ngay gói mới vào kênh riêng', async () => {
  const told = async (body) => {
    calls = [];
    assert.equal((await call(adminConfig, { userId: AN, ...body }, ADMIN)).statusCode, 200);
    const sent = calls.filter((c) => c.target.endsWith('/realtime/v1/api/broadcast'));
    assert.equal(sent.length, 1);
    const [message] = sent[0].body.messages;
    assert.match(message.topic, /^spytify_inbox_/);
    assert.equal(message.event, 'entitlements_changed');
    return message.payload.entitlements.isPremium;
  };
  assert.equal(await told({ action: 'suspend_user', untilIso: null, reason: 'x' }), false);
  assert.equal(await told({ action: 'unsuspend_user' }), true);
  assert.equal(await told({ action: 'revoke_premium' }), false);
  assert.equal(await told({ action: 'grant_premium', mode: 'lifetime' }), true);
  // Kênh báo hỏng thì thao tác vẫn thành công.
  broken = 'realtime/v1';
  assert.equal(await told({ action: 'revoke_premium' }), false);
});

test('cấu hình AI chỉ nhận giá trị hợp lệ', () => {
  assert.equal(mergeAiSettings(null, { premiumDailyAiLimit: 80000 }).settings.premiumDailyAiLimit, 80000);
  assert.equal(mergeAiSettings(null, { freeDailyAiLimit: 5000 }).settings.freeDailyAiLimit, 5000);
  for (const bad of [null, { freeDailyAiLimit: 50001 }, { premiumDailyAiLimit: 500001 }, { aiEnabled: 1 }, { testerIds: ['x'] }, { freeMaxScreenShare: '4k' }, { freeMaxServers: 0 }, { premiumMaxServers: 51 }, { freeMaxServers: '3' }]) {
    assert.ok(mergeAiSettings(null, bad).error, JSON.stringify(bad));
  }
  const rights = resolveEntitlements(null, { aiSettings: { freeMaxScreenShare: '720p30' } });
  assert.deepEqual(rights.allowedScreenSharePresets, ['720p30']);
});

test('mức máy chủ đổi được trong cấu hình, người dùng hiện số máy chủ đã tạo', async () => {
  const { settings } = mergeAiSettings({ freeDailyAiLimit: 7000 }, { freeMaxServers: 3, premiumMaxServers: 8 });
  assert.equal(settings.freeDailyAiLimit, 7000);
  assert.equal(resolveEntitlements(null, { aiSettings: settings }).maxServers, 3);
  assert.equal(resolveEntitlements(PREMIUM, { aiSettings: settings }).maxServers, 8);
  // Cấu hình lưu từ bản trước chưa có mức máy chủ thì dùng mức mặc định.
  assert.equal(resolveEntitlements(PREMIUM, { aiSettings: { freeDailyAiLimit: 1 } }).maxServers, 5);

  const list = async () => (await call(adminConfig, { action: 'list_users' }, ADMIN)).body.rows[0];
  servers = [{ user_id: AN, owned: 4 }];
  assert.deepEqual([(await list()).ownedServers, (await list()).maxServers], [4, 5]);
  servers = [];
  assert.equal((await list()).ownedServers, 0);
  broken = 'spytify_server_counts';
  assert.equal((await list()).ownedServers, null);
});

test('ẩn và khôi phục máy chủ khi bản thật chưa có bảng cộng đồng', async () => {
  const room = { id: 'srv_a', name: 'Phòng', owner_id: AN, created_by: AN };
  registry = [{ id: 'srv_reg_srv_a', content: JSON.stringify(room) }];
  broken = 'spytify_community_servers';
  brokenStatus = 404;
  const moderate = (deleted) =>
    call(adminConfig, { action: 'moderate_server', serverId: 'srv_a', deleted, reason: 'spam' }, ADMIN);

  assert.equal((await moderate(true)).statusCode, 200);
  assert.deepEqual(JSON.parse(registry[0].content), { ...room, deleted: true, moderated: true });
  assert.equal((await moderate(false)).statusCode, 200);
  assert.deepEqual(JSON.parse(registry[0].content), room);
  assert.equal(calls.filter((c) => c.target.endsWith('spytify_admin_audit_logs')).length, 2);

  // Bảng có nhưng đọc lỗi thì dừng, không sửa một nửa.
  brokenStatus = 500;
  assert.equal((await moderate(true)).statusCode, 502);
  assert.deepEqual(JSON.parse(registry[0].content), room);

  brokenStatus = 404;
  registry = [];
  assert.equal((await moderate(true)).statusCode, 404);
});

test('trạng thái giftcode và ticket cũ', () => {
  const code = { max_uses: 1, used_count: 0, revoked: false, expires_at: null };
  assert.equal(giftCodeStatus(code), 'active');
  assert.equal(giftCodeStatus({ ...code, used_count: 1 }), 'exhausted');
  assert.equal(giftCodeStatus({ ...code, expires_at: later(-1) }), 'expired');
  assert.equal(giftCodeStatus({ ...code, revoked: true }), 'revoked');
  assert.equal(ticketRow({ id: 'tkt_1', content: '{"title":"Lỗi"}', sent_at: 'x' }).status, 'open');
  assert.equal(ticketRow({ id: 'tkt_1', content: 'hỏng' }), null);
});
