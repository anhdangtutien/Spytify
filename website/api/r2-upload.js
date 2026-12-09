import crypto from 'node:crypto';

const ALLOWED_FOLDERS = new Set(['chat', 'avatars', 'banners', 'servers']);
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

function sendJson(res, statusCode, payload) {
  res.statusCode = statusCode;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify(payload));
}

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

  const canonicalHeaders =
    `cache-control:${cacheControl}\n` +
    `content-type:${contentType}\n` +
    `host:${host}\n` +
    `x-amz-content-sha256:${payloadHash}\n` +
    `x-amz-date:${amzDate}\n`;
  const signedHeaders = 'cache-control;content-type;host;x-amz-content-sha256;x-amz-date';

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
    },
  };
}

async function readJsonBody(req) {
  if (req.body && typeof req.body === 'object' && !Buffer.isBuffer(req.body)) {
    return req.body;
  }
  if (typeof req.body === 'string') {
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
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, x-spytify-upload-key');

  if (req.method === 'OPTIONS') {
    res.statusCode = 204;
    res.end();
    return;
  }

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed' });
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

  const expectedSecret = process.env.R2_UPLOAD_SECRET?.trim();
  if (expectedSecret) {
    const providedKey = req.headers?.['x-spytify-upload-key'];
    if (providedKey !== expectedSecret) {
      return sendJson(res, 401, { ok: false, error: 'Unauthorized upload key' });
    }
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
  const safeScope = sanitizeR2Scope(body?.scope);
  const parsed = parseImageDataUrl(body?.dataUrl);
  if ('error' in parsed) {
    return sendJson(res, parsed.status, { ok: false, error: parsed.error });
  }

  const objectKey = `${folder}/${safeScope}/${Date.now()}-${crypto.randomBytes(6).toString('hex')}.${parsed.ext}`;
  const signed = signR2PutRequest({
    accountId,
    accessKeyId,
    secretAccessKey,
    bucket,
    objectKey,
    bodyBuffer: parsed.buffer,
    contentType: parsed.mimeType,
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
