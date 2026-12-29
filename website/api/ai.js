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

const MAX_BODY_BYTES = 64 * 1024;
const MAX_SONGS = 50;
const MAX_MESSAGES = 12;
const DAY_MS = 24 * 60 * 60 * 1000;
const CHAT_PER_DAY = 100;
const TIMEOUT_MS = { recommend: 5000, chat: 30000 };

// Giai đoạn thử: anhdangtutien và spytifycorp. So bằng mã tài khoản vì tên thì đổi được.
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
  // App hỏi trước khi gửi tên bài, để tài khoản không dùng thử thì không gửi gì.
  if (body?.action === 'status') {
    return sendJson(res, 200, { ok: true, enabled: Boolean(aiService) && isAiTester(userId) });
  }
  if (!isAiTester(userId)) {
    return sendJson(res, 403, { ok: false, error: 'AI is not available for this account' });
  }
  if (!aiService) {
    return sendJson(res, 503, { ok: false, error: 'AI is not configured' });
  }

  const request = buildRequest(body);
  if (!request) {
    return sendJson(res, 400, { ok: false, error: 'Invalid AI request' });
  }

  // Đếm theo tài khoản, không theo địa chỉ mạng, nên đổi mạng không được thêm lượt.
  const limits = [{ bucket: 'ai_min', limit: 30, windowMs: 60_000, key: userId }];
  if (request.name === 'chat') {
    limits.push({ bucket: 'ai_chat_day', limit: CHAT_PER_DAY, windowMs: DAY_MS, key: userId, failClosed: true });
  }
  for (const limit of limits) {
    if (!(await checkDistributedRateLimit(req, res, limit))) return;
  }

  try {
    const answer = await aiService.fetch(`https://spytify-ai/${request.name}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(request.payload),
      signal: AbortSignal.timeout(TIMEOUT_MS[request.name]),
    });
    return sendJson(res, answer.status, await answer.json());
  } catch {
    return sendJson(res, 503, { ok: false, error: 'AI is unavailable' });
  }
}
