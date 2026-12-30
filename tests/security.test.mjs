// Chạy: node --test tests/
// Cơ sở dữ liệu là giả: mọi lệnh fetch đều bị thay, không chạm máy chủ thật.
import assert from 'node:assert/strict';
import crypto, { createHmac } from 'node:crypto';
import { beforeEach, test } from 'node:test';
import {
  hashPasswordPbkdf2,
  isUserInIdPair,
  resetRateLimiterForTests,
  resolveVerifiedSpytifyUserId,
  signSpytifySessionToken,
  verifyPasswordHash,
} from '../website/api/_security.js';
import account, {
  isReservedDisplayNameForEmail,
  OFFICIAL_SPYTIFY_EMAIL,
} from '../website/api/account.js';
import community, {
  isReservedRecordId,
  isUserInDmRoom,
  dmPartnerOf,
  validateServerMutation,
} from '../website/api/community.js';
import { inboxTopic, presenceTopic } from '../website/api/_realtime.js';
import { isUserAuthorizedForDmVoiceRoom } from '../website/api/livekit-token.js';

process.env.SUPABASE_URL = 'https://db.test';
process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-only';
process.env.SPYTIFY_SESSION_SECRET = 'test-only-session-secret';

const AN = `usr_${'a'.repeat(18)}`;
const BINH = `usr_${'b'.repeat(18)}`;
const ROOM = `dm_${AN}_${BINH}`;
let calls = [];
let answer = () => [];

globalThis.fetch = async (url, options = {}) => {
  const target = decodeURIComponent(String(url));
  calls.push({ method: options.method || 'GET', url: target, body: options.body && JSON.parse(options.body) });
  const data = answer(target);
  if (data === null) return { ok: false, status: 404, json: async () => ({}), text: async () => '{}' };
  return { ok: true, status: 200, json: async () => data, text: async () => JSON.stringify(data) };
};

beforeEach(() => {
  resetRateLimiterForTests();
  calls = [];
  answer = () => [];
});

function totp(secret) {
  const bits = [...secret]
    .map((c) => 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(c).toString(2).padStart(5, '0'))
    .join('');
  const key = Buffer.from(bits.match(/.{8}/g).map((b) => parseInt(b, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30_000)));
  const mac = createHmac('sha1', key).update(counter).digest();
  const offset = mac[19] & 15;
  return String((mac.readUInt32BE(offset) & 0x7fffffff) % 1_000_000).padStart(6, '0');
}

async function call(handler, body, { userId, headers = {}, query = {} } = {}) {
  const res = {
    setHeader() {},
    end(text) {
      this.body = JSON.parse(text);
    },
  };
  const token =
    userId && signSpytifySessionToken({ userId, secret: process.env.SPYTIFY_SESSION_SECRET });
  await handler(
    {
      method: 'POST',
      url: '/',
      query,
      body,
      headers: { ...(token && { authorization: `Bearer ${token}` }), ...headers },
      socket: { remoteAddress: '192.0.2.1' },
    },
    res
  );
  return res;
}

test('chỉ hai người trong phòng mới đọc được tin nhắn riêng và vào được cuộc gọi', async () => {
  for (const id of [AN, BINH]) {
    assert.ok(isUserInDmRoom(ROOM, id));
    assert.ok(isUserAuthorizedForDmVoiceRoom(`spytify_dm_dm_voice_dm_${AN}_${BINH}`, id));
  }
  // Mã tài khoản ghép từ mã của hai người kia.
  for (const id of [`${AN}_usr`, `${AN}_${BINH}`, 'usr_ab']) {
    assert.ok(!isUserInDmRoom(ROOM, id));
    assert.ok(!isUserAuthorizedForDmVoiceRoom(`spytify_dm_dm_voice_dm_${AN}_${BINH}`, id));
  }
  assert.ok(!isUserInIdPair('usr_ab_cd_usr_ef', 'usr_ab'));
  assert.ok(isUserInIdPair('usr_ab_cd_usr_ef', 'usr_ab_cd'));
  assert.ok(isUserInIdPair('usr_ab_usr_music_bot', 'usr_ab'));
  const res = await call(community, { action: 'fetch_messages', roomId: ROOM }, { userId: `${AN}_usr` });
  assert.equal(res.statusCode, 403);
});

test('không đăng ký được mã tài khoản ghép', async () => {
  const body = { action: 'register', username: 'an', password: 'matkhau1' };
  assert.equal((await call(account, { ...body, id: `${AN}_usr` })).statusCode, 400);
  assert.equal((await call(account, { ...body, id: AN })).statusCode, 200);
});

test('xóa máy chủ không tồn tại thì không xóa gì cả', async () => {
  for (const serverId of ['%', '*', 'srv', 'srv_khong_co']) {
    const res = await call(community, { action: 'delete_server', serverId }, { userId: AN });
    assert.equal(res.statusCode, 200);
  }
  assert.deepEqual(calls.filter((c) => c.method !== 'GET'), []);
});

test('chủ xóa máy chủ thì chỉ xóa đúng máy chủ đó', async () => {
  answer = (url) =>
    url.includes('spytify_community_servers?select')
      ? [{ id: 'srv_1', server_data: { id: 'srv_1', owner_id: AN } }]
      : [];
  assert.equal((await call(community, { action: 'delete_server', serverId: 'srv_1' }, { userId: BINH })).statusCode, 403);
  assert.equal(calls.filter((c) => c.method === 'DELETE').length, 0);
  assert.equal((await call(community, { action: 'delete_server', serverId: 'srv_1' }, { userId: AN })).statusCode, 200);
  const deletes = calls.filter((c) => c.method === 'DELETE').map((c) => c.url);
  assert.ok(deletes.some((u) => u.endsWith('room_id=eq.spytify_srv_chat_srv_1')));
  assert.ok(deletes.some((u) => u.endsWith('id=like.srv\\_inv\\_srv\\_1\\_%')));
});

test('không giả được lời mời bằng mã tin nhắn', async () => {
  for (const id of ['srv_inv_srv_1_x', 'srv_join_srv_1_x', 'dm_autodel_x']) assert.ok(isReservedRecordId(id));
  assert.ok(!isReservedRecordId('msg_1'));
});

test('chủ máy chủ không tự gắn được dấu xác minh hay dấu chính thức', () => {
  const fake = { id: 'srv_1', name: 'A', is_verified: true, is_official: true, deleted: true };
  const existing = { id: 'srv_1', name: 'A', owner_id: AN, member_ids: [AN], moderator_ids: [BINH] };
  for (const args of [
    { existingServer: null, actorId: AN },
    { existingServer: existing, actorId: AN },
    { existingServer: existing, actorId: BINH, incomingServer: { ...fake, moderator_ids: [BINH] } },
  ]) {
    const { mergedServer } = validateServerMutation({ incomingServer: fake, ...args });
    assert.equal(mergedServer.is_verified, false);
    assert.equal(mergedServer.is_official, false);
    assert.ok(!mergedServer.deleted);
  }
  const kept = validateServerMutation({
    existingServer: { ...existing, is_verified: true },
    incomingServer: { id: 'srv_1', name: 'B' },
    actorId: AN,
  });
  assert.equal(kept.mergedServer.is_verified, true);
});

test('email gần giống không nhận được tài khoản của người khác', async () => {
  const victim = { id: BINH, email: 'john.doe@example.com', username: 'john' };
  answer = (url) => {
    if (url.includes('/auth/v1/user')) {
      return { id: 'google-1', email: 'john_doe@example.com', email_confirmed_at: '2026-01-01' };
    }
    return url.includes('email') ? [victim] : [];
  };
  const auth = { ok: true, authType: 'supabase', userId: 'g', googleId: 'g', emailVerified: true };
  assert.equal(await resolveVerifiedSpytifyUserId({ ...auth, email: 'john_doe@example.com' }), 'g');
  assert.equal(await resolveVerifiedSpytifyUserId({ ...auth, email: 'john.doe@example.com' }), BINH);
  const res = await call(account, { action: 'google_login' }, { headers: { authorization: 'Bearer t' } });
  assert.notEqual(res.body.profile.id, BINH);
  assert.ok(!calls.some((c) => c.method === 'PATCH'));
  assert.ok(calls.some((c) => c.url.includes('email=ilike.john\\_doe@example.com')));
});

test('đang bật 2FA thì phải có mã mới tắt được', async () => {
  answer = () => [{ id: AN, two_factor_enabled: true, two_factor_secret: 'JBSWY3DPEHPK3PXP' }];
  const off = { action: 'set_two_factor', enabled: false };
  assert.equal((await call(account, off, { userId: AN })).statusCode, 403);
  assert.equal((await call(account, { ...off, code: '12345' }, { userId: AN })).statusCode, 403);
  answer = () => [{ id: AN, two_factor_enabled: false }];
  assert.equal((await call(account, off, { userId: AN })).statusCode, 200);
});

test('đổi header không vượt được giới hạn số lần gọi', async () => {
  let passed = 0;
  for (let i = 0; i < 30; i++) {
    const res = await call(account, { action: 'lookup_account', identifier: 'an' }, {
      headers: { 'x-forwarded-for': '192.0.2.9', 'cf-connecting-ip': `198.51.100.${i}` },
    });
    if (res.statusCode === 200) passed++;
  }
  assert.equal(passed, 20);
});

test('danh sách cộng đồng đọc sổ đăng ký cũ khi chưa có bảng cộng đồng', async () => {
  const row = (server) => ({ content: JSON.stringify(server) });
  answer = (url) => {
    if (url.includes('spytify_community_servers')) return null;
    if (url.includes('room_id=eq.spytify_servers_registry')) {
      return [
        row({ id: 'srv_mo', name: 'Mở', is_public: true, owner_id: BINH, member_ids: [BINH] }),
        row({ id: 'srv_kin', name: 'Kín', is_public: false, owner_id: BINH, member_ids: [BINH] }),
        row({ id: 'srv_xoa', is_public: true, deleted: true }),
        { content: 'hỏng' },
      ];
    }
    return [];
  };
  const res = await call(community, { action: 'list_communities' }, { userId: AN });
  assert.equal(res.statusCode, 200);
  assert.deepEqual(
    res.body.communities.map((c) => c.id),
    ['srv_mo']
  );
  assert.equal('member_ids' in res.body.communities[0], false);
});

const broadcasts = () =>
  calls.filter((c) => c.url.endsWith('/realtime/v1/api/broadcast')).flatMap((c) => c.body.messages);

test('tên kênh riêng chỉ cấp cho chính người gọi và không đoán được', async () => {
  const res = await call(community, { action: 'realtime_topics', userId: BINH }, { userId: AN });
  assert.equal(res.body.inbox, inboxTopic(AN));
  assert.equal(res.body.presence, presenceTopic());
  assert.notEqual(inboxTopic(AN), inboxTopic(BINH));
  assert.equal(res.body.inbox.includes(AN), false);
  assert.ok(res.body.refreshInSec > 0 && res.body.refreshInSec <= 86_400);
  assert.equal((await call(community, { action: 'realtime_topics' })).statusCode, 401);
});

test('giấy chứng nhận trạng thái mang mã người gọi, không nhận mã tự khai', async () => {
  answer = (url) =>
    url.includes('spytify_profiles') ? [{ id: AN, username: 'an', display_name: 'An' }] : [];
  const presenceKey = Buffer.alloc(32, 7).toString('base64');
  const body = { action: 'realtime_topics', presenceKey, userId: BINH, sub: BINH };
  const res = await call(community, body, { userId: AN });
  const payload = JSON.parse(Buffer.from(res.body.certificate.split('.')[0], 'base64url'));
  assert.equal(payload.sub, AN);
  assert.equal(payload.display_name, 'An');
  assert.equal(payload.key, presenceKey);
  const bad = await call(community, { action: 'realtime_topics', presenceKey: 'x' }, { userId: AN });
  assert.equal(bad.body.certificate, undefined);
});

test('cuộc gọi mang tên thật của người gọi, dù app gửi tên khác', async () => {
  answer = (url) =>
    url.includes('spytify_profiles') ? [{ id: AN, username: 'an', display_name: 'An' }] : [];
  const ring = { action: 'ring_dm', targetUserId: BINH, roomId: ROOM, callId: 'c1', fromUserId: 'usr_x' };
  assert.equal((await call(community, ring, { userId: AN })).statusCode, 200);
  assert.deepEqual([...new Set(broadcasts().map((m) => m.topic))].includes(inboxTopic(BINH)), true);
  for (const { payload } of broadcasts()) {
    assert.equal(payload.fromUserId, AN);
    assert.equal(payload.fromDisplayName, 'An');
  }
});

test('không gọi hay hủy cuộc gọi trong phòng của người khác', async () => {
  const other = `usr_${'c'.repeat(18)}`;
  for (const action of ['ring_dm', 'cancel_ring']) {
    const res = await call(
      community,
      { action, targetUserId: BINH, roomId: ROOM, callId: 'c1' },
      { userId: other }
    );
    assert.equal(res.statusCode, 400);
  }
  assert.equal(broadcasts().length, 0);
  assert.equal(dmPartnerOf(ROOM, AN), BINH);
  assert.equal(dmPartnerOf(ROOM, BINH), AN);
  assert.equal(dmPartnerOf(ROOM, other), '');
});

test('báo tin nhắn riêng đi vào kênh của người nhận, không kèm nội dung', async () => {
  const message = { id: 'm1', room_id: ROOM, content: 'bí mật' };
  await call(community, { action: 'send_message', message }, { userId: AN });
  assert.equal(broadcasts()[0].topic, inboxTopic(BINH));
  assert.equal(JSON.stringify(broadcasts()).includes('bí mật'), false);
});

const TWO_FACTOR = {
  id: AN,
  username: 'an',
  email: 'an@example.com',
  google_id: 'g-an',
  token_version: 1,
  two_factor_enabled: true,
  two_factor_secret: 'JBSWY3DPEHPK3PXP',
  two_factor_scope: 'both',
};

function asGoogle(profile) {
  answer = (url) => {
    if (url.endsWith('/auth/v1/user')) {
      return { id: 'g-an', email: 'an@example.com', email_confirmed_at: '2026-01-01' };
    }
    return url.includes('spytify_profiles') ? [profile] : [];
  };
}

test('đăng nhập Google vào tài khoản bật 2FA phải qua bước nhập mã', async () => {
  asGoogle(TWO_FACTOR);
  const headers = { authorization: 'Bearer google-2fa' };
  const res = await call(account, { action: 'google_login' }, { headers });
  assert.equal(res.statusCode, 403);
  assert.equal(res.body.requires2fa, true);
  assert.equal(res.body.token, undefined);

  const verify = { action: 'verify_2fa', userId: AN, challengeToken: res.body.twoFactorChallengeToken };
  assert.equal((await call(account, { ...verify, code: '000000' })).body.token, undefined);
  const ok = await call(account, { ...verify, code: totp(TWO_FACTOR.two_factor_secret) });
  assert.match(ok.body.token, /^spytify_v1\./);
});

test('phiên Google chưa qua 2FA không dùng được API', async () => {
  asGoogle({ ...TWO_FACTOR, google_id: 'g-khac' });
  const headers = { authorization: 'Bearer google-api' };
  assert.equal((await call(community, { action: 'realtime_topics' }, { headers })).statusCode, 401);
});

test('mã khôi phục qua email không thay cho 2FA khi đăng nhập', async () => {
  asGoogle(TWO_FACTOR);
  const headers = { authorization: 'Bearer otp-reset' };
  const reset = { action: 'reset_password', userId: AN, newPassword: 'mat-khau-moi' };
  const res = await call(account, reset, { headers });
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.token, undefined);
});

test('tài khoản Google không bật 2FA vẫn đăng nhập như cũ', async () => {
  asGoogle({ ...TWO_FACTOR, two_factor_enabled: false });
  const headers = { authorization: 'Bearer google-thuong' };
  assert.equal((await call(account, { action: 'google_login' }, { headers })).statusCode, 200);
  assert.equal((await call(community, { action: 'realtime_topics' }, { headers })).statusCode, 200);
});

test('mã khôi phục được gửi cho tài khoản chưa có trong Supabase Auth', async () => {
  answer = (url) => (url.includes('spytify_profiles') ? [{ id: AN, email: 'an@example.com' }] : {});
  const options = { query: { route: 'otp' } };
  const body = { email: 'An@Example.com', createUser: false };
  assert.equal((await call(account, body, options)).statusCode, 200);
  const sent = calls.filter((c) => c.url.endsWith('/auth/v1/otp'));
  assert.deepEqual(sent.map((c) => c.body), [{ email: 'an@example.com', create_user: true }]);

  const again = await call(account, body, options);
  assert.equal(again.statusCode, 429);
  assert.match(again.body.error, /Đợi/);
  assert.equal(calls.filter((c) => c.url.endsWith('/auth/v1/otp')).length, 1);
});

test('không gửi mã khôi phục tới email không có tài khoản', async () => {
  const res = await call(account, { email: 'la@example.com', createUser: false }, { query: { route: 'otp' } });
  assert.equal(res.statusCode, 404);
  assert.ok(!calls.some((c) => c.url.includes('/auth/v1/otp')));
});

test('mật khẩu đọc và tạo được khi máy chủ chặn PBKDF2 trên 100.000 vòng', (t) => {
  const native = crypto.pbkdf2Sync;
  const old = `pbkdf2_sha256$120000$${native('mật khẩu', 'muối', 120_000, 32, 'sha256').toString('hex')}`;
  t.mock.method(crypto, 'pbkdf2Sync', (password, salt, iterations, ...rest) => {
    if (iterations > 100_000) throw new Error('iteration counts above 100000 are not supported');
    return native(password, salt, iterations, ...rest);
  });

  assert.deepEqual(verifyPasswordHash('mật khẩu', 'muối', old), { valid: true, needsUpgrade: false });
  assert.equal(verifyPasswordHash('sai', 'muối', old).valid, false);

  const fresh = hashPasswordPbkdf2('mật khẩu', 'muối');
  assert.deepEqual(verifyPasswordHash('mật khẩu', 'muối', fresh), { valid: true, needsUpgrade: false });
});

test('chặn đặt tên hiển thị giả hệ thống Spytify, chỉ tài khoản chính thức được dùng', async () => {
  assert.equal(isReservedDisplayNameForEmail('Spytify Administration', 'user@example.com'), true);
  assert.equal(isReservedDisplayNameForEmail('  spytify\u200B   ADMINISTRATION ', 'user@example.com'), true);
  assert.equal(isReservedDisplayNameForEmail('Ｓｐｙｔｉｆｙ　Ａｄｍｉｎｉｓｔｒａｔｉｏｎ', 'user@example.com'), true);
  assert.equal(isReservedDisplayNameForEmail('Spytify.Admin', 'user@example.com'), true);
  assert.equal(isReservedDisplayNameForEmail('Spytify Administration', OFFICIAL_SPYTIFY_EMAIL), false);
  assert.equal(isReservedDisplayNameForEmail('Nguyen Van A', 'user@example.com'), false);

  // 1. Đăng ký tài khoản thường với tên giả bị chặn 403.
  const reg = await call(account, {
    action: 'register',
    username: 'normal_user',
    email: 'normal@example.com',
    displayName: 'Spytify\u200B Administration',
    password: 'password123',
  });
  assert.equal(reg.statusCode, 403);

  // 2. Đổi tên trong hồ sơ (update_profile) thành tên giả bị chặn 403.
  answer = (target, method) => {
    if (method === 'GET' && target.includes('spytify_profiles')) {
      return [{ id: AN, username: 'an', email: 'an@example.com', token_version: 1 }];
    }
    return [];
  };
  const upd = await call(
    account,
    {
      action: 'update_profile',
      userId: AN,
      fields: { display_name: 'Ｓｐｙｔｉｆｙ Administration' },
    },
    { userId: AN }
  );
  assert.equal(upd.statusCode, 403);
});
