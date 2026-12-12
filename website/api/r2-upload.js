import crypto from 'node:crypto';
import {
  applyCors,
  authenticateApiCaller,
  checkDistributedRateLimit,
  resolveVerifiedSpytifyUserId,
  sendJson,
} from './_security.js';

const ALLOWED_FOLDERS = new Set(['chat', 'avatars', 'banners', 'servers', 'bots', 'covers', 'artists', 'files']);
const MAX_R2_IMAGE_BYTES = 1.5 * 1024 * 1024; // 1.5 MiB decoded binary limit
const MAX_RAW_BODY_BYTES = 2.5 * 1024 * 1024;
const DEFAULT_CACHE_CONTROL = 'public, max-age=31536000, immutable';

const MIME_TO_EXT = {
  'image/webp': 'webp',
  'image/jpeg': 'jpg',
  'image/jpg': 'jpg',
  'image/png': 'png',
  'image/gif': 'gif',
  'image/avif': 'avif',
};

const SAFE_ATTACHMENT_EXTENSIONS = new Set([
  'pdf', 'txt', 'md', 'csv', 'json', 'xml', 'rtf', 'srt', 'vtt', 'lrc',
  'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'odt', 'ods', 'odp',
  'zip', 'rar', '7z', 'tar', 'gz', 'epub', 'mobi',
  'png', 'jpg', 'jpeg', 'webp', 'gif', 'avif', 'bmp',
  'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'wma',
  'mp4', 'webm', 'mov', 'mkv',
]);

const UNSAFE_ATTACHMENT_MIME_RE = /^(?:text\/html|application\/xhtml\+xml|image\/svg\+xml|(?:text|application)\/(?:javascript|x-javascript)|application\/(?:x-msdownload|x-msdos-program|x-sh|x-bat|vnd\.microsoft\.portable-executable))$/i;

export function sanitizeR2Scope(scope) {
  if (typeof scope !== 'string') return 'general';
  const cleaned = scope
    .replace(/[^a-zA-Z0-9._/-]+/g, '_')
    .split('/')
    .map((seg) => seg.trim())
    .filter((seg) => seg && seg !== '.' && seg !== '..')
    .join('/')
    .slice(0, 120)
    .replace(/^\/+|\/+$/g, '');
  return cleaned || 'general';
}

export function parseImageDataUrl(dataUrl) {
  if (typeof dataUrl !== 'string' || !dataUrl.trim()) {
    return { error: 'Missing image dataUrl', status: 400 };
  }
  const match = /^data:(image\/(?:webp|jpeg|jpg|png|gif|avif));base64,([A-Za-z0-9+/=\r\n]+)$/i.exec(
    dataUrl.trim()
  );
  if (!match) {
    return { error: 'Unsupported image data URL format', status: 400 };
  }
  const rawMime = match[1].toLowerCase();
  const mimeType = rawMime === 'image/jpg' ? 'image/jpeg' : rawMime;
  const ext = MIME_TO_EXT[rawMime] || 'webp';
  const cleanBase64 = match[2].replace(/[\r\n\s]+/g, '');
  const buffer = Buffer.from(cleanBase64, 'base64');

  if (!buffer.length) {
    return { error: 'Empty image payload', status: 400 };
  }
  if (buffer.length > MAX_R2_IMAGE_BYTES) {
    return { error: 'Image exceeds 1.5 MiB limit', status: 413 };
  }
  return { mimeType, ext, buffer };
}

export function parseFilePayload({ dataBase64, fileName, mimeType } = {}) {
  if (typeof dataBase64 !== 'string' || !dataBase64.trim()) {
    return { error: 'Missing file dataBase64', status: 400 };
  }
  const cleanBase64 = dataBase64.replace(/[\r\n\s]+/g, '');
  if (!/^[A-Za-z0-9+/=]+$/.test(cleanBase64)) {
    return { error: 'Invalid base64 file payload', status: 400 };
  }
  const buffer = Buffer.from(cleanBase64, 'base64');
  if (!buffer.length) {
    return { error: 'Empty file payload', status: 400 };
  }
  if (buffer.length > MAX_R2_IMAGE_BYTES) {
    return { error: 'File exceeds 1.5 MiB limit', status: 413 };
  }

  const rawName = typeof fileName === 'string' && fileName.trim() ? fileName.trim() : 'file.bin';
  const baseName = rawName.split(/[\\/]/).pop() || 'file.bin';
  const asciiFileName =
    baseName
      .replace(/[\u0000-\u001f\u007f-\uffff"\\;]/g, '_')
      .replace(/\s+/g, ' ')
      .trim()
      .slice(0, 120) || 'file.bin';

  const dotIdx = asciiFileName.lastIndexOf('.');
  const rawExt = dotIdx > 0 && dotIdx < asciiFileName.length - 1 ? asciiFileName.slice(dotIdx + 1) : '';
  const ext = rawExt.replace(/[^a-zA-Z0-9]/g, '').toLowerCase().slice(0, 10) || 'bin';
  const rawBase = dotIdx > 0 ? asciiFileName.slice(0, dotIdx) : asciiFileName;
  const safeSlug = rawBase.replace(/[^a-zA-Z0-9._-]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 60) || 'file';

  const rawMime = typeof mimeType === 'string' ? mimeType.trim().toLowerCase() : '';
  if (UNSAFE_ATTACHMENT_MIME_RE.test(rawMime)) {
    return { error: 'Unsupported attachment MIME type', status: 415 };
  }
  if (!SAFE_ATTACHMENT_EXTENSIONS.has(ext)) {
    return { error: 'Unsupported attachment file type', status: 415 };
  }
  const cleanMime = /^[a-z0-9.+-]+\/[a-z0-9.+-]+$/.test(rawMime)
    ? rawMime
    : 'application/octet-stream';
  const contentDisposition = `attachment; filename="${asciiFileName}"`;

  return {
    mimeType: cleanMime,
    ext,
    safeSlug,
    safeFileName: asciiFileName,
    contentDisposition,
    buffer,
  };
}

function hmacSha256(key, data) {
  return crypto.createHmac('sha256', key).update(data).digest();
}

function sha256Hex(data) {
  return crypto.createHash('sha256').update(data).digest('hex');
}

export function signR2PutRequest({
  accountId,
  accessKeyId,
  secretAccessKey,
  bucket,
  objectKey,
  bodyBuffer,
  contentType,
  contentDisposition,
  cacheControl = DEFAULT_CACHE_CONTROL,
  now = new Date(),
}) {
  const cleanAccountId = String(accountId || '').trim();
  const cleanBucket = String(bucket || '').trim();
  const encodedKey = String(objectKey || '')
    .replace(/^\/+/, '')
    .split('/')
    .map((seg) => encodeURIComponent(seg))
    .join('/');
  const host = `${cleanAccountId}.r2.cloudflarestorage.com`;
  const canonicalUri = `/${encodeURIComponent(cleanBucket)}/${encodedKey}`;
  const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, '');
  const dateStamp = amzDate.slice(0, 8);
  const payloadHash = sha256Hex(bodyBuffer);

  const headerPairs = [
    ['cache-control', cacheControl],
    ...(contentDisposition ? [['content-disposition', contentDisposition]] : []),
    ['content-type', contentType],
    ['host', host],
    ['x-amz-content-sha256', payloadHash],
    ['x-amz-date', amzDate],
  ].sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0));

  const canonicalHeaders = headerPairs.map(([k, v]) => `${k}:${v}\n`).join('');
  const signedHeaders = headerPairs.map(([k]) => k).join(';');

  const canonicalRequest = [
    'PUT',
    canonicalUri,
    '',
    canonicalHeaders,
    signedHeaders,
    payloadHash,
  ].join('\n');

  const credentialScope = `${dateStamp}/auto/s3/aws4_request`;
  const stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    credentialScope,
    sha256Hex(canonicalRequest),
  ].join('\n');

  const kDate = hmacSha256(`AWS4${String(secretAccessKey || '').trim()}`, dateStamp);
  const kRegion = hmacSha256(kDate, 'auto');
  const kService = hmacSha256(kRegion, 's3');
  const kSigning = hmacSha256(kService, 'aws4_request');
  const signature = crypto.createHmac('sha256', kSigning).update(stringToSign).digest('hex');

  const authorization =
    `AWS4-HMAC-SHA256 Credential=${String(accessKeyId || '').trim()}/${credentialScope}, ` +
    `SignedHeaders=${signedHeaders}, Signature=${signature}`;

  return {
    url: `https://${host}${canonicalUri}`,
    headers: {
      Authorization: authorization,
      'x-amz-content-sha256': payloadHash,
      'x-amz-date': amzDate,
      'Content-Type': contentType,
      'Cache-Control': cacheControl,
      ...(contentDisposition ? { 'Content-Disposition': contentDisposition } : {}),
    },
  };
}

async function readJsonBody(req) {
  if (req.body && typeof req.body === 'object' && !Buffer.isBuffer(req.body)) {
    return req.body;
  }
  if (typeof req.body === 'string') {
    if (Buffer.byteLength(req.body, 'utf8') > MAX_RAW_BODY_BYTES) {
      throw new Error('Payload too large');
    }
    return JSON.parse(req.body);
  }
  const chunks = [];
  let totalBytes = 0;
  for await (const chunk of req) {
    const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    totalBytes += buf.length;
    if (totalBytes > MAX_RAW_BODY_BYTES) {
      throw new Error('Payload too large');
    }
    chunks.push(buf);
  }
  const raw = Buffer.concat(chunks).toString('utf8');
  return raw ? JSON.parse(raw) : {};
}

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'POST, OPTIONS',
    allowHeaders: 'Content-Type, Authorization',
  });
  if (cors.handled) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
  }

  if (!(await checkDistributedRateLimit(req, res, { bucket: 'r2_ip', limit: 30, windowMs: 60_000 }))) {
    return;
  }

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }
  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'r2_usr',
      limit: 25,
      windowMs: 60_000,
      keySuffix: auth.userId,
    }))
  ) {
    return;
  }

  const accountId = process.env.R2_ACCOUNT_ID?.trim();
  const accessKeyId = process.env.R2_ACCESS_KEY_ID?.trim();
  const secretAccessKey = process.env.R2_SECRET_ACCESS_KEY?.trim();
  const bucket = process.env.R2_BUCKET?.trim();
  const publicUrl = process.env.R2_PUBLIC_URL?.trim();

  if (!accountId || !accessKeyId || !secretAccessKey || !bucket || !publicUrl) {
    return sendJson(res, 503, {
      ok: false,
      configured: false,
      error: 'Cloudflare R2 is not configured',
    });
  }

  let body;
  try {
    body = await readJsonBody(req);
  } catch (err) {
    const isTooLarge = err?.message === 'Payload too large';
    return sendJson(res, isTooLarge ? 413 : 400, {
      ok: false,
      error: isTooLarge ? 'Request body too large' : 'Invalid JSON body',
    });
  }

  const folder = ALLOWED_FOLDERS.has(body?.folder) ? body.folder : 'chat';
  let safeScope = sanitizeR2Scope(body?.scope);
  if ((folder === 'avatars' || folder === 'banners') && auth.ok) {
    const verifiedUserId = await resolveVerifiedSpytifyUserId(
      auth,
      typeof body?.scope === 'string' ? body.scope : ''
    );
    safeScope = sanitizeR2Scope(verifiedUserId || auth.userId);
  }
  const parsed =
    folder === 'files'
      ? parseFilePayload({
          dataBase64: body?.dataBase64,
          fileName: body?.fileName,
          mimeType: body?.mimeType,
        })
      : parseImageDataUrl(body?.dataUrl);
  if ('error' in parsed) {
    return sendJson(res, parsed.status, { ok: false, error: parsed.error });
  }

  const randomHex = crypto.randomBytes(6).toString('hex');
  const objectKey =
    folder === 'files'
      ? `${folder}/${safeScope}/${Date.now()}-${randomHex}-${parsed.safeSlug}.${parsed.ext}`
      : `${folder}/${safeScope}/${Date.now()}-${randomHex}.${parsed.ext}`;
  const signed = signR2PutRequest({
    accountId,
    accessKeyId,
    secretAccessKey,
    bucket,
    objectKey,
    bodyBuffer: parsed.buffer,
    contentType: parsed.mimeType,
    contentDisposition: parsed.contentDisposition,
    cacheControl: DEFAULT_CACHE_CONTROL,
  });

  try {
    const r2Res = await fetch(signed.url, {
      method: 'PUT',
      headers: signed.headers,
      body: parsed.buffer,
    });

    if (!r2Res.ok) {
      const detail = await r2Res.text().catch(() => '');
      return sendJson(res, 502, {
        ok: false,
        error: 'R2 upload failed',
        status: r2Res.status,
        detail: detail.slice(0, 240),
      });
    }

    const publicBase = publicUrl.replace(/\/+$/, '');
    return sendJson(res, 200, {
      ok: true,
      key: objectKey,
      url: `${publicBase}/${objectKey}`,
      size: parsed.buffer.length,
      contentType: parsed.mimeType,
    });
  } catch (err) {
    return sendJson(res, 502, {
      ok: false,
      error: err?.message || 'R2 network request failed',
    });
  }
}
