import {
  checkDistributedRateLimit,
  getSupabaseServerConfig,
  rateLimitAccountKey,
  sendJson,
} from './_security.js';

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const TOO_MANY = 'Bạn gửi mã hơi nhanh. Đợi khoảng 1 phút rồi thử lại.';

/**
 * Gửi mã OTP qua email bằng Supabase Auth.
 *
 * Vercel giới hạn số hàm trong thư mục api, nên /api/otp được vercel.json chuyển
 * vào account.js thay vì là một tệp riêng.
 */
export async function sendOtp(req, res, body, findProfile) {
  const email = String(body?.email || '').trim().toLowerCase();
  if (email.length > 160 || !EMAIL_RE.test(email)) {
    return sendJson(res, 400, { ok: false, error: 'Email không hợp lệ.' });
  }

  const emailKey = rateLimitAccountKey(email);
  const limits = [
    { bucket: 'otp_ip', limit: 3, windowMs: 60_000 },
    { bucket: 'otp_email_30s', key: emailKey, limit: 1, windowMs: 30_000 },
    { bucket: 'otp_email_hour', key: emailKey, limit: 5, windowMs: 60 * 60_000 },
  ];
  for (const limit of limits) {
    if (!(await checkDistributedRateLimit(req, res, { ...limit, failClosed: true, error: TOO_MANY }))) {
      return;
    }
  }

  if (body?.createUser === false && !(await findProfile(email))) {
    return sendJson(res, 404, { ok: false, error: 'Không tìm thấy tài khoản dùng email này.' });
  }

  const { url, anonKey } = getSupabaseServerConfig();
  try {
    const upstream = await fetch(`${url}/auth/v1/otp`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: anonKey },
      // Tài khoản Spytify đăng ký bằng mật khẩu có thể chưa có trong Supabase Auth,
      // nên phải cho phép tạo, nếu không Supabase từ chối gửi mã khôi phục.
      body: JSON.stringify({ email, create_user: true }),
      signal: AbortSignal.timeout(15_000),
    });
    if (upstream.ok) return sendJson(res, 200, { ok: true });

    const detail = await upstream.json().catch(() => null);
    const code = detail?.error_code || detail?.code || '';
    console.error('[otp] Supabase từ chối gửi mã:', upstream.status, code);
    if (upstream.status === 429) {
      const error =
        code === 'over_email_send_rate_limit'
          ? 'Hệ thống đã gửi hết số email cho phép. Thử lại sau ít phút.'
          : TOO_MANY;
      return sendJson(res, 429, { ok: false, error, code });
    }
    return sendJson(res, 502, { ok: false, error: 'Dịch vụ email không gửi được mã. Thử lại sau.', code });
  } catch (err) {
    console.error('[otp] Không gọi được Supabase:', err?.name);
    return sendJson(res, 502, { ok: false, error: 'Dịch vụ email không phản hồi. Thử lại sau.' });
  }
}
