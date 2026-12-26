// Chạy: node --test tests/
// Cơ sở dữ liệu là giả: mọi lệnh fetch đều bị thay, không chạm máy chủ thật.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import {
  isUserInIdPair,
  resetRateLimiterForTests,
  resolveVerifiedSpytifyUserId,
  signSpytifySessionToken,
} from '../website/api/_security.js';
import account from '../website/api/account.js';
import community, {
  isReservedRecordId,
  isUserInDmRoom,
  validateServerMutation,
} from '../website/api/community.js';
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
  calls.push({ method: options.method || 'GET', url: target });
  const data = answer(target);
  if (data === null) return { ok: false, status: 404, json: async () => ({}), text: async () => '{}' };
  return { ok: true, status: 200, json: async () => data, text: async () => JSON.stringify(data) };
};

beforeEach(() => {
  resetRateLimiterForTests();
  calls = [];
  answer = () => [];
});

async function call(handler, body, { userId, headers = {} } = {}) {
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
