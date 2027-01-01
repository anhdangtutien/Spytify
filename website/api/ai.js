// Cửa vào của AI: kiểm tra đăng nhập, quyền dùng thử và hạn mức token, rồi mới chuyển sang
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
  DAY_MS,
  aiUsageDay,
  consumeAiTokens,
  loadEntitlements,
  readAiUsage,
  refundAiTokens,
  serviceFetch,
} from './_entitlements.js';

const MAX_BODY_BYTES = 64 * 1024;
const MAX_SONGS = 50;
const MAX_MESSAGES = 12;
// Trần số nguyên của Postgres, dùng khi phải ghi phần vượt dù đã hết hạn mức.
const NO_LIMIT = 2_147_483_647;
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

// Lời nhắc hệ thống của Vesper khoảng 700 token, tính cả khuôn tin nhắn.
const PROMPT_TOKENS = 700;
// Câu trả lời kèm album mẫu thường dưới mức này.
const REPLY_TOKENS = 500;
// Worker AI chỉ gửi cho mô hình 600 ký tự đầu của mỗi tin.
const MAX_SENT_CHARS = 600;
const MAX_MEMO_CHARS = 400;
const MAX_ALBUM_SONGS = 30;
// Album của Vesper: dài tối đa bao nhiêu, và các mức app đưa ra cho người dùng chọn.
const ALBUM_PLANS = {
  free: { max: 15, sizes: [12, 15] },
  premium: { max: MAX_ALBUM_SONGS, sizes: [15, 20, 30] },
};
// Worker AI cho mô hình xem chừng này bài của album gần nhất, còn lại chỉ để tránh lặp bài.
const SEEN_ALBUM_SONGS = 8;
// Sổ nhớ và gu nhạc do app gửi kèm. Worker AI cắt thêm lần nữa trước khi đưa cho mô hình.
const MAX_NOTES = 12;
const MAX_NOTE_CHARS = 40;
const MAX_TASTE_ALBUMS = 8;
const MAX_TASTE_ALBUM_SONGS = 15;
// Đoạn chat được chia sẻ: chỉ vài tin quanh câu được chấm, và tự xóa sau chừng này ngày.
const MAX_SHARED_MESSAGES = 4;
const SHARED_DAYS = 180;
const MAX_FORGET_IDS = 100;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

function notesLength({ known, taste }) {
  return (known ? JSON.stringify(known).length : 0) + (taste ? JSON.stringify(taste).length : 0);
}

/** Ước lượng để giữ chỗ trước khi gọi AI. `recent` không gửi cho mô hình nên không tính. */
export function estimateAiTokens(payload) {
  const chars = payload.messages.reduce((sum, m) => sum + Math.min(m.content.length, MAX_SENT_CHARS), 0);
  const album = payload.messages.findLast((m) => m.album)?.album;
  const extra = (payload.memo?.length ?? 0) + notesLength(payload) + (album ? JSON.stringify(album.tracks.slice(0, SEEN_ALBUM_SONGS)).length : 0);
  return PROMPT_TOKENS + REPLY_TOKENS + Math.ceil((chars + extra) / 3);
}

/** Số token thật do mô hình báo về, null khi không có. */
export function reportedAiTokens(reply) {
  const usage = reply?.usage;
  const total = Number(usage?.total_tokens) || Number(usage?.prompt_tokens) + Number(usage?.completion_tokens);
  return Number.isFinite(total) && total > 0 ? Math.round(total) : null;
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

/** Album Vesper đã đưa ở tin trước, để hiểu được "thêm nữa" hay "nhanh hơn". */
function cleanAlbum(value) {
  const title = cleanText(value?.title, 100);
  return title ? { title, tracks: cleanSongs(value.tracks).slice(0, MAX_ALBUM_SONGS) } : null;
}

function cleanNotes(value) {
  if (!Array.isArray(value)) return [];
  return value.slice(0, MAX_NOTES).map((note) => cleanText(note, MAX_NOTE_CHARS)).filter(Boolean);
}

/** Sổ nhớ nằm trên máy người dùng. Ở đây chỉ chuyển tiếp, không lưu. */
function cleanNotebook(body) {
  const { known, taste } = body;
  return {
    ...(body.remember === true && {
      remember: true,
      known: { name: cleanText(known?.name, MAX_NOTE_CHARS), likes: cleanNotes(known?.likes), dislikes: cleanNotes(known?.dislikes) },
    }),
    ...(taste && typeof taste === 'object' && {
      taste: {
        artists: cleanNotes(taste.artists),
        albums: (Array.isArray(taste.albums) ? taste.albums : [])
          .slice(0, MAX_TASTE_ALBUMS)
          .map((album) => ({
            title: cleanText(album?.title, MAX_NOTE_CHARS),
            songs: Math.max(0, Math.min(100_000, Math.floor(Number(album?.songs)) || 0)),
            tracks: cleanSongs(album?.tracks).slice(0, MAX_TASTE_ALBUM_SONGS),
          }))
          .filter((album) => album.title),
      },
    }),
  };
}

function cleanMessages(value, limit) {
  return value
    .slice(-limit)
    .filter((m) => m?.role === 'user' || m?.role === 'assistant')
    .map((m) => ({ role: m.role, content: cleanText(m.content, 1200) }))
    .filter((m) => m.content);
}

/**
 * Người dùng chấm một câu trả lời và đồng ý chia sẻ vài tin quanh nó. Worker AI xóa tên và thông
 * tin liên hệ trước, rồi mới lưu, không kèm tài khoản. `id` do app tự tạo ngẫu nhiên, nhờ vậy chỉ
 * máy đó mới đổi hay xóa được đoạn đã gửi.
 */
async function saveFeedback(body) {
  if (!UUID.test(body.id) || typeof body.good !== 'boolean' || !Array.isArray(body.messages)) return { status: 400 };
  const messages = cleanMessages(body.messages, MAX_SHARED_MESSAGES);
  if (messages.at(-1)?.role !== 'assistant') return { status: 400 };
  let clean;
  try {
    const res = await aiService.fetch('https://spytify-ai/scrub', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ messages, name: cleanText(body.name, MAX_NOTE_CHARS) }),
      signal: AbortSignal.timeout(TIMEOUT_MS.recommend),
    });
    const scrubbed = await res.json();
    // Worker AI bản cũ chưa có `/scrub`. Chưa xóa được thông tin riêng thì không lưu.
    if (!res.ok || !('messages' in scrubbed)) return { status: 503 };
    clean = scrubbed.messages;
  } catch {
    return { status: 503 };
  }
  // Đoạn nói chuyện nguy cấp thì không giữ lại.
  if (!Array.isArray(clean)) return { status: 200, saved: false };
  const expired = new Date(Date.now() - SHARED_DAYS * DAY_MS).toISOString();
  const [saved] = await Promise.all([
    serviceFetch('spytify_vesper_feedback?on_conflict=id', {
      method: 'POST',
      prefer: 'resolution=merge-duplicates,return=minimal',
      body: { id: body.id, good: body.good, messages: clean },
    }),
    serviceFetch(`spytify_vesper_feedback?created_at=lt.${expired}`, { method: 'DELETE', prefer: 'return=minimal' }),
  ]);
  return saved.ok ? { status: 200, saved: true } : { status: 503 };
}

async function forgetFeedback(body) {
  const ids = Array.isArray(body.ids) ? body.ids.filter((id) => UUID.test(id)).slice(0, MAX_FORGET_IDS) : [];
  if (ids.length === 0) return { status: 400 };
  const res = await serviceFetch(`spytify_vesper_feedback?id=in.(${ids.join(',')})`, { method: 'DELETE', prefer: 'return=minimal' });
  return { status: res.ok ? 200 : 503 };
}

function sendFeedbackResult(res, { status, ...rest }) {
  const ok = status === 200;
  return sendJson(res, status, { ok, ...rest, ...(!ok && { error: status === 400 ? 'Invalid feedback' : 'Unable to reach feedback storage' }) });
}

const EFFORTS = ['low', 'medium', 'high'];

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
      .map((m) => {
        const album = m.role === 'assistant' ? cleanAlbum(m.album) : null;
        return { role: m.role, content: cleanText(m.content, 1200), ...(album && { album }) };
      })
      .filter((m) => m.content);
    if (messages.at(-1)?.role !== 'user') return null;
    const memo = cleanText(body.memo, MAX_MEMO_CHARS);
    const effort = EFFORTS.includes(body.effort) ? body.effort : 'low';
    return { name: 'chat', payload: { messages, ...(memo && { memo }), recent: cleanSongs(body.recent), effort, ...cleanNotebook(body) } };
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
  // Gu nhạc và album là quyền lợi Premium. Tên và sở thích thì tài khoản nào cũng có.
  const tasteAllowed = entitlements.isPremium || (tester && !entitlements.isSuspended);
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
      tasteAllowed,
    });
  }
  const limited = async () =>
    !(await checkDistributedRateLimit(req, res, { bucket: 'ai_min', limit: 30, windowMs: 60_000, key: userId }));
  // Xóa đoạn đã chia sẻ thì lúc nào cũng được, kể cả khi AI tắt hay tài khoản hết quyền.
  if (body?.action === 'forget_feedback') {
    if (await limited()) return;
    return sendFeedbackResult(res, await forgetFeedback(body));
  }
  if (dailyLimit === 0) {
    return sendJson(res, 403, { ok: false, code: 'PREMIUM_REQUIRED', error: 'Premium required' });
  }
  if (!online) {
    return sendJson(res, 503, { ok: false, code: 'AI_OFFLINE', error: 'AI is not available right now' });
  }

  // Chấm câu trả lời không tốn token.
  if (body?.action === 'feedback') {
    if (await limited()) return;
    return sendFeedbackResult(res, await saveFeedback(body));
  }

  const request = buildRequest(body);
  if (request && !tasteAllowed) delete request.payload.taste;
  // Gói do máy chủ quyết định, app gửi số nào lên cũng bỏ qua.
  const albumPlan = tasteAllowed ? ALBUM_PLANS.premium : ALBUM_PLANS.free;
  if (request?.name === 'chat') request.payload.albumMax = albumPlan.max;
  if (!request) {
    return sendJson(res, 400, { ok: false, error: 'Invalid AI request' });
  }

  // Đếm theo tài khoản, không theo địa chỉ mạng, nên đổi mạng không được thêm lượt.
  if (await limited()) return;
  const counted = request.name === 'chat';
  const limitReached = (usedToday) =>
    sendJson(res, 429, {
      ok: false,
      code: 'DAILY_LIMIT',
      error: 'Daily AI limit reached',
      unit: 'tokens',
      dailyLimit,
      usedToday,
      remainingToday: 0,
      resetsAt,
    });
  // Giữ chỗ trước khi gọi AI, để gửi nhiều tin cùng lúc không vượt hạn mức.
  // Tin cuối trong ngày được phép vượt một chút, vì chưa biết trước nó tốn bao nhiêu.
  const reserved = counted ? estimateAiTokens(request.payload) : 0;
  let used = 0;
  if (counted) {
    used = await consumeAiTokens(userId, dailyLimit, day, reserved);
    if (used === null) {
      return sendJson(res, 503, { ok: false, error: 'Unable to check the daily AI limit' });
    }
    if (used < 0) return limitReached(dailyLimit);
  }

  let answer;
  let reply;
  try {
    answer = await aiService.fetch(`https://spytify-ai/${request.name}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(request.payload),
      signal: AbortSignal.timeout(TIMEOUT_MS[request.name]),
    });
    reply = await answer.json();
  } catch {
    if (counted) await refundAiTokens(userId, day, reserved);
    return sendJson(res, 503, { ok: false, error: 'AI is unavailable' });
  }
  if (!answer.ok) {
    if (counted) await refundAiTokens(userId, day, reserved);
    return sendJson(res, answer.status, reply);
  }
  if (!counted) return sendJson(res, answer.status, reply);

  // Chỉnh phần giữ chỗ về số thật. Không chỉnh được thì vẫn trả lời, vì người dùng đã bị trừ rồi.
  const actual = reportedAiTokens(reply);
  const tokensUsed = actual ?? reserved;
  if (tokensUsed > reserved) {
    await consumeAiTokens(userId, NO_LIMIT, day, tokensUsed - reserved);
  } else if (tokensUsed < reserved) {
    await refundAiTokens(userId, day, reserved - tokensUsed);
  }
  const usedToday = Math.max(0, used - reserved + tokensUsed);
  const { usage: _usage, pickSize, ...shown } = reply;
  return sendJson(res, answer.status, {
    ...shown,
    tasteAllowed,
    ...(pickSize && { albumSizes: albumPlan.sizes }),
    ...(!tasteAllowed && reply.album && { premiumAlbumSongs: ALBUM_PLANS.premium.max }),
    unit: 'tokens',
    tokensUsed,
    tokensEstimated: actual === null,
    dailyLimit,
    usedToday,
    remainingToday: Math.max(0, dailyLimit - usedToday),
    resetsAt,
  });
}
