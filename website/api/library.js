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

const MAX_BODY_BYTES = 1024 * 1024; // 1 MiB for syncing large playlists/albums
const VALID_ID_RE = /^[a-zA-Z0-9_-]{3,80}$/;

function sanitizeText(val, maxLen = 256) {
  if (typeof val !== 'string') return '';
  return val.replace(/[\u0000-\u001f\u007f]/g, '').slice(0, maxLen);
}

function sanitizeTrack(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const id = sanitizeText(String(raw.id || ''), 160).trim();
  if (!id) return null;
  const source = typeof raw.source === 'string' ? sanitizeText(raw.source, 32) : 'youtube';
  return {
    id,
    title: sanitizeText(String(raw.title || 'Unknown Track'), 256),
    artist: sanitizeText(String(raw.artist || 'Unknown Artist'), 256),
    album: typeof raw.album === 'string' ? sanitizeText(raw.album, 256) : undefined,
    duration_secs: Number.isFinite(Number(raw.duration_secs))
      ? Math.max(0, Math.min(86_400, Number(raw.duration_secs)))
      : 0,
    source,
    path_or_url: sanitizeText(String(raw.path_or_url || id), 1024),
    cover_art:
      typeof raw.cover_art === 'string' && raw.cover_art.trim()
        ? raw.cover_art.trim().slice(0, 2048)
        : undefined,
  };
}

async function supabaseServiceFetch(path, options = {}) {
  const { url } = getSupabaseServerConfig();
  const serviceRoleKey = String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim();
  if (!url || !serviceRoleKey) {
    return { ok: false, status: 503, data: null };
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const extra = { ...(options.headers || {}) };
    if (options.prefer) extra.Prefer = options.prefer;
    if (options.body !== undefined) extra['Content-Type'] = 'application/json';

    const res = await fetch(`${url}/rest/v1/${path}`, {
      method: options.method || 'GET',
      headers: buildSupabaseRestHeaders(serviceRoleKey, extra),
      body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
      signal: controller.signal,
    });
    const text = await res.text();
    let data = null;
    try {
      data = text ? JSON.parse(text) : null;
    } catch {
      data = text;
    }
    return { ok: res.ok, status: res.status, data };
  } finally {
    clearTimeout(timer);
  }
}

function buildPostgrestInList(ids) {
  return ids
    .map((id) => `"${String(id).replace(/[^a-zA-Z0-9_.:-]/g, '')}"`)
    .filter((s) => s.length > 2)
    .join(',');
}

/** Id bài hát có thể là đường link, nên giữ nguyên ký tự và chỉ thoát dấu nháy. */
export function quotePostgrestList(ids) {
  return ids.map((id) => `"${String(id).replace(/[\\"]/g, '\\$&')}"`).join(',');
}

export function cleanTrackIds(raw) {
  if (!Array.isArray(raw)) return [];
  const ids = raw.map((id) => sanitizeText(String(id || ''), 160).trim()).filter(Boolean);
  return Array.from(new Set(ids)).slice(0, 500);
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

  const attest = verifyClientAttestation(req, '/api/library');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  res.setHeader('Cache-Control', 'no-store');

  if (!String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim()) {
    return sendJson(res, 503, { ok: false, error: 'Library service not configured' });
  }

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }

  const verifiedUserId = await resolveVerifiedSpytifyUserId(auth);
  if (!verifiedUserId) {
    return sendJson(res, 401, { ok: false, error: 'Unable to verify caller identity' });
  }

  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'lib_usr',
      limit: 60,
      windowMs: 60_000,
      keySuffix: verifiedUserId,
    }))
  ) {
    return;
  }

  let body;
  try {
    body = await readJsonBody(req, MAX_BODY_BYTES);
  } catch (err) {
    const isTooLarge = err?.message === 'Payload too large';
    return sendJson(res, isTooLarge ? 413 : 400, {
      ok: false,
      error: isTooLarge ? 'Payload too large' : 'Invalid JSON body',
    });
  }

  const action = typeof body?.action === 'string' ? body.action.trim() : '';

  try {
    if (action === 'pull_library') {
      const uid = encodeURIComponent(verifiedUserId);
      const [albumsRes, favsRes, histRes] = await Promise.all([
        supabaseServiceFetch(`spytify_albums?select=*&user_id=eq.${uid}`),
        supabaseServiceFetch(`spytify_favorites?select=*&user_id=eq.${uid}`),
        supabaseServiceFetch(
          `spytify_history?select=*&user_id=eq.${uid}&order=listened_at.desc&limit=30`
        ),
      ]);

      return sendJson(res, 200, {
        ok: true,
        albums: albumsRes.ok && Array.isArray(albumsRes.data) ? albumsRes.data : [],
        albumsLoaded: Boolean(albumsRes.ok && Array.isArray(albumsRes.data)),
        favorites: favsRes.ok && Array.isArray(favsRes.data) ? favsRes.data : [],
        history: histRes.ok && Array.isArray(histRes.data) ? histRes.data : [],
      });
    }

    if (action === 'fetch_member_lists') {
      const targetUserId = typeof body?.targetUserId === 'string' ? body.targetUserId.trim() : '';
      if (!VALID_ID_RE.test(targetUserId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid targetUserId' });
      }
      if (targetUserId !== verifiedUserId) {
        const [followOut, followIn, serversRes] = await Promise.all([
          supabaseServiceFetch(
            `spytify_direct_messages?select=id&room_id=eq.spytify_follow_graph&sender_id=eq.${encodeURIComponent(verifiedUserId)}&receiver_id=eq.${encodeURIComponent(targetUserId)}&limit=1`
          ),
          supabaseServiceFetch(
            `spytify_direct_messages?select=id&room_id=eq.spytify_follow_graph&sender_id=eq.${encodeURIComponent(targetUserId)}&receiver_id=eq.${encodeURIComponent(verifiedUserId)}&limit=1`
          ),
          supabaseServiceFetch(
            'spytify_community_servers?select=server_data&deleted=eq.false&limit=250'
          ),
        ]);
        let allowed =
          (followOut.ok && Array.isArray(followOut.data) && followOut.data.length > 0) ||
          (followIn.ok && Array.isArray(followIn.data) && followIn.data.length > 0);

        if (!allowed && serversRes.ok && Array.isArray(serversRes.data)) {
          for (const row of serversRes.data) {
            let server = row?.server_data;
            if (typeof server === 'string') {
              try {
                server = JSON.parse(server);
              } catch {
                continue;
              }
            }
            if (!server || typeof server !== 'object') continue;
            const ids = new Set([
              ...(Array.isArray(server.member_ids) ? server.member_ids : []),
              ...(Array.isArray(server.moderator_ids) ? server.moderator_ids : []),
              server.owner_id,
            ].filter(Boolean));
            if (ids.has(verifiedUserId) && ids.has(targetUserId)) {
              allowed = true;
              break;
            }
          }
        }

        if (!allowed) {
          return sendJson(res, 403, {
            ok: false,
            error: 'You do not have permission to view this member music library',
          });
        }
      }
      const tid = encodeURIComponent(targetUserId);
      // Playlist ghim của Vesper là chuyện riêng, không cho người khác xem.
      const [albumsRes, favsRes] = await Promise.all([
        supabaseServiceFetch(
          `spytify_albums?select=id,title,description,tracks,created_at&user_id=eq.${tid}&id=not.like.vesper_*`
        ),
        supabaseServiceFetch(`spytify_favorites?select=track_json&user_id=eq.${tid}`),
      ]);

      return sendJson(res, 200, {
        ok: true,
        albums: albumsRes.ok && Array.isArray(albumsRes.data) ? albumsRes.data : [],
        favorites: favsRes.ok && Array.isArray(favsRes.data) ? favsRes.data : [],
      });
    }

    if (action === 'delete_albums') {
      const rawIds = Array.isArray(body?.albumIds) ? body.albumIds : [];
      const cleanIds = Array.from(
        new Set(
          rawIds
            .map((id) => sanitizeText(String(id || ''), 128).trim())
            .filter((id) => /^[a-zA-Z0-9_.:-]{2,128}$/.test(id))
        )
      ).slice(0, 100);

      if (cleanIds.length === 0) {
        return sendJson(res, 200, { ok: true, deleted: 0 });
      }

      const inList = buildPostgrestInList(cleanIds);
      const delRes = await supabaseServiceFetch(
        `spytify_albums?user_id=eq.${encodeURIComponent(verifiedUserId)}&id=in.(${inList})`,
        { method: 'DELETE' }
      );
      if (!delRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to delete albums' });
      }
      return sendJson(res, 200, { ok: true, deleted: cleanIds.length });
    }

    if (action === 'sync_albums') {
      const rawDeleted = Array.isArray(body?.deletedIds) ? body.deletedIds : [];
      const cleanDeleted = Array.from(
        new Set(
          rawDeleted
            .map((id) => sanitizeText(String(id || ''), 128).trim())
            .filter((id) => /^[a-zA-Z0-9_.:-]{2,128}$/.test(id))
        )
      ).slice(0, 100);

      if (cleanDeleted.length > 0) {
        const inList = buildPostgrestInList(cleanDeleted);
        await supabaseServiceFetch(
          `spytify_albums?user_id=eq.${encodeURIComponent(verifiedUserId)}&id=in.(${inList})`,
          { method: 'DELETE' }
        ).catch(() => {});
      }

      const deletedSet = new Set(cleanDeleted);
      const rawAlbums = Array.isArray(body?.albums) ? body.albums : [];
      const sanitizedAlbums = [];
      for (const item of rawAlbums.slice(0, 200)) {
        if (!item || typeof item !== 'object') continue;
        const id = sanitizeText(String(item.id || ''), 128).trim();
        if (!/^[a-zA-Z0-9_.:-]{2,128}$/.test(id) || deletedSet.has(id)) continue;
        const rawTracks = Array.isArray(item.tracks) ? item.tracks : [];
        const cleanTracks = rawTracks.slice(0, 1000).map(sanitizeTrack).filter(Boolean);
        sanitizedAlbums.push({
          id,
          user_id: verifiedUserId,
          title: sanitizeText(String(item.title || 'Untitled Album'), 160).trim() || 'Untitled Album',
          description: sanitizeText(String(item.description || ''), 500),
          tracks: cleanTracks,
          updated_at: new Date().toISOString(),
        });
      }

      if (sanitizedAlbums.length === 0) {
        return sendJson(res, 200, { ok: true, syncedIds: [] });
      }

      // Enforce ownership: reject/skip any album ID already owned by a different user
      const inList = buildPostgrestInList(sanitizedAlbums.map((a) => a.id));
      const existingRes = await supabaseServiceFetch(
        `spytify_albums?select=id,user_id&id=in.(${inList})`
      );
      const foreignIds = new Set(
        (existingRes.ok && Array.isArray(existingRes.data) ? existingRes.data : [])
          .filter((row) => row?.user_id && row.user_id !== verifiedUserId)
          .map((row) => row.id)
      );

      const allowedAlbums = sanitizedAlbums.filter((a) => !foreignIds.has(a.id));
      if (allowedAlbums.length === 0) {
        return sendJson(res, 403, { ok: false, error: 'Cannot overwrite another user album' });
      }

      const upsertRes = await supabaseServiceFetch('spytify_albums?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates',
        body: allowedAlbums,
      });
      if (!upsertRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to sync albums' });
      }
      return sendJson(res, 200, {
        ok: true,
        syncedIds: allowedAlbums.map((a) => a.id),
      });
    }

    if (action === 'delete_favorites') {
      const cleanIds = cleanTrackIds(body?.trackIds);
      // Chia nhỏ để địa chỉ không quá dài.
      for (let i = 0; i < cleanIds.length; i += 50) {
        const inList = quotePostgrestList(cleanIds.slice(i, i + 50));
        const delRes = await supabaseServiceFetch(
          `spytify_favorites?user_id=eq.${encodeURIComponent(verifiedUserId)}&track_id=in.(${encodeURIComponent(inList)})`,
          { method: 'DELETE' }
        );
        if (!delRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to delete favorites' });
        }
      }
      return sendJson(res, 200, { ok: true, deleted: cleanIds.length });
    }

    if (action === 'sync_favorites') {
      const rawFavs = Array.isArray(body?.favorites) ? body.favorites : [];
      const nowIso = new Date().toISOString();
      const favRows = [];
      for (const item of rawFavs.slice(0, 500)) {
        const cleanTrack = sanitizeTrack(item);
        if (!cleanTrack) continue;
        favRows.push({
          id: `${verifiedUserId}_${cleanTrack.id}`,
          user_id: verifiedUserId,
          track_id: cleanTrack.id,
          track_json: cleanTrack,
          updated_at: nowIso,
        });
      }

      if (favRows.length > 0) {
        const upsertRes = await supabaseServiceFetch('spytify_favorites?on_conflict=id', {
          method: 'POST',
          prefer: 'resolution=merge-duplicates',
          body: favRows,
        });
        if (!upsertRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to sync favorites' });
        }
      }
      return sendJson(res, 200, { ok: true, count: favRows.length });
    }

    if (action === 'sync_history') {
      const rawHistory = Array.isArray(body?.history) ? body.history : [];
      const histRows = [];
      for (let i = 0; i < Math.min(30, rawHistory.length); i++) {
        const h = rawHistory[i];
        if (!h || typeof h !== 'object') continue;
        const trackId = sanitizeText(String(h.track_id || ''), 160).trim();
        if (!trackId) continue;

        let fullTrack = null;
        if (h.track_json) {
          try {
            const parsed =
              typeof h.track_json === 'string' ? JSON.parse(h.track_json) : h.track_json;
            fullTrack = sanitizeTrack(parsed);
          } catch {}
        }

        histRows.push({
          id: `${verifiedUserId}_hist_${trackId}_${i}`,
          user_id: verifiedUserId,
          track_id: trackId,
          track_title: sanitizeText(String(h.track_title || ''), 256),
          artist: sanitizeText(String(h.artist || ''), 256),
          source: sanitizeText(String(h.source || ''), 32),
          duration_secs: Number.isFinite(Number(h.duration_secs))
            ? Math.max(0, Math.min(86_400, Number(h.duration_secs)))
            : 0,
          path_or_url: sanitizeText(String(h.path_or_url || trackId), 1024),
          cover_art:
            typeof h.cover_art === 'string' && h.cover_art.trim()
              ? h.cover_art.trim().slice(0, 2048)
              : fullTrack?.cover_art || null,
          track_json: fullTrack || null,
          listened_at:
            typeof h.listened_at === 'string' && h.listened_at.trim()
              ? h.listened_at.trim().slice(0, 64)
              : new Date().toISOString(),
        });
      }

      if (histRows.length > 0) {
        const upsertRes = await supabaseServiceFetch('spytify_history?on_conflict=id', {
          method: 'POST',
          prefer: 'resolution=merge-duplicates',
          body: histRows,
        });
        if (!upsertRes.ok) {
          return sendJson(res, 502, { ok: false, error: 'Failed to sync history' });
        }
      }
      return sendJson(res, 200, { ok: true, count: histRows.length });
    }

    return sendJson(res, 400, { ok: false, error: 'Unknown library action' });
  } catch (err) {
    return sendJson(res, 502, {
      ok: false,
      error: err?.message || 'Library request failed',
    });
  }
}
