// Cửa vào của AI: kiểm tra đăng nhập, quyền dùng thử và số lượt, rồi mới chuyển sang
// Worker `spytify-ai` (thư mục ai/). Worker đó không có địa chỉ công khai.
import {
  applyCors,
  authenticateApiCaller,
  checkDistributedRateLimit,
  readJsonBody,
  resolveVerifiedSpytifyUserId,
  sendJson,
  verifyClientAttestation,
} from './_security.js';
import {
  aiUsageDay,
  consumeAiChat,
  loadEntitlements,
  readAiUsage,
  refundAiChat,
} from './_entitlements.js';

const MAX_BODY_BYTES = 64 * 1024;
const MAX_SONGS = 50;
const MAX_MESSAGES = 12;
const TIMEOUT_MS = { recommend: 5000, chat: 30000 };

// anhdangtutien và spytifycorp dùng AI ở mức Premium kể cả khi chưa được cấp gói.
// So bằng mã tài khoản vì tên thì đổi được.
const DEFAULT_TESTER_IDS = ['usr_ea9b7b2f6f64c38be1', 'usr_9481e0971887170122'];

let aiService = null;

/** worker.js đưa service binding vào đây, vì process.env chỉ chứa được chuỗi. */
export function setAiService(service) {
  aiService = service || null;
}

export function isAiTester(userId, env = process.env) {
  const raw = String(env?.SPYTIFY_AI_TESTER_IDS || '').trim();
  const ids = raw ? raw.split(',').map((id) => id.trim()) : DEFAULT_TESTER_IDS;
  return Boolean(userId) && ids.includes(userId);
}

export function estimateAiTokens(payload, reply) {
  const usage = reply?.usage;
  const total = Number(usage?.total_tokens ?? usage?.totalTokens);
  if (Number.isFinite(total) && total > 0) {
    return Math.max(1, Math.round(total));
  }
  const prompt = Number(usage?.prompt_tokens ?? usage?.input_tokens ?? 0);
  const completion = Number(usage?.completion_tokens ?? usage?.output_tokens ?? 0);
  if (prompt + completion > 0) {
    return Math.max(1, Math.round(prompt + completion));
  }
  const inputChars =
    1200 +
    (Array.isArray(payload?.messages)
      ? payload.messages.reduce((sum, m) => sum + String(m?.content || '').length, 0)
      : 0) +
    (Array.isArray(payload?.recent)
      ? payload.recent.reduce(
          (sum, s) => sum + String(s?.title || '').length + String(s?.artist || '').length + 6,
          0
        )
      : 0);
  const outputChars = reply ? JSON.stringify(reply).length : 0;
  return Math.max(50, Math.ceil((inputChars + outputChars) / 4));
}

function cleanText(value, limit) {
  return typeof value === 'string' ? value.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, limit) : '';
}

function cleanSongs(value) {
  if (!Array.isArray(value)) return [];
  return value
    .slice(0, MAX_SONGS)
    .map((song) => ({ title: cleanText(song?.title, 200), artist: cleanText(song?.artist, 200) }))
    .filter((song) => song.title && song.artist);
}

function buildRequest(body) {
  if (body?.action === 'recommend') {
    const seeds = cleanSongs(body.seeds);
    if (seeds.length === 0) return null;
    const limit = Math.max(1, Math.min(50, Math.floor(Number(body.limit)) || 20));
    return { name: 'recommend', payload: { seeds, exclude: cleanSongs(body.exclude), limit } };
  }
  if (body?.action === 'chat' && Array.isArray(body.messages)) {
    const messages = body.messages
      .slice(-MAX_MESSAGES)
      .filter((m) => m?.role === 'user' || m?.role === 'assistant')
      .map((m) => ({ role: m.role, content: cleanText(m.content, 1200) }))
      .filter((m) => m.content);
    if (messages.at(-1)?.role !== 'user') return null;
    return { name: 'chat', payload: { messages, recent: cleanSongs(body.recent) } };
  }
  return null;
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
  const attest = verifyClientAttestation(req, '/api/ai');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }
  res.setHeader('Cache-Control', 'no-store');

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }
  const userId = await resolveVerifiedSpytifyUserId(auth);
  let body;
  try {
    body = await readJsonBody(req, MAX_BODY_BYTES);
  } catch (err) {
    const tooLarge = err?.message === 'Payload too large';
    return sendJson(res, tooLarge ? 413 : 400, { ok: false, error: tooLarge ? 'Payload too large' : 'Invalid JSON body' });
  }
  if (!userId) {
    return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
  }
  const { aiSettings, entitlements } = await loadEntitlements(userId);
  const tester = isAiTester(userId) || aiSettings.testerIds.includes(userId);
  const dailyLimit =
    tester && !entitlements.isPremium && !entitlements.isSuspended
      ? Math.max(entitlements.aiDailyLimit, aiSettings.premiumDailyAiLimit)
      : entitlements.aiDailyLimit;
  const online = Boolean(aiService) && aiSettings.aiEnabled;
  const { day, resetsAt } = aiUsageDay();

  // App hỏi trước khi gửi tên bài, để tài khoản không có quyền thì không gửi gì.
  if (body?.action === 'status') {
    const usedToday = (await readAiUsage(userId)) ?? 0;
    return sendJson(res, 200, {
      ok: true,
      enabled: online && dailyLimit > 0,
      ...(!online ? { reason: 'AI_OFFLINE' } : dailyLimit === 0 && { reason: 'PREMIUM_REQUIRED' }),
      tier: entitlements.tier,
      unit: 'tokens',
      dailyLimit,
      usedToday,
      remainingToday: Math.max(0, dailyLimit - usedToday),
      resetsAt,
      premiumExpiresAt: entitlements.premiumExpiresAt,
      premiumLifetime: entitlements.premiumLifetime,
      maxScreenShareResolution: entitlements.maxScreenShareResolution,
      maxScreenShareFps: entitlements.maxScreenShareFps,
    });
  }
  if (dailyLimit === 0) {
    return sendJson(res, 403, { ok: false, code: 'PREMIUM_REQUIRED', error: 'Premium required' });
  }
  if (!online) {
    return sendJson(res, 503, { ok: false, code: 'AI_OFFLINE', error: 'AI is not available right now' });
  }

  const request = buildRequest(body);
  if (!request) {
    return sendJson(res, 400, { ok: false, error: 'Invalid AI request' });
  }

  // Đếm theo tài khoản, không theo địa chỉ mạng, nên đổi mạng không được thêm lượt.
  if (!(await checkDistributedRateLimit(req, res, { bucket: 'ai_min', limit: 30, windowMs: 60_000, key: userId }))) {
    return;
  }
  const counted = request.name === 'chat';
  if (counted) {
    // Kiểm tra hạn mức token trước khi gọi AI để không tốn Neurons khi đã hết hạn mức.
    const usedBefore = await readAiUsage(userId);
    if (usedBefore === null) {
      return sendJson(res, 503, { ok: false, error: 'Unable to check the daily AI limit' });
    }
    if (usedBefore >= dailyLimit) {
      return sendJson(res, 429, {
        ok: false,
        code: 'DAILY_LIMIT',
        error: 'Daily AI limit reached',
        unit: 'tokens',
        dailyLimit,
        usedToday: usedBefore,
        remainingToday: 0,
        resetsAt,
      });
    }
  }

  try {
    const answer = await aiService.fetch(`https://spytify-ai/${request.name}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(request.payload),
      signal: AbortSignal.timeout(TIMEOUT_MS[request.name]),
    });
    const reply = await answer.json();
    if (!answer.ok) {
      return sendJson(res, answer.status, reply);
    }
    let quota = {};
    if (counted) {
      const tokensUsed = estimateAiTokens(request.payload, reply);
      const used = await consumeAiChat(userId, dailyLimit, day, tokensUsed);
      if (used === null) {
        return sendJson(res, 503, { ok: false, error: 'Unable to check the daily AI limit' });
      }
      if (used < 0) {
        return sendJson(res, 429, {
          ok: false,
          code: 'DAILY_LIMIT',
          error: 'Daily AI limit reached',
          unit: 'tokens',
          dailyLimit,
          usedToday: dailyLimit,
          remainingToday: 0,
          resetsAt,
        });
      }
      quota = {
        unit: 'tokens',
        tokensUsed,
        dailyLimit,
        usedToday: used,
        remainingToday: Math.max(0, dailyLimit - used),
        resetsAt,
      };
    }
    return sendJson(res, answer.status, { ...reply, ...quota });
  } catch {
    return sendJson(res, 503, { ok: false, error: 'AI is unavailable' });
  }
}
