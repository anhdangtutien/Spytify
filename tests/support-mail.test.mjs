// Chạy: node --test tests/support-mail.test.mjs
// Giả lập fetch để không chạm Supabase thật.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import {
  HIDDEN_MAIL_TITLE,
  MAX_RAW_MAIL_BYTES,
  classifyMail,
  handleSupportMail,
  resetSupportMailRateLimitForTests,
} from '../website/api/_support-mail.js';
import { ticketRow } from '../website/api/_admin-actions.js';

const SECRET_TO = 'hotro-testsecret99@spytify.stream';

process.env.SUPABASE_URL = 'https://db.test';
process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-only';
process.env.SUPPORT_MAIL_ADDRESS = SECRET_TO;
process.env.RESEND_FROM_EMAIL = 'Spytify Support <alerts@custom-resend.example>';

let calls;
let failFetch;
let storedRows;

globalThis.fetch = async (url, options = {}) => {
  const headers = options.headers || {};
  const body = options.body ? JSON.parse(options.body) : null;
  calls.push({ url: String(url), method: options.method || 'GET', headers, body });
  if (failFetch) {
    return { ok: false, status: 500, text: async () => 'boom' };
  }
  if (body && options.headers?.Prefer === 'resolution=ignore-duplicates') {
    if (!storedRows.has(body.id)) {
      storedRows.set(body.id, body);
    }
  }
  return { ok: true, status: 201, text: async () => '' };
};

function makeRawEmail({
  from = 'Alice <alice@gmail.com>',
  to = SECRET_TO,
  subject = 'Cần hỗ trợ tài khoản',
  messageId = '<msg-1@gmail.com>',
  headers = [],
  contentType = 'text/plain; charset=utf-8',
  body = 'Xin chào đội ngũ Spytify',
}) {
  const lines = [
    `From: ${from}`,
    `To: ${to}`,
    `Subject: ${subject}`,
    ...(messageId ? [`Message-ID: ${messageId}`] : []),
    'Date: Wed, 30 Dec 2026 08:00:00 +0000',
    ...headers,
    'MIME-Version: 1.0',
    `Content-Type: ${contentType}`,
    '',
    body,
  ];
  return Buffer.from(lines.join('\r\n'), 'utf8');
}

function makeMessage(rawBytes, { to = SECRET_TO, rawSize } = {}) {
  let rejected = false;
  let readCount = 0;
  return {
    to,
    rawSize: rawSize ?? rawBytes.byteLength,
    get raw() {
      readCount += 1;
      return new ReadableStream({
        start(controller) {
          controller.enqueue(rawBytes);
          controller.close();
        },
      });
    },
    setReject() {
      rejected = true;
    },
    get rejected() {
      return rejected;
    },
    get readCount() {
      return readCount;
    },
  };
}

beforeEach(() => {
  calls = [];
  failFetch = false;
  storedRows = new Map();
  resetSupportMailRateLimitForTests();
});

test('mail thường tạo đúng 1 ticket và gửi lại cùng Message-ID không ghi đè', async () => {
  const raw = makeRawEmail({
    from: 'Bob <bob@gmail.com>',
    subject: 'Lỗi phát nhạc',
    messageId: '<same-id@gmail.com>',
    body: 'App dừng phát sau 3 phút.',
  });
  const first = await handleSupportMail(makeMessage(raw), { now: 1_700_000_000_000 });
  assert.equal(first.action, 'show');
  assert.match(first.id, /^mail_[0-9a-f]{40}$/);
  assert.match(first.id, /^[\w-]{3,80}$/);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].headers.Prefer, 'resolution=ignore-duplicates');
  assert.equal(calls[0].body.room_id, 'spytify_support_tickets');
  assert.equal(calls[0].body.sender_id, 'email_ticket');
  assert.equal(calls[0].body.sender_display_name, 'bob@gmail.com');

  const payload = JSON.parse(calls[0].body.content);
  assert.equal(payload.source, 'email');
  assert.equal(payload.categoryLabel, 'Email');
  assert.equal(payload.verifiedUserId, null);
  assert.equal(payload.contentHidden, false);
  assert.equal(payload.title, 'Lỗi phát nhạc');
  assert.equal(payload.description, 'App dừng phát sau 3 phút.');

  // Mô phỏng admin đã cập nhật trạng thái và ghi chú
  storedRows.set(first.id, {
    ...storedRows.get(first.id),
    content: JSON.stringify({ ...payload, status: 'resolved', adminNote: 'Đã xử lý' }),
  });

  const second = await handleSupportMail(makeMessage(raw), { now: 1_700_000_005_000 });
  assert.equal(second.id, first.id);
  assert.equal(calls.length, 2);
  assert.equal(calls[1].headers.Prefer, 'resolution=ignore-duplicates');
  assert.equal(storedRows.size, 1);
  const kept = JSON.parse(storedRows.get(first.id).content);
  assert.equal(kept.status, 'resolved');
  assert.equal(kept.adminNote, 'Đã xử lý');

  const mapped = ticketRow({ id: first.id, content: storedRows.get(first.id).content, sent_at: payload.createdAt });
  assert.equal(mapped.source, 'email');
  assert.equal(mapped.contentHidden, false);
});

test('bỏ qua mail từ accounts.google.com, RESEND_FROM_EMAIL, Auto-Submitted và sai message.to', async () => {
  const cases = [
    { msg: makeMessage(makeRawEmail({ from: 'Google <user@accounts.google.com>' })) },
    { msg: makeMessage(makeRawEmail({ from: 'Spytify <alerts@custom-resend.example>' })) },
    { msg: makeMessage(makeRawEmail({ headers: ['Auto-Submitted: auto-generated'] })) },
    { msg: makeMessage(makeRawEmail({}), { to: 'other@spytify.stream' }) },
    {
      msg: makeMessage(makeRawEmail({})),
      env: { ...process.env, SUPPORT_MAIL_ADDRESS: '' },
    },
  ];

  for (const c of cases) {
    const res = await handleSupportMail(c.msg, { env: c.env || process.env });
    assert.equal(res.action, 'skip');
    assert.equal(c.msg.rejected, false);
  }
  assert.equal(calls.length, 0);
});

test('notgoogle.com không bị chặn nhầm với google.com', () => {
  const res = classifyMail({
    to: SECRET_TO,
    expectedTo: SECRET_TO,
    fromAddresses: ['alice@notgoogle.com'],
    headers: [],
    subject: 'Hỏi về Premium',
    text: 'Cho mình hỏi giá gói Premium.',
  });
  assert.equal(res.action, 'show');
  assert.equal(res.email, 'alice@notgoogle.com');
});

test('người thật hỏi về OTP không kèm mã thì hiện; kèm mã hoặc link bảo mật thì giấu', async () => {
  const normalOtpQuestion = await handleSupportMail(
    makeMessage(
      makeRawEmail({
        from: 'user1@gmail.com',
        messageId: '<otp-ask@gmail.com>',
        subject: 'Lỗi OTP',
        body: 'Mình không nhận được mã OTP khi đăng nhập.',
      })
    )
  );
  assert.equal(normalOtpQuestion.action, 'show');
  assert.equal(JSON.parse(calls[0].body.content).contentHidden, false);

  const leakyBodies = [
    { id: '<otp-1@gmail.com>', body: 'Mã OTP của mình là 123456 nhé', secret: '123456' },
    { id: '<otp-2@gmail.com>', body: 'Your verification code is G-654321', secret: '654321' },
    { id: '<otp-3@gmail.com>', body: 'OTP: 123 456', secret: '123 456' },
    {
      id: '<otp-4@gmail.com>',
      body: 'Click https://example.com/reset?token=supersecretvalue',
      secret: 'supersecretvalue',
    },
  ];

  for (const item of leakyBodies) {
    calls = [];
    const res = await handleSupportMail(
      makeMessage(
        makeRawEmail({
          from: 'user2@outlook.com',
          messageId: item.id,
          subject: 'Cần giúp đăng nhập',
          body: item.body,
        })
      )
    );
    assert.equal(res.action, 'hide');
    assert.equal(res.contentHidden, true);
    assert.equal(calls.length, 1);
    const savedJson = calls[0].body.content;
    assert.ok(!savedJson.includes(item.secret));
    const parsed = JSON.parse(savedJson);
    assert.equal(parsed.title, HIDDEN_MAIL_TITLE);
    assert.equal(parsed.description, '');
    assert.deepEqual(parsed.attachments, []);
    assert.equal(parsed.contentHidden, true);
  }
});

test('người dùng trả lời Re: [Spytify TKT-...] vẫn tạo ticket', async () => {
  const res = await handleSupportMail(
    makeMessage(
      makeRawEmail({
        from: 'reply@gmail.com',
        messageId: '<reply-1@gmail.com>',
        subject: 'Re: [Spytify TKT-ABC-1234] Lỗi âm thanh',
        body: 'Cảm ơn, vẫn còn bị rè ở tai nghe Bluetooth.',
      })
    )
  );
  assert.equal(res.action, 'show');
  assert.equal(calls.length, 1);
  const parsed = JSON.parse(calls[0].body.content);
  assert.equal(parsed.title, 'Re: [Spytify TKT-ABC-1234] Lỗi âm thanh');
});

test('mail chỉ có HTML chứa <script> chỉ lưu chữ thuần', async () => {
  const res = await handleSupportMail(
    makeMessage(
      makeRawEmail({
        from: 'htmluser@gmail.com',
        messageId: '<html-1@gmail.com>',
        subject: 'Báo lỗi giao diện',
        contentType: 'text/html; charset=utf-8',
        body: '<script>alert(1)</script><p>Xin chào</p><p>Mình bị lỗi nhỏ.</p>',
      })
    )
  );
  assert.equal(res.action, 'show');
  const parsed = JSON.parse(calls[0].body.content);
  assert.ok(!parsed.description.toLowerCase().includes('<script'));
  assert.ok(!parsed.description.includes('alert(1)'));
  assert.match(parsed.description, /Xin chào/);
  assert.match(parsed.description, /Mình bị lỗi nhỏ\./);
});

test('Supabase lỗi thì ném lỗi để Cloudflare thử lại', async () => {
  failFetch = true;
  await assert.rejects(
    () =>
      handleSupportMail(
        makeMessage(makeRawEmail({ messageId: '<fail-1@gmail.com>', body: 'Thử nghiệm lỗi lưu DB' }))
      ),
    /Failed to persist support mail ticket/
  );
});

test('bỏ qua mail vượt 10 MB mà không đọc message.raw hay gọi setReject', async () => {
  const msg = makeMessage(Buffer.from('ignored'), { rawSize: MAX_RAW_MAIL_BYTES + 1 });
  const res = await handleSupportMail(msg);
  assert.equal(res.action, 'skip');
  assert.equal(res.reason, 'raw_too_large');
  assert.equal(msg.readCount, 0);
  assert.equal(msg.rejected, false);
  assert.equal(calls.length, 0);
});
