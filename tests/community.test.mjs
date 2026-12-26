// Chạy: node --test tests/
import assert from 'node:assert/strict';
import { test } from 'node:test';
import handler, {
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
