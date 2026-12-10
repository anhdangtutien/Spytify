import crypto from 'node:crypto';
import {
  applyCors,
  authenticateApiCaller,
  buildSupabaseRestHeaders,
  checkDistributedRateLimit,
  getSupabaseServerConfig,
  readJsonBody,
  resolveVerifiedSpytifyUserId,
  sendJson,
  verifyClientAttestation,
} from './_security.js';

const MAX_BODY_BYTES = 3 * 1024 * 1024;
const MAX_TICKET_ATTACHMENTS = 3;
const MAX_SINGLE_ATTACHMENT_BYTES = 900 * 1024;
const MAX_TOTAL_ATTACHMENT_BYTES = Math.floor(2.2 * 1024 * 1024);
const SAFE_IMAGE_DATA_URL_RE = /^data:image\/(png|jpeg|jpg|webp|gif);base64,([A-Za-z0-9+/=]+)$/;
const SUPPORT_TICKETS_ROOM_ID = 'spytify_support_tickets';
const DEFAULT_SUPPORT_TO_EMAIL = 'spytifycorp@gmail.com';
const DEFAULT_RESEND_FROM_EMAIL = 'Spytify Support <onboarding@resend.dev>';

const ALLOWED_CATEGORIES = new Set(['bug', 'security', 'account', 'feature', 'other']);
const CATEGORY_LABELS = {
  bug: 'Lỗi ứng dụng',
  security: 'Bảo mật',
  account: 'Tài khoản / OTP',
  feature: 'Đề xuất tính năng',
  other: 'Khác',
};

export function escapeHtml(raw) {
  return String(raw ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export function sanitizeTicketAttachments(raw) {
  if (raw === undefined || raw === null) {
    return { ok: true, attachments: [] };
  }
  if (!Array.isArray(raw)) {
    return { ok: false, error: 'Danh sách ảnh đính kèm không hợp lệ.' };
  }
  if (raw.length > MAX_TICKET_ATTACHMENTS) {
    return { ok: false, error: `Chỉ hỗ trợ tối đa ${MAX_TICKET_ATTACHMENTS} ảnh đính kèm.` };
  }

  const attachments = [];
  let totalBytes = 0;

  for (let i = 0; i < raw.length; i += 1) {
    const item = raw[i];
    if (!item || typeof item !== 'object' || Array.isArray(item)) {
      return { ok: false, error: 'Ảnh đính kèm không hợp lệ.' };
    }
    const rawDataUrl = typeof item.dataUrl === 'string' ? item.dataUrl.trim() : '';
    const match = SAFE_IMAGE_DATA_URL_RE.exec(rawDataUrl);
    if (!match) {
      return { ok: false, error: 'Chỉ hỗ trợ ảnh PNG, JPG, WEBP hoặc GIF.' };
    }

    const rawExt = match[1].toLowerCase();
    const ext = rawExt === 'jpeg' || rawExt === 'jpg' ? 'jpg' : rawExt;
    const mimeType = ext === 'jpg' ? 'image/jpeg' : `image/${ext}`;
    const base64 = match[2];
    const padding = base64.endsWith('==') ? 2 : base64.endsWith('=') ? 1 : 0;
    const sizeBytes = Math.max(0, Math.floor((base64.length * 3) / 4) - padding);

    if (sizeBytes <= 0 || sizeBytes > MAX_SINGLE_ATTACHMENT_BYTES) {
      return {
        ok: false,
        error: `Mỗi ảnh đính kèm không được vượt quá ${Math.round(MAX_SINGLE_ATTACHMENT_BYTES / 1024)} KB.`,
      };
    }
    totalBytes += sizeBytes;
    if (totalBytes > MAX_TOTAL_ATTACHMENT_BYTES) {
      return { ok: false, error: 'Tổng dung lượng ảnh đính kèm vượt quá giới hạn 2.2 MB.' };
    }

    const rawName = typeof item.name === 'string' ? item.name.trim() : '';
    const cleanedName = rawName.replace(/[^a-zA-Z0-9._-]/g, '_').slice(0, 80);
    const filename =
      cleanedName && /\.[a-zA-Z0-9]{2,5}$/.test(cleanedName)
        ? cleanedName
        : `screenshot-${i + 1}.${ext}`;

    attachments.push({
      filename,
      mimeType,
      contentBase64: base64,
      sizeBytes,
    });
  }

  return { ok: true, attachments };
}

export function validateTicketPayload(body) {
  const email = typeof body?.email === 'string' ? body.email.trim().toLowerCase() : '';
  if (!email || email.length > 160 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return { ok: false, error: 'Email người gửi không hợp lệ.' };
  }

  const rawCategory = typeof body?.category === 'string' ? body.category.trim().toLowerCase() : 'bug';
  const category = ALLOWED_CATEGORIES.has(rawCategory) ? rawCategory : 'bug';

  const title = typeof body?.title === 'string' ? body.title.replace(/\s+/g, ' ').trim() : '';
  if (title.length < 4 || title.length > 120) {
    return { ok: false, error: 'Tiêu đề cần từ 4 đến 120 ký tự.' };
  }

  const description = typeof body?.description === 'string' ? body.description.trim() : '';
  if (description.length < 10 || description.length > 3000) {
    return { ok: false, error: 'Nội dung chi tiết cần từ 10 đến 3000 ký tự.' };
  }

  const attCheck = sanitizeTicketAttachments(body?.attachments);
  if (!attCheck.ok) {
    return { ok: false, error: attCheck.error };
  }

  const appVersion =
    typeof body?.appVersion === 'string' ? body.appVersion.trim().slice(0, 32) : 'unknown';
  const platform =
    typeof body?.platform === 'string' ? body.platform.trim().slice(0, 120) : 'unknown';
  const username =
    typeof body?.username === 'string' ? body.username.trim().slice(0, 64) : '';

  return {
    ok: true,
    value: {
      email,
      category,
      categoryLabel: CATEGORY_LABELS[category] || CATEGORY_LABELS.bug,
      title,
      description,
      attachments: attCheck.attachments,
      appVersion,
      platform,
      username,
    },
  };
}

async function archiveTicketToSupabase(record) {
  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const { url } = getSupabaseServerConfig();
  if (!serviceRoleKey || !url) return false;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 7000);
  try {
    const res = await fetch(`${url}/rest/v1/spytify_direct_messages`, {
      method: 'POST',
      headers: buildSupabaseRestHeaders(serviceRoleKey, {
        'Content-Type': 'application/json',
      }),
      body: JSON.stringify(record),
      signal: controller.signal,
    });
    return Boolean(res.ok);
  } catch {
    return false;
  } finally {
    clearTimeout(timer);
  }
}

async function sendTicketViaResend({
  ticketId,
  ticket,
  verifiedUserId,
  supportToEmail,
  nowIso,
}) {
  const apiKey = process.env.RESEND_API_KEY?.trim();
  if (!apiKey) {
    return { sent: false, error: 'RESEND_API_KEY not configured' };
  }

  const fromEmail =
    String(process.env.RESEND_FROM_EMAIL || DEFAULT_RESEND_FROM_EMAIL).trim() ||
    DEFAULT_RESEND_FROM_EMAIL;

  const attachmentLines =
    Array.isArray(ticket.attachments) && ticket.attachments.length > 0
      ? [
          '',
          `--- ẢNH ĐÍNH KÈM (${ticket.attachments.length}) ---`,
          ...ticket.attachments.map(
            (att, idx) => `${idx + 1}. ${att.filename} (${Math.max(1, Math.round(att.sizeBytes / 1024))} KB)`
          ),
        ]
      : [];

  const subject = `[Spytify ${ticketId}] [${ticket.categoryLabel}] ${ticket.title}`;
  const text = [
    `Ticket ID: ${ticketId}`,
    `Phân loại: ${ticket.categoryLabel} (${ticket.category})`,
    `Email người gửi: ${ticket.email}`,
    `Tài khoản: ${ticket.username ? `@${ticket.username}` : 'Khách'}${verifiedUserId ? ` (${verifiedUserId})` : ''}`,
    `Phiên bản: ${ticket.appVersion}`,
    `Thiết bị: ${ticket.platform}`,
    `Thời gian: ${nowIso}`,
    '',
    '--- TIÊU ĐỀ ---',
    ticket.title,
    '',
    '--- NỘI DUNG ---',
    ticket.description,
    ...attachmentLines,
  ].join('\n');

  const attachmentHtml =
    Array.isArray(ticket.attachments) && ticket.attachments.length > 0
      ? `
      <div style="margin-top:14px;background:#18181b;border:1px solid #27272a;border-radius:8px;padding:10px 14px;">
        <div style="font-size:12px;font-weight:600;color:#ffffff;margin-bottom:6px;">Ảnh đính kèm (${ticket.attachments.length})</div>
        <ul style="margin:0;padding-left:18px;font-size:12px;color:#d4d4d8;">
          ${ticket.attachments
            .map(
              (att) =>
                `<li>${escapeHtml(att.filename)} (${Math.max(1, Math.round(att.sizeBytes / 1024))} KB)</li>`
            )
            .join('')}
        </ul>
      </div>`
      : '';

  const html = `
    <div style="font-family:Inter,Segoe UI,Arial,sans-serif;max-width:620px;margin:0 auto;padding:20px;background:#0f1014;color:#f4f4f5;border-radius:12px;border:1px solid #27272a;">
      <div style="display:flex;align-items:center;justify-content:space-between;border-bottom:1px solid #27272a;padding-bottom:12px;margin-bottom:16px;">
        <h2 style="margin:0;font-size:16px;color:#ffffff;">Spytify Support Ticket</h2>
        <span style="font-family:monospace;font-size:12px;background:#ff2a55;color:#ffffff;padding:3px 8px;border-radius:6px;">${escapeHtml(ticketId)}</span>
      </div>
      <table style="width:100%;border-collapse:collapse;font-size:13px;margin-bottom:16px;">
        <tr><td style="padding:4px 0;color:#a1a1aa;width:140px;">Phân loại:</td><td style="padding:4px 0;color:#ffffff;font-weight:600;">${escapeHtml(ticket.categoryLabel)}</td></tr>
        <tr><td style="padding:4px 0;color:#a1a1aa;">Email người gửi:</td><td style="padding:4px 0;color:#38bdf8;">${escapeHtml(ticket.email)}</td></tr>
        <tr><td style="padding:4px 0;color:#a1a1aa;">Tài khoản:</td><td style="padding:4px 0;color:#e4e4e7;">${escapeHtml(ticket.username ? `@${ticket.username}` : 'Khách')}${verifiedUserId ? ` (${escapeHtml(verifiedUserId)})` : ''}</td></tr>
        <tr><td style="padding:4px 0;color:#a1a1aa;">Phiên bản:</td><td style="padding:4px 0;color:#e4e4e7;">${escapeHtml(ticket.appVersion)}</td></tr>
        <tr><td style="padding:4px 0;color:#a1a1aa;">Thiết bị:</td><td style="padding:4px 0;color:#a1a1aa;font-size:12px;">${escapeHtml(ticket.platform)}</td></tr>
        <tr><td style="padding:4px 0;color:#a1a1aa;">Thời gian:</td><td style="padding:4px 0;color:#a1a1aa;font-size:12px;">${escapeHtml(nowIso)}</td></tr>
      </table>
      <div style="background:#18181b;border:1px solid #27272a;border-radius:8px;padding:12px 14px;">
        <div style="font-size:14px;font-weight:600;color:#ffffff;margin-bottom:8px;">${escapeHtml(ticket.title)}</div>
        <div style="font-size:13px;line-height:1.6;color:#d4d4d8;white-space:pre-wrap;">${escapeHtml(ticket.description)}</div>
      </div>${attachmentHtml}
    </div>
  `;

  const resendBody = {
    from: fromEmail,
    to: [supportToEmail],
    reply_to: ticket.email,
    subject,
    text,
    html,
    ...(Array.isArray(ticket.attachments) && ticket.attachments.length > 0
      ? {
          attachments: ticket.attachments.map((att) => ({
            filename: att.filename,
            content: att.contentBase64,
            content_type: att.mimeType,
          })),
        }
      : {}),
  };

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 12000);
  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(resendBody),
      signal: controller.signal,
    });
    if (res.ok) {
      return { sent: true, error: null };
    }
    const errText = await res.text().catch(() => '');
    return { sent: false, error: errText.slice(0, 200) || `HTTP ${res.status}` };
  } catch (err) {
    return { sent: false, error: err?.message || 'Resend request failed' };
  } finally {
    clearTimeout(timer);
  }
}

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization, x-spytify-client-ts, x-spytify-client-sig',
  });
  if (cors.handled) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  const attest = verifyClientAttestation(req, '/api/support-ticket');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  if (!(await checkDistributedRateLimit(req, res, { bucket: 'support_ticket', limit: 3, windowMs: 10 * 60_000 }))) {
    return;
  }

  let body;
  try {
    body = await readJsonBody(req, MAX_BODY_BYTES);
  } catch (err) {
    const isTooLarge = err?.message === 'Payload too large';
    return sendJson(res, isTooLarge ? 413 : 400, {
      ok: false,
      error: isTooLarge ? 'Request body too large' : 'Invalid JSON body',
    });
  }

  const parsed = validateTicketPayload(body);
  if (!parsed.ok) {
    return sendJson(res, 400, { ok: false, error: parsed.error });
  }

  const ticket = parsed.value;
  let verifiedUserId = '';
  const rawAuth = req?.headers?.authorization || req?.headers?.Authorization;
  if (typeof rawAuth === 'string' && /^Bearer\s+.+/i.test(rawAuth.trim())) {
    try {
      const auth = await authenticateApiCaller(req);
      if (auth.ok) {
        verifiedUserId = (await resolveVerifiedSpytifyUserId(auth)) || '';
      }
    } catch {}
  }

  const supportToEmail =
    String(process.env.SUPPORT_TO_EMAIL || DEFAULT_SUPPORT_TO_EMAIL).trim() ||
    DEFAULT_SUPPORT_TO_EMAIL;
  const nowIso = new Date().toISOString();
  const ticketId = `TKT-${Date.now().toString(36).toUpperCase()}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
  const recordId = `tkt_${Date.now()}_${crypto.randomBytes(3).toString('hex')}`;

  const [saved, emailResult] = await Promise.all([
    archiveTicketToSupabase({
      id: recordId,
      room_id: SUPPORT_TICKETS_ROOM_ID,
      sender_id: verifiedUserId || 'guest_ticket',
      receiver_id: supportToEmail,
      sender_username: ticket.username || 'guest',
      sender_display_name: ticket.email,
      sender_avatar: null,
      content: JSON.stringify({
        ticketId,
        email: ticket.email,
        category: ticket.category,
        categoryLabel: ticket.categoryLabel,
        title: ticket.title,
        description: ticket.description,
        attachments: ticket.attachments.map(({ filename, mimeType, sizeBytes }) => ({
          filename,
          mimeType,
          sizeBytes,
        })),
        appVersion: ticket.appVersion,
        platform: ticket.platform,
        username: ticket.username,
        verifiedUserId: verifiedUserId || null,
        createdAt: nowIso,
      }),
      created_at: nowIso,
      sent_at: nowIso,
    }),
    sendTicketViaResend({
      ticketId,
      ticket,
      verifiedUserId,
      supportToEmail,
      nowIso,
    }),
  ]);

  if (!saved && !emailResult.sent) {
    return sendJson(res, 503, {
      ok: false,
      error: 'Support service unavailable',
      supportEmail: supportToEmail,
    });
  }

  res.setHeader('Cache-Control', 'no-store');
  return sendJson(res, 200, {
    ok: true,
    ticketId,
    saved,
    emailSent: emailResult.sent,
    supportEmail: supportToEmail,
    ...(emailResult.error ? { emailWarning: emailResult.error } : {}),
  });
}
