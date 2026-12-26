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

/** Tên kênh dành cho người đã đăng nhập, kèm số giây trước khi cần lấy lại. */
export function realtimeTopicsFor(userId, nowSec = Date.now() / 1000) {
  const epoch = currentEpoch(nowSec);
  return {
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
