// Xử lý mail chuyển tiếp từ spytifycorp@gmail.com qua Cloudflare Email Routing.
// Mọi lọc bảo mật chạy trước khi ghi vào Supabase; không ghi log tiêu đề, nội dung hay địa chỉ.
import crypto from 'node:crypto';
import PostalMime from 'postal-mime';
import { serviceFetch } from './_entitlements.js';

export const SUPPORT_TICKETS_ROOM_ID = 'spytify_support_tickets';
export const SUPPORT_MAIL_RECEIVER = 'spytifycorp@gmail.com';
export const MAX_RAW_MAIL_BYTES = 10 * 1024 * 1024; // 10 MB
export const MAX_MAIL_TICKETS_PER_HOUR = 60;
export const HIDDEN_MAIL_TITLE = 'Mail có thể chứa thông tin bảo mật';

const HOUR_MS = 60 * 60 * 1000;
const DEFAULT_RESEND_FROM = 'onboarding@resend.dev';

const BLOCKED_DOMAINS = [
  'google.com',
  'spytify.stream',
  'resend.dev',
  'resend.com',
  'supabase.com',
  'supabase.io',
  'cloudflare.com',
  'github.com',
  'vercel.com',
  'livekit.io',
  'discord.com',
  'facebookmail.com',
  'apple.com',
  'microsoft.com',
];

const BLOCKED_LOCAL_EXACT = new Set([
  'no-reply',
  'noreply',
  'no_reply',
  'do-not-reply',
  'donotreply',
  'do_not_reply',
  'mailer-daemon',
  'postmaster',
  'security',
  'notifications',
  'notification',
]);

const BLOCKED_LOCAL_VARIANT_RE =
  /(?:^|[-_.+])(no[-_]?reply|do[-_]?not[-_]?reply|mailer[-_]?daemon|postmaster)(?:$|[-_.+])/i;

const EMAIL_RE = /^[^\s@<>",;]+@[^\s@<>",;]+\.[^\s@<>",;]{2,}$/;

const SECURITY_KEYWORD_RE =
  /\b(?:otp|verification\s+code|verify\s+code|passcode|2fa|mfa|reset\s+password|password\s+reset|sign[- ]?in|login\s+code|security\s+code|one[- ]time\s+password|auth(?:entication)?\s+code|confirm(?:ation)?\s+code)\b|(?:mã\s+xác\s+minh|mã\s+xác\s+thực|mã\s+bảo\s+mật|mã\s+đăng\s+nhập|đặt\s+lại\s+mật\s+khẩu|khôi\s+phục\s+mật\s+khẩu|xác\s+minh\s+tài\s+khoản|đăng\s+nhập)/i;

const SECURITY_CODE_RE =
  /(?:^|[^\d])(?:G-)?(?:\d{4,8}|\d{3}[\s-]\d{3}|\d{4}[\s-]\d{4}|\d{2}[\s-]\d{2}[\s-]\d{2})(?!\d)/i;

const SECURITY_LINK_RE =
  /https?:\/\/[^\s"'<>]*(?:[?&#](?:token|code)=|\/(?:verify|recover|reset)(?:[/?#&]|$))/i;

const UNSAFE_LINE_RE = /[\u0000-\u001F\u007F\u202A-\u202E\u2066-\u2069\u200E\u200F\u061C]+/g;
const UNSAFE_BODY_RE = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u202A-\u202E\u2066-\u2069\u200E\u200F\u061C]+/g;

let mailTimestamps = [];

export function resetSupportMailRateLimitForTests() {
  mailTimestamps = [];
}

function consumeHourlySlot(now) {
  const cutoff = now - HOUR_MS;
  mailTimestamps = mailTimestamps.filter((ts) => ts > cutoff);
  if (mailTimestamps.length >= MAX_MAIL_TICKETS_PER_HOUR) return false;
  mailTimestamps.push(now);
  return true;
}

export function stripUnsafeChars(value, { multiline = false } = {}) {
  const raw = typeof value === 'string' ? value : '';
  if (multiline) {
    return raw.replace(/\r\n?/g, '\n').replace(UNSAFE_BODY_RE, '').trim();
  }
  return raw.replace(UNSAFE_LINE_RE, ' ').replace(/\s+/g, ' ').trim();
}

export function extractEmailAddress(raw) {
  if (typeof raw !== 'string') return '';
  const trimmed = raw.trim();
  const angleMatch = /<([^<>]+)>/.exec(trimmed);
  const candidate = (angleMatch ? angleMatch[1] : trimmed).trim().toLowerCase();
  return EMAIL_RE.test(candidate) ? candidate : '';
}

function isBlockedDomain(domain) {
  const host = String(domain || '').trim().toLowerCase().replace(/\.+$/, '');
  if (!host) return true;
  return BLOCKED_DOMAINS.some((blocked) => host === blocked || host.endsWith(`.${blocked}`));
}

function isBlockedLocalPart(localPart) {
  const local = String(localPart || '').trim().toLowerCase();
  if (!local) return true;
  return BLOCKED_LOCAL_EXACT.has(local) || BLOCKED_LOCAL_VARIANT_RE.test(local);
}

export function htmlToPlainText(html) {
  if (typeof html !== 'string' || !html.trim()) return '';
  const text = html
    .replace(/<!--[\s\S]*?-->/g, ' ')
    .replace(/<(script|style|head|noscript|iframe|object)\b[^>]*>[\s\S]*?<\/\1>/gi, ' ')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(p|div|li|tr|h[1-6]|blockquote|section|article)>/gi, '\n')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&#(\d+);/g, (_, code) => {
      const n = Number(code);
      return Number.isFinite(n) && n >= 32 && n <= 0x10ffff ? String.fromCodePoint(n) : ' ';
    })
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n[ \t]+/g, '\n')
    .replace(/[ \t]{2,}/g, ' ')
    .replace(/\n{3,}/g, '\n\n');
  return stripUnsafeChars(text, { multiline: true });
}

function normalizeHeaderMap(headers) {
  const map = new Map();
  if (!headers) return map;
  if (Array.isArray(headers)) {
    for (const item of headers) {
      const key = String(item?.key || item?.name || '').trim().toLowerCase();
      if (!key) continue;
      const val = String(item?.value ?? '').trim();
      const prev = map.get(key);
      map.set(key, prev ? `${prev}, ${val}` : val);
    }
    return map;
  }
  if (typeof headers.forEach === 'function') {
    headers.forEach((value, key) => {
      const k = String(key || '').trim().toLowerCase();
      if (k) map.set(k, String(value ?? '').trim());
    });
    return map;
  }
  if (typeof headers === 'object') {
    for (const [key, value] of Object.entries(headers)) {
      const k = String(key || '').trim().toLowerCase();
      if (k) map.set(k, String(value ?? '').trim());
    }
  }
  return map;
}

function splitHeaderAddresses(rawValue) {
  if (typeof rawValue !== 'string' || !rawValue.trim()) return [];
  const parts = [];
  let current = '';
  let inQuotes = false;
  for (let i = 0; i < rawValue.length; i += 1) {
    const ch = rawValue[i];
    if (ch === '"' && rawValue[i - 1] !== '\\') {
      inQuotes = !inQuotes;
      current += ch;
    } else if (ch === ',' && !inQuotes) {
      if (current.trim()) parts.push(current.trim());
      current = '';
    } else {
      current += ch;
    }
  }
  if (current.trim()) parts.push(current.trim());
  return parts;
}

function extractFromAddresses(parsed) {
  const fromHeaders = Array.isArray(parsed?.headers)
    ? parsed.headers.filter((h) => String(h?.key || '').trim().toLowerCase() === 'from')
    : [];
  if (fromHeaders.length > 1) return [];
  if (fromHeaders.length === 1) {
    const parts = splitHeaderAddresses(String(fromHeaders[0]?.value || ''));
    if (parts.length !== 1) return [];
  }
  const addr = extractEmailAddress(parsed?.from?.address || '');
  return addr ? [addr] : [];
}

/**
 * Phân loại mail: `skip` (bỏ qua, không ghi), `hide` (ghi ticket nhưng giấu nội dung), `show` (hiện thường).
 */
export function classifyMail({
  to,
  expectedTo,
  fromAddresses,
  headers,
  subject = '',
  text = '',
  attachmentNames = [],
  resendFromEmail = DEFAULT_RESEND_FROM,
} = {}) {
  const target = extractEmailAddress(String(expectedTo || ''));
  const actualTo = extractEmailAddress(String(to || ''));
  if (!target || !actualTo || actualTo !== target) {
    return { action: 'skip', reason: 'target_mismatch' };
  }

  if (!Array.isArray(fromAddresses) || fromAddresses.length !== 1) {
    return { action: 'skip', reason: 'invalid_from' };
  }
  const sender = extractEmailAddress(String(fromAddresses[0] || ''));
  if (!sender) {
    return { action: 'skip', reason: 'invalid_from' };
  }

  if (sender === SUPPORT_MAIL_RECEIVER) {
    return { action: 'skip', reason: 'self_sender' };
  }

  const resendSender = extractEmailAddress(String(resendFromEmail || DEFAULT_RESEND_FROM));
  if (resendSender && sender === resendSender) {
    return { action: 'skip', reason: 'resend_sender' };
  }

  const atIdx = sender.lastIndexOf('@');
  const localPart = sender.slice(0, atIdx);
  const domain = sender.slice(atIdx + 1);

  if (isBlockedDomain(domain)) {
    return { action: 'skip', reason: 'blocked_domain' };
  }
  if (isBlockedLocalPart(localPart)) {
    return { action: 'skip', reason: 'blocked_local' };
  }

  const headerMap = normalizeHeaderMap(headers);
  const autoSubmitted = (headerMap.get('auto-submitted') || '').toLowerCase();
  if (autoSubmitted && autoSubmitted !== 'no') {
    return { action: 'skip', reason: 'auto_submitted' };
  }
  if (headerMap.get('list-id') || headerMap.get('list-unsubscribe')) {
    return { action: 'skip', reason: 'mailing_list' };
  }
  const precedence = (headerMap.get('precedence') || '').toLowerCase();
  if (/^(bulk|list|junk)$/.test(precedence)) {
    return { action: 'skip', reason: 'automated_precedence' };
  }

  const combined = [subject, text, ...(Array.isArray(attachmentNames) ? attachmentNames : [])]
    .filter(Boolean)
    .join('\n');

  const hasKeywordAndCode = SECURITY_KEYWORD_RE.test(combined) && SECURITY_CODE_RE.test(combined);
  const hasSecurityLink = SECURITY_LINK_RE.test(combined);
  if (hasKeywordAndCode || hasSecurityLink) {
    return { action: 'hide', reason: 'sensitive_content', email: sender };
  }

  return { action: 'show', reason: 'ok', email: sender };
}

async function readRawMail(raw) {
  if (raw == null) return null;
  if (typeof raw === 'string') return raw;
  if (raw instanceof Uint8Array || raw instanceof ArrayBuffer) return raw;
  if (typeof raw.getReader === 'function') {
    const reader = raw.getReader();
    const chunks = [];
    let total = 0;
    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        if (!value) continue;
        const buf = value instanceof Uint8Array ? value : new Uint8Array(value);
        total += buf.byteLength;
        if (total > MAX_RAW_MAIL_BYTES) return null;
        chunks.push(buf);
      }
    } finally {
      reader.releaseLock();
    }
    const merged = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
      merged.set(chunk, offset);
      offset += chunk.byteLength;
    }
    return merged;
  }
  return null;
}

function sha256Hex(input) {
  return crypto.createHash('sha256').update(String(input)).digest('hex');
}

function buildMailRecordId({ messageId, email, date, subject, text }) {
  const cleanMsgId = stripUnsafeChars(messageId || '');
  const seed = cleanMsgId || `${email}\n${date || ''}\n${subject || ''}\n${text || ''}`;
  return `mail_${sha256Hex(seed).slice(0, 40)}`;
}

export async function handleSupportMail(message, { env = process.env, now = Date.now() } = {}) {
  const expectedTo = String(env?.SUPPORT_MAIL_ADDRESS || '').trim();
  const actualTo = String(message?.to || '').trim();
  if (!expectedTo || extractEmailAddress(actualTo) !== extractEmailAddress(expectedTo)) {
    console.log('[support-mail] skip: target_mismatch');
    return { action: 'skip', reason: 'target_mismatch' };
  }

  if (Number(message?.rawSize) > MAX_RAW_MAIL_BYTES) {
    console.log('[support-mail] skip: raw_too_large');
    return { action: 'skip', reason: 'raw_too_large' };
  }

  let parsed;
  try {
    const rawBytes = await readRawMail(message?.raw);
    if (!rawBytes) {
      console.log('[support-mail] skip: unreadable_raw');
      return { action: 'skip', reason: 'unreadable_raw' };
    }
    parsed = await PostalMime.parse(rawBytes);
  } catch {
    console.log('[support-mail] skip: parse_error');
    return { action: 'skip', reason: 'parse_error' };
  }

  const fromAddresses = extractFromAddresses(parsed);
  const rawSubject = stripUnsafeChars(parsed?.subject || '');
  const rawText = parsed?.text
    ? stripUnsafeChars(parsed.text, { multiline: true })
    : htmlToPlainText(parsed?.html || '');

  const rawAttachments = Array.isArray(parsed?.attachments) ? parsed.attachments : [];
  const cleanedAttachments = rawAttachments.map((att, idx) => {
    const cleanedName = stripUnsafeChars(att?.filename || '').slice(0, 120) || `attachment-${idx + 1}`;
    const sizeBytes =
      att?.content instanceof Uint8Array
        ? att.content.byteLength
        : att?.content instanceof ArrayBuffer
          ? att.content.byteLength
          : typeof att?.content === 'string'
            ? Buffer.byteLength(att.content)
            : 0;
    return {
      filename: cleanedName,
      mimeType: stripUnsafeChars(att?.mimeType || 'application/octet-stream').slice(0, 100),
      sizeBytes,
    };
  });

  const decision = classifyMail({
    to: actualTo,
    expectedTo,
    fromAddresses,
    headers: parsed?.headers,
    subject: rawSubject,
    text: rawText,
    attachmentNames: cleanedAttachments.map((a) => a.filename),
    resendFromEmail: env?.RESEND_FROM_EMAIL || DEFAULT_RESEND_FROM,
  });

  if (decision.action === 'skip') {
    console.log(`[support-mail] skip: ${decision.reason}`);
    return decision;
  }

  if (!consumeHourlySlot(now)) {
    console.log('[support-mail] skip: rate_limited');
    return { action: 'skip', reason: 'rate_limited' };
  }

  const email = decision.email;
  const contentHidden = decision.action === 'hide';
  const nowIso = new Date(now).toISOString();
  const recordId = buildMailRecordId({
    messageId: parsed?.messageId,
    email,
    date: parsed?.date,
    subject: rawSubject,
    text: rawText,
  });
  const ticketId = `TKT-${now.toString(36).toUpperCase()}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;

  const contentPayload = {
    ticketId,
    source: 'email',
    email,
    category: 'other',
    categoryLabel: 'Email',
    title: contentHidden ? HIDDEN_MAIL_TITLE : (rawSubject || '(Không có tiêu đề)').slice(0, 120),
    description: contentHidden ? '' : rawText.slice(0, 3000),
    attachments: contentHidden ? [] : cleanedAttachments,
    contentHidden,
    username: '',
    verifiedUserId: null,
    createdAt: nowIso,
  };

  const res = await serviceFetch('spytify_direct_messages?on_conflict=id', {
    method: 'POST',
    prefer: 'resolution=ignore-duplicates',
    body: {
      id: recordId,
      room_id: SUPPORT_TICKETS_ROOM_ID,
      sender_id: 'email_ticket',
      receiver_id: SUPPORT_MAIL_RECEIVER,
      sender_username: 'email',
      sender_display_name: email,
      sender_avatar: null,
      content: JSON.stringify(contentPayload),
      created_at: nowIso,
      sent_at: nowIso,
    },
  });

  if (!res.ok) {
    throw new Error(`Failed to persist support mail ticket (status ${res.status})`);
  }

  return { action: decision.action, id: recordId, ticketId, contentHidden };
}
