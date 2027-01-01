// Chạy: node --test tests/
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { resetEntitlementsCacheForTests } from '../website/api/_entitlements.js';
import { resetRateLimiterForTests, signSpytifySessionToken } from '../website/api/_security.js';
import handler, {
  hasPremiumVesperIcon,
  toCommunityListing,
  toInvitePreview,
  validateJoinRequest,
  validateServerMutation,
} from '../website/api/community.js';

const server = (extra = {}) => ({
  id: 'srv_a',
  name: 'Hội nghe nhạc',
  owner_id: 'usr_owner',
  member_ids: ['usr_owner', 'usr_music_bot'],
  moderator_ids: ['usr_mod'],
  channels: [{ id: 'ch', name: 'chat', type: 'text' }],
  is_public: true,
  ...extra,
});

const join = (existingServer, hasInvite = false) =>
  validateServerMutation({
    existingServer,
    incomingServer: { id: 'srv_a', member_ids: ['usr_new'] },
    actorId: 'usr_new',
    hasInvite,
  });

test('cộng đồng công khai không tự vào được, phải có lời mời hoặc được duyệt', () => {
  assert.equal(join(server()).status, 403);
  assert.ok(join(server(), true).ok);
});

test('máy chủ riêng vẫn vào bằng link như trước và không mất kênh', () => {
  const result = join(server({ is_public: undefined }));
  assert.ok(result.ok);
  assert.ok(result.mergedServer.member_ids.includes('usr_new'));
  assert.equal(result.mergedServer.channels.length, 1);
});

test('thành viên cũ của cộng đồng công khai vẫn lưu được', () => {
  assert.ok(join(server({ member_ids: ['usr_owner', 'usr_new'] })).ok);
});

test('thành viên chỉ đổi được sở thích của chính mình', () => {
  const save = (member_ids) =>
    validateServerMutation({
      existingServer: server({
        member_ids: ['usr_owner', 'usr_new'],
        member_tags: { usr_owner: ['tag_a'], usr_new: ['tag_old'] },
      }),
      incomingServer: { id: 'srv_a', member_ids, member_tags: { usr_owner: [], usr_new: ['tag_b'] } },
      actorId: 'usr_new',
    }).mergedServer.member_tags;
  assert.deepEqual(save(['usr_owner', 'usr_new']), { usr_owner: ['tag_a'], usr_new: ['tag_b'] });
  assert.deepEqual(save(['usr_owner']), { usr_owner: ['tag_a'] });
});

test('danh sách không lộ máy chủ riêng, thành viên hay kênh', () => {
  assert.equal(toCommunityListing(server({ is_public: false }), 'usr_new'), null);
  assert.equal(toCommunityListing(server({ kicked_ids: ['usr_new'] }), 'usr_new'), null);
  const card = toCommunityListing(server(), 'usr_new', new Set(['srv_a']));
  assert.equal(card.member_count, 1);
  assert.ok(card.requested && !card.joined);
  assert.ok(!('member_ids' in card) && !('channels' in card));
});

test('không xin vào được khi đầy, bị cấm, đã là thành viên hoặc máy chủ riêng', () => {
  assert.ok(validateJoinRequest(server(), 'usr_new').ok);
  for (const extra of [
    { is_public: false },
    { max_members: 1 },
    { kicked_ids: ['usr_new'] },
    { member_ids: ['usr_new'] },
    { deleted: true },
  ]) {
    assert.ok(!validateJoinRequest(server(extra), 'usr_new').ok, JSON.stringify(extra));
  }
});

test('hàm API vẫn được xuất mặc định', () => assert.equal(typeof handler, 'function'));

test('trang mời chỉ thấy tên, ảnh và số người', () => {
  const card = toInvitePreview(server({ is_public: false }));
  assert.deepEqual(Object.keys(card), ['name', 'icon', 'member_count', 'is_full', 'needs_approval']);
  assert.equal(card.needs_approval, false);
  assert.equal(toInvitePreview(server({ deleted: true })), null);
  assert.equal(toInvitePreview(null), null);
});

test('link mời sai định dạng trả 404, không cần đăng nhập', async () => {
  const res = { headers: {}, setHeader() {}, end(body) { this.body = body; } };
  await handler({ method: 'GET', url: '/api/community?invite=a%20b', headers: {} }, res);
  assert.equal(res.statusCode, 404);
});

// Từ đây cơ sở dữ liệu là giả, không chạm máy chủ thật.
process.env.SUPABASE_URL = 'https://db.test';
process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-only';
process.env.SPYTIFY_SESSION_SECRET = 'test-only-session-secret';

const AN = `usr_${'a'.repeat(18)}`;
let profile;
let stored;
let rpc;
let calls;
let broken;
let settings;

beforeEach(() => {
  resetRateLimiterForTests();
  resetEntitlementsCacheForTests();
  profile = { id: AN, username: 'an', token_version: 1, plan_tier: 'free' };
  stored = null;
  rpc = { ok: true, owned: 1 };
  calls = [];
  broken = null;
  settings = [];
});

async function save(incoming) {
  globalThis.fetch = async (url, options = {}) => {
    const target = decodeURIComponent(String(url));
    calls.push({ target, method: options.method || 'GET', body: options.body && JSON.parse(options.body) });
    let data = [];
    if (target.includes('rpc/spytify_create_server')) data = rpc;
    else if (target.includes('spytify_profiles')) data = [profile];
    else if (target.includes('spytify_admin_settings')) data = settings;
    else if (target.includes('spytify_community_servers?select') && stored) data = [stored];
    const ok = !(broken && target.includes(broken));
    return { ok, status: ok ? 200 : 400, json: async () => data, text: async () => JSON.stringify(data) };
  };
  const res = { setHeader() {}, end(text) { this.body = JSON.parse(text); } };
  const token = signSpytifySessionToken({ userId: AN, secret: process.env.SPYTIFY_SESSION_SECRET });
  await handler(
    {
      method: 'POST',
      url: '/api/community',
      headers: { authorization: `Bearer ${token}` },
      body: { action: 'save_server', server: incoming },
    },
    res
  );
  return res;
}

const created = () => calls.find((c) => c.target.includes('rpc/spytify_create_server'));
const NEW = { id: 'srv_new', name: 'Mới', owner_id: 'usr_khac', created_by: 'usr_khac' };

test('tạo máy chủ: Free được 2, Premium được 5, người tạo không giả được', async () => {
  const res = await save(NEW);
  assert.ok(res.body.ok, JSON.stringify(res.body));
  assert.equal(created().body.p_limit, 2);
  assert.equal(created().body.p_user_id, AN);
  const { p_row: row } = created().body;
  assert.deepEqual([row.id, row.sender_id, row.receiver_id], ['srv_reg_srv_new', AN, 'srv_new']);
  assert.equal(JSON.parse(row.content).created_by, AN);

  calls = [];
  profile = { ...profile, plan_tier: 'premium', premium_expires_at: new Date(Date.now() + 86_400_000).toISOString() };
  await save(NEW);
  assert.equal(created().body.p_limit, 5);

  calls = [];
  profile.premium_expires_at = '2020-01-01T00:00:00Z';
  await save(NEW);
  assert.equal(created().body.p_limit, 2);
});

test('bản thật không có bảng cộng đồng thì vẫn tạo và sửa được máy chủ', async () => {
  broken = 'spytify_community_servers';
  assert.ok((await save(NEW)).body.ok);
});

test('đủ chỗ thì báo rõ giới hạn và không ghi gì', async () => {
  rpc = { ok: false, code: 'SERVER_LIMIT_REACHED', owned: 4 };
  const res = await save(NEW);
  assert.equal(res.statusCode, 200);
  const { error, ...body } = res.body;
  assert.deepEqual(body, {
    ok: false,
    code: 'SERVER_LIMIT_REACHED',
    owned: 4,
    limit: 2,
    isPremium: false,
    premiumLimit: 5,
  });
  assert.ok(!calls.some((c) => c.target.includes('on_conflict')));
});

test('mức admin đặt được dùng ngay, kể cả trong lời báo', async () => {
  settings = [{ value: { freeMaxServers: 3, premiumMaxServers: 8 } }];
  rpc = { ok: false, code: 'SERVER_LIMIT_REACHED', owned: 3 };
  const res = await save(NEW);
  assert.equal(created().body.p_limit, 3);
  assert.deepEqual([res.body.limit, res.body.premiumLimit], [3, 8]);
});

test('máy chủ đang có vẫn sửa được dù đã quá giới hạn, chuyển chủ vẫn nhớ người tạo', async () => {
  stored = { id: 'srv_a', owner_id: AN, deleted: false, server_data: server({ owner_id: AN }) };
  const res = await save({ id: 'srv_a', name: 'Tên mới', owner_id: 'usr_b', created_by: 'usr_b' });
  assert.ok(res.body.ok);
  assert.equal(created(), undefined);
  assert.equal(res.body.server.owner_id, 'usr_b');
  assert.equal(res.body.server.created_by, AN);
});

test('tạo lại máy chủ đã xóa cũng tính vào giới hạn', async () => {
  stored = { id: 'srv_new', owner_id: '', deleted: true, server_data: { id: 'srv_new', deleted: true } };
  await save(NEW);
  assert.ok(created());
});

test('không đọc được gói hoặc hàm đếm lỗi thì không tạo', async () => {
  for (const part of ['plan_tier', 'rpc/spytify_create_server']) {
    broken = part;
    calls = [];
    const res = await save(NEW);
    assert.equal(res.statusCode, 503, part);
    assert.ok(!calls.some((c) => c.target.includes('on_conflict')));
  }
});

test('icon Vesper Casual chỉ dành cho Premium, bộ Điệp viên dùng tự do', async () => {
  assert.equal(hasPremiumVesperIcon(':vesper_hi:'), false);
  assert.equal(hasPremiumVesperIcon('chào :vesper_casual_hi:'), true);

  async function sendMsg(content) {
    globalThis.fetch = async (url, options = {}) => {
      const target = decodeURIComponent(String(url));
      calls.push({ target, method: options.method || 'GET', body: options.body && JSON.parse(options.body) });
      let data = [];
      if (target.includes('spytify_profiles')) data = [profile];
      else if (target.includes('spytify_admin_settings')) data = settings;
      return { ok: true, status: 200, json: async () => data, text: async () => JSON.stringify(data) };
    };
    const res = { setHeader() {}, end(text) { this.body = JSON.parse(text); } };
    const token = signSpytifySessionToken({ userId: AN, secret: process.env.SPYTIFY_SESSION_SECRET });
    await handler(
      {
        method: 'POST',
        url: '/api/community',
        headers: { authorization: `Bearer ${token}` },
        body: {
          action: 'send_message',
          message: { id: 'msg_v1', room_id: `dm_${AN}_usr_partner`, content },
        },
      },
      res
    );
    return res;
  }

  // Free user bị chặn khi gửi Casual
  const blocked = await sendMsg('hi :vesper_casual_love:');
  assert.equal(blocked.statusCode, 403);
  assert.equal(blocked.body.code, 'PREMIUM_REQUIRED');

  // Free user vẫn gửi bộ Điệp viên bình thường
  const freeOk = await sendMsg('hi :vesper_hi:');
  assert.equal(freeOk.statusCode, 200);
  assert.equal(freeOk.body.ok, true);

  // Premium user gửi bộ Casual thành công
  resetEntitlementsCacheForTests();
  profile = { ...profile, plan_tier: 'premium', premium_expires_at: new Date(Date.now() + 86_400_000).toISOString() };
  const premOk = await sendMsg(':vesper_casual_hi:');
  assert.equal(premOk.statusCode, 200);
  assert.equal(premOk.body.ok, true);
});
