import crypto from 'node:crypto';

import { buildSupabaseRestHeaders, getSessionSecret, getSupabaseServerConfig } from './_security.js';

const INBOX_EPOCH_SEC = 24 * 3600;

function secretTopic(prefix, label) {
  const secret = getSessionSecret();
  if (!secret) return '';
  const digest = crypto.createHmac('sha256', secret).update(`spytify_realtime_v1:${label}`).digest('hex');
  return `${prefix}_${digest.slice(0, 40)}`;
}

/** Kênh nhận riêng của một người. Tên kênh đổi mỗi ngày và chỉ máy chủ tính được. */
export function inboxTopic(userId, epoch = currentEpoch()) {
  return secretTopic('spytify_inbox', `inbox:${epoch}:${userId}`);
}

export function presenceTopic() {
  return secretTopic('spytify_presence', 'presence');
}

function currentEpoch(nowSec = Date.now() / 1000) {
  return Math.floor(nowSec / INBOX_EPOCH_SEC);
}

/** Khóa ký giấy chứng nhận, suy ra từ bí mật của máy chủ nên không cần lưu riêng. */
function presenceSigningKey() {
  const seed = crypto
    .createHmac('sha256', getSessionSecret())
    .update('spytify_realtime_v1:presence_signing')
    .digest();
  const pkcs8Header = Buffer.from('302e020100300506032b657004220420', 'hex');
  return crypto.createPrivateKey({
    key: Buffer.concat([pkcs8Header, seed]),
    format: 'der',
    type: 'pkcs8',
  });
}

/**
 * Giấy chứng nhận khóa tạm của một máy thuộc về người đang đăng nhập.
 * App khác dùng nó để kiểm tra trạng thái trực tuyến, xem core/src/presence_identity.rs.
 */
export function presenceCertificate(profile, publicKey, expMs) {
  const key = typeof publicKey === 'string' ? publicKey : '';
  if (Buffer.from(key, 'base64').length !== 32 || !getSessionSecret()) return null;
  const signingKey = presenceSigningKey();
  const payload = Buffer.from(
    JSON.stringify({
      sub: profile.id,
      username: profile.username || '',
      display_name: profile.display_name || profile.username || '',
      key,
      exp_ms: expMs,
    })
  ).toString('base64url');
  const signature = crypto.sign(null, Buffer.from(`spytify_presence_cert_v1:${payload}`), signingKey);
  return {
    certificate: `${payload}.${signature.toString('base64url')}`,
    serverKey: crypto
      .createPublicKey(signingKey)
      .export({ format: 'der', type: 'spki' })
      .subarray(-32)
      .toString('base64'),
  };
}

/** Tên kênh dành cho người đã đăng nhập, kèm số giây trước khi cần lấy lại. */
export function realtimeTopicsFor(profile, publicKey, nowSec = Date.now() / 1000) {
  const userId = profile.id;
  const epoch = currentEpoch(nowSec);
  // App đổi sang kênh mới trong giờ đầu của ngày sau, nên giấy còn hạn thêm 3 giờ.
  const expMs = ((epoch + 1) * INBOX_EPOCH_SEC + 3 * 3600) * 1000;
  return {
    ...presenceCertificate(profile, publicKey, expMs),
    serverNowMs: Math.floor(nowSec * 1000),
    inbox: inboxTopic(userId, epoch),
    presence: presenceTopic(),
    refreshInSec: Math.ceil((epoch + 1) * INBOX_EPOCH_SEC - nowSec),
  };
}

/**
 * Gửi một sự kiện vào kênh riêng của người nhận. Gửi cả kênh của hôm trước,
 * vì người nhận có thể chưa kịp chuyển sang kênh mới.
 */
export async function sendToInbox(userId, event, payload) {
  const { url, restKey } = getSupabaseServerConfig();
  const epoch = currentEpoch();
  const topics = [inboxTopic(userId, epoch), inboxTopic(userId, epoch - 1)].filter(Boolean);
  if (!url || !restKey || topics.length === 0) return false;
  try {
    const res = await fetch(`${url}/realtime/v1/api/broadcast`, {
      method: 'POST',
      headers: buildSupabaseRestHeaders(restKey, { 'Content-Type': 'application/json' }),
      body: JSON.stringify({
        messages: topics.map((topic) => ({ topic, event, payload, private: false })),
      }),
      signal: AbortSignal.timeout(4000),
    });
    return res.ok;
  } catch {
    return false;
  }
}
