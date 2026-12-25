// Vercel Serverless Function: High-speed YouTube search and unblocked video resolver
import {
  applyCors,
  authenticateApiCaller,
  checkDistributedRateLimit,
  isAllowedReferer,
  sendJson,
  verifyClientAttestation,
} from './_security.js';

function parseDurationSecs(durationStr) {
  if (!durationStr || typeof durationStr !== 'string') return 200;
  const parts = durationStr.split(':').map(Number);
  if (parts.some((n) => Number.isNaN(n))) return 200;
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return 200;
}

function extractVideoRenderers(sections, items) {
  if (!Array.isArray(sections)) return;
  for (const sec of sections) {
    const sectionItems = sec?.itemSectionRenderer?.contents || [];
    for (const c of sectionItems) {
      const r = c?.videoRenderer;
      if (!r?.videoId || !/^[A-Za-z0-9_-]{11}$/.test(r.videoId)) continue;
      const title =
        r.title?.runs?.map((run) => run?.text || '').join('').trim() ||
        r.title?.simpleText ||
        '';
      const author =
        r.ownerText?.runs?.[0]?.text ||
        r.longBylineText?.runs?.[0]?.text ||
        'YouTube';
      const durationStr = r.lengthText?.simpleText || '';
      items.push({
        videoId: r.videoId,
        title,
        author,
        duration_secs: parseDurationSecs(durationStr),
        thumbnail: `https://i.ytimg.com/vi/${r.videoId}/hqdefault.jpg`,
      });
      if (items.length >= 20) return;
    }
  }
}

export default async function handler(req, res) {
  const cors = applyCors(req, res, {
    methods: 'GET, OPTIONS',
    allowHeaders: 'Content-Type, Authorization, x-spytify-client-ts, x-spytify-client-sig',
  });
  if (cors.handled) return;

  if (req.method !== 'GET') {
    return sendJson(res, 405, { ok: false, error: 'Method Not Allowed', items: [] });
  }

  const attest = verifyClientAttestation(req, '/api/yt-search');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error, items: [] });
  }

  if (!isAllowedReferer(req)) {
    return sendJson(res, 403, { ok: false, error: 'Hotlinking not allowed', items: [] });
  }

  let isAuthenticated = false;
  const rawAuth = req?.headers?.authorization || req?.headers?.Authorization;
  if (typeof rawAuth === 'string' && /^Bearer\s+.+/i.test(rawAuth.trim())) {
    try {
      const auth = await authenticateApiCaller(req);
      isAuthenticated = Boolean(auth.ok);
    } catch {}
  }

  if (String(process.env.REQUIRE_YT_AUTH || '').trim() === '1' && !isAuthenticated) {
    return sendJson(res, 401, { ok: false, error: 'Authentication required', items: [] });
  }

  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: isAuthenticated ? 'yt_search_auth' : 'yt_search_anon',
      limit: isAuthenticated ? 60 : 25,
      windowMs: 60_000,
    }))
  ) {
    return;
  }

  const { searchParams } = new URL(req.url, 'http://localhost');
  const query = searchParams.get('q') || searchParams.get('query') || '';
  const cleanQuery = query.trim();

  if (!cleanQuery || cleanQuery.length > 200) {
    res.statusCode = 400;
    res.setHeader('Content-Type', 'application/json');
    res.end(
      JSON.stringify({
        error: !cleanQuery ? 'Query parameter q is required' : 'Query parameter q exceeds 200 chars',
        items: [],
      })
    );
    return;
  }

  const items = [];

  try {
    // 1. Primary fast path: YouTube InnerTube JSON Search API (avoids fetching ~1MB HTML)
    try {
      const itController = new AbortController();
      const itTimer = setTimeout(() => itController.abort(), 4500);
      const itRes = await fetch('https://www.youtube.com/youtubei/v1/search?prettyPrint=false', {
        method: 'POST',
        signal: itController.signal,
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
          'Accept-Language': 'vi,en;q=0.9',
          'Origin': 'https://www.youtube.com',
          'Referer': 'https://www.youtube.com/',
        },
        body: JSON.stringify({
          context: {
            client: {
              clientName: 'WEB',
              clientVersion: '2.20241201.01.00',
              hl: 'vi',
              gl: 'VN',
            },
          },
          query: cleanQuery,
        }),
      });
      clearTimeout(itTimer);

      if (itRes.ok) {
        const data = await itRes.json();
        const sections =
          data?.contents?.twoColumnSearchResultsRenderer?.primaryContents?.sectionListRenderer?.contents || [];
        extractVideoRenderers(sections, items);
      }
    } catch {}

    // 2. Fallback path: YouTube HTML search scrape if InnerTube returned empty
    if (items.length === 0) {
      const htmlController = new AbortController();
      const htmlTimer = setTimeout(() => htmlController.abort(), 6000);
      const url = `https://www.youtube.com/results?search_query=${encodeURIComponent(cleanQuery)}`;
      const ytRes = await fetch(url, {
        signal: htmlController.signal,
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
          'Accept-Language': 'vi,en;q=0.9',
        },
      });
      clearTimeout(htmlTimer);

      const html = await ytRes.text();
      const rawJson =
        html.split('var ytInitialData = ')[1]?.split(';</script>')[0] ||
        html.split('ytInitialData = ')[1]?.split(';</script>')[0];

      if (rawJson) {
        try {
          const data = JSON.parse(rawJson);
          const sections =
            data?.contents?.twoColumnSearchResultsRenderer?.primaryContents?.sectionListRenderer?.contents || [];
          extractVideoRenderers(sections, items);
        } catch {}
      }

      if (items.length === 0) {
        const videoBlocks = [...html.matchAll(/"videoRenderer":\s*\{"videoId":"([A-Za-z0-9_-]{11})".*?"title":\{"runs":\[\{"text":"([^"]+)"\}\]/g)];
        for (const m of videoBlocks.slice(0, 15)) {
          items.push({
            videoId: m[1],
            title: m[2],
            author: 'YouTube',
            duration_secs: 210,
            thumbnail: `https://i.ytimg.com/vi/${m[1]}/hqdefault.jpg`,
          });
        }
      }
    }

    res.statusCode = 200;
    res.setHeader('Content-Type', 'application/json');
    res.setHeader('Cache-Control', 'public, s-maxage=3600, max-age=3600');
    res.end(JSON.stringify({ items }));
  } catch (err) {
    res.statusCode = 500;
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({ error: 'Search lookup failed', items: [] }));
  }
}
