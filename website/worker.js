// Cloudflare Workers entrypoint for Spytify website + /api/* endpoints.
// Adapts Web Standard fetch(request, env, ctx) to the existing Vercel-style
// (req, res) handlers in ./api/*.js without rewriting each endpoint.

import accountHandler from './api/account.js';
import adminConfigHandler from './api/admin-config.js';
import aiHandler, { setAiService } from './api/ai.js';
import authGoogleHandler from './api/auth-google.js';
import authSessionHandler from './api/auth-session.js';
import catalogHandler from './api/catalog.js';
import communityHandler from './api/community.js';
import libraryHandler from './api/library.js';
import livekitTokenHandler from './api/livekit-token.js';
import r2UploadHandler from './api/r2-upload.js';
import supportTicketHandler from './api/support-ticket.js';
import { handleSupportMail } from './api/_support-mail.js';
import ytSearchHandler from './api/yt-search.js';
import ytStreamHandler from './api/yt-stream.js';

const API_ROUTES = {
  '/api/account': accountHandler,
  '/api/admin-config': adminConfigHandler,
  '/api/ai': aiHandler,
  '/api/auth-google': authGoogleHandler,
  '/api/auth-session': authSessionHandler,
  '/api/catalog': catalogHandler,
  '/api/community': communityHandler,
  '/api/library': libraryHandler,
  '/api/livekit-token': livekitTokenHandler,
  '/api/r2-upload': r2UploadHandler,
  '/api/support-ticket': supportTicketHandler,
  '/api/yt-search': ytSearchHandler,
  '/api/yt-stream': ytStreamHandler,
};

function syncProcessEnv(env) {
  if (!env || typeof process === 'undefined' || !process.env) return;
  for (const [key, value] of Object.entries(env)) {
    if (typeof value === 'string') {
      process.env[key] = value;
    }
  }
}

function createVercelReq(request, url) {
  const headers = {};
  request.headers.forEach((value, key) => {
    headers[key.toLowerCase()] = value;
  });
  if (!headers.host) {
    headers.host = url.host;
  }
  if (!headers['x-forwarded-proto']) {
    headers['x-forwarded-proto'] = url.protocol.replace(':', '');
  }
  if (!headers['x-forwarded-for'] && headers['cf-connecting-ip']) {
    headers['x-forwarded-for'] = headers['cf-connecting-ip'];
  }

  const query = {};
  for (const [key, value] of url.searchParams.entries()) {
    if (key in query) {
      query[key] = Array.isArray(query[key]) ? [...query[key], value] : [query[key], value];
    } else {
      query[key] = value;
    }
  }

  return {
    method: request.method,
    url: url.pathname + url.search,
    headers,
    query,
    body: undefined,
    socket: {
      remoteAddress: headers['cf-connecting-ip'] || '',
    },
    async *[Symbol.asyncIterator]() {
      if (!request.body) return;
      const reader = request.body.getReader();
      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          if (value) yield value;
        }
      } finally {
        reader.releaseLock();
      }
    },
  };
}

async function runApiHandler(handler, request, url) {
  const req = createVercelReq(request, url);

  let statusCode = 200;
  const headers = new Headers();
  let ended = false;
  let streamController = null;
  let responseStream = null;
  let resolveResponse;
  const responsePromise = new Promise((resolve) => {
    resolveResponse = resolve;
  });

  function applyDefaultApiHeaders() {
    if (!headers.has('Access-Control-Allow-Methods')) {
      headers.set('Access-Control-Allow-Methods', 'GET,POST,OPTIONS,HEAD');
    }
    if (!headers.has('Access-Control-Allow-Headers')) {
      headers.set(
        'Access-Control-Allow-Headers',
        'Range,Content-Type,Authorization,x-spytify-upload-key'
      );
    }
    if (!headers.has('Vary')) headers.set('Vary', 'Origin');
    if (!headers.has('X-Content-Type-Options')) {
      headers.set('X-Content-Type-Options', 'nosniff');
    }
    if (!headers.has('Referrer-Policy')) {
      headers.set('Referrer-Policy', 'no-referrer');
    }
  }

  function ensureStream() {
    if (responseStream) return;
    applyDefaultApiHeaders();
    responseStream = new ReadableStream({
      start(controller) {
        streamController = controller;
      },
    });
    resolveResponse(
      new Response(responseStream, {
        status: statusCode,
        headers,
      })
    );
  }

  function toUint8Array(chunk) {
    if (chunk == null) return null;
    if (chunk instanceof Uint8Array) return chunk;
    if (chunk instanceof ArrayBuffer) return new Uint8Array(chunk);
    return new TextEncoder().encode(String(chunk));
  }

  const res = {
    get statusCode() {
      return statusCode;
    },
    set statusCode(code) {
      statusCode = Number(code) || 200;
    },
    get headersSent() {
      return ended || responseStream !== null;
    },
    status(code) {
      statusCode = Number(code) || 200;
      return res;
    },
    setHeader(name, value) {
      if (Array.isArray(value)) {
        headers.delete(name);
        for (const item of value) headers.append(name, String(item));
      } else if (value !== undefined) {
        headers.set(name, String(value));
      }
      return res;
    },
    getHeader(name) {
      return headers.get(name) ?? undefined;
    },
    removeHeader(name) {
      headers.delete(name);
    },
    writeHead(code, headerMap) {
      statusCode = Number(code) || 200;
      if (headerMap && typeof headerMap === 'object') {
        for (const [k, v] of Object.entries(headerMap)) {
          res.setHeader(k, v);
        }
      }
      return res;
    },
    write(chunk) {
      if (ended) return false;
      ensureStream();
      const bytes = toUint8Array(chunk);
      if (bytes && bytes.byteLength > 0) {
        streamController.enqueue(bytes);
      }
      return true;
    },
    json(payload) {
      if (!headers.has('Content-Type')) {
        headers.set('Content-Type', 'application/json; charset=utf-8');
      }
      return res.end(JSON.stringify(payload));
    },
    send(payload) {
      if (
        payload !== null &&
        typeof payload === 'object' &&
        !(payload instanceof Uint8Array) &&
        !(payload instanceof ArrayBuffer)
      ) {
        return res.json(payload);
      }
      return res.end(payload);
    },
    redirect(statusOrUrl, maybeUrl) {
      if (typeof statusOrUrl === 'number') {
        statusCode = statusOrUrl;
        headers.set('Location', String(maybeUrl || '/'));
      } else {
        statusCode = 302;
        headers.set('Location', String(statusOrUrl || '/'));
      }
      return res.end();
    },
    end(chunk) {
      if (ended) return res;
      ended = true;
      if (responseStream) {
        const bytes = toUint8Array(chunk);
        if (bytes && bytes.byteLength > 0) {
          streamController.enqueue(bytes);
        }
        streamController.close();
        return res;
      }
      applyDefaultApiHeaders();
      const noBodyStatus = statusCode === 204 || statusCode === 304;
      const body =
        noBodyStatus || request.method === 'HEAD' || chunk == null
          ? null
          : toUint8Array(chunk);
      resolveResponse(new Response(body, { status: statusCode, headers }));
      return res;
    },
  };

  try {
    await handler(req, res);
    if (!ended) {
      res.end();
    }
  } catch (err) {
    console.error(
      JSON.stringify({
        level: 'error',
        route: url.pathname,
        message: err?.message || String(err),
      })
    );
    if (!ended && !responseStream) {
      res.status(500).json({ ok: false, error: 'Internal server error' });
    } else if (responseStream && !ended) {
      ended = true;
      streamController.error(err);
    }
  }

  return responsePromise;
}

async function fetchAsset(env, request, rewritePath) {
  if (!env.ASSETS) {
    return new Response('Static assets binding missing', { status: 500 });
  }
  if (!rewritePath) {
    return env.ASSETS.fetch(request);
  }
  const target = new URL(request.url);
  target.pathname = rewritePath;
  return env.ASSETS.fetch(new Request(target.toString(), request));
}

export default {
  async fetch(request, env, _ctx) {
    syncProcessEnv(env);
    setAiService(env.AI_SERVICE);

    const url = new URL(request.url);
    const { pathname } = url;

    // 1. Redirect /?join=... -> /join.html?join=... (mirrors vercel.json)
    if (pathname === '/' && url.searchParams.has('join')) {
      const dest = new URL(url.toString());
      dest.pathname = '/join.html';
      return Response.redirect(dest.toString(), 302);
    }

    // 2. /api/otp rewrite -> /api/account?route=otp
    if (pathname === '/api/otp' || pathname === '/api/otp/') {
      const rewritten = new URL(url.toString());
      rewritten.pathname = '/api/account';
      rewritten.searchParams.set('route', 'otp');
      return runApiHandler(accountHandler, request, rewritten);
    }

    // 3. /api/* serverless handlers
    const normalizedApiPath =
      pathname.length > 1 && pathname.endsWith('/') ? pathname.slice(0, -1) : pathname;
    const apiHandler = API_ROUTES[normalizedApiPath];
    if (apiHandler) {
      return runApiHandler(apiHandler, request, url);
    }
    if (pathname.startsWith('/api/')) {
      return new Response(JSON.stringify({ ok: false, error: 'Not found' }), {
        status: 404,
        headers: { 'Content-Type': 'application/json; charset=utf-8' },
      });
    }

    // 4. Static page rewrites (mirrors vercel.json)
    if (pathname === '/join' || pathname === '/join/') {
      return fetchAsset(env, request, '/join');
    }
    if (
      pathname === '/terms' ||
      pathname === '/terms/' ||
      pathname === '/privacy' ||
      pathname === '/privacy/'
    ) {
      return fetchAsset(env, request, '/terms');
    }
    if (pathname === '/mobile' || pathname === '/mobile/' || pathname === '/app' || pathname === '/app/') {
      return fetchAsset(env, request, '/app/');
    }
    if (pathname.startsWith('/mobile/')) {
      return fetchAsset(env, request, '/app/' + pathname.slice('/mobile/'.length));
    }
    if (pathname.startsWith('/assets/')) {
      const direct = await fetchAsset(env, request);
      if (direct.status !== 404) return direct;
      return fetchAsset(env, request, '/app' + pathname);
    }

    // 5. All other static files (index.html, sidestore.json, app/*, etc.)
    return fetchAsset(env, request);
  },

  async email(message, env) {
    syncProcessEnv(env);
    await handleSupportMail(message);
  },
};
