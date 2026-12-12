import { createClient } from '@supabase/supabase-js';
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
import { isAuthorizedAdminProfile } from './admin-config.js';

const MAX_BODY_BYTES = 96 * 1024;
const AUDIO_BUCKET = 'spytify-catalog-audio';
const VALID_ID_RE = /^[a-zA-Z0-9_-]{3,96}$/;
const AUDIO_MIME_RE = /^audio\/[a-zA-Z0-9.+-]+$/;
const ALLOWED_AUDIO_EXT = new Set(['mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'webm', 'mp4']);

function sanitizeText(value, maxLen = 256) {
  if (typeof value !== 'string') return '';
  return value.replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, maxLen);
}

function sanitizeId(value, prefix) {
  const clean = sanitizeText(value, 96);
  if (VALID_ID_RE.test(clean)) return clean;
  return `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
}

function sanitizeDuration(value) {
  const n = Number(value);
  if (!Number.isFinite(n) || n < 0) return 0;
  return Math.min(86_400, Math.floor(n));
}

function sanitizeUrl(value) {
  const raw = sanitizeText(value, 2048);
  if (!raw) return null;
  if (!/^https?:\/\//i.test(raw)) return null;
  return raw;
}

function sanitizeAudioMime(value) {
  const clean = sanitizeText(value, 64).toLowerCase();
  return AUDIO_MIME_RE.test(clean) ? clean : 'audio/mpeg';
}

function extensionForAudio(fileName, mimeType) {
  const fromName = sanitizeText(fileName, 200).split('.').pop()?.toLowerCase() || '';
  if (ALLOWED_AUDIO_EXT.has(fromName)) return fromName;
  if (mimeType.includes('flac')) return 'flac';
  if (mimeType.includes('wav')) return 'wav';
  if (mimeType.includes('ogg')) return 'ogg';
  if (mimeType.includes('opus')) return 'opus';
  if (mimeType.includes('webm')) return 'webm';
  if (mimeType.includes('mp4') || mimeType.includes('m4a') || mimeType.includes('aac')) return 'm4a';
  return 'mp3';
}

async function supabaseServiceFetch(path, options = {}) {
  const { url } = getSupabaseServerConfig();
  const serviceRoleKey = String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim();
  if (!url || !serviceRoleKey) return { ok: false, status: 503, data: null };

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

function getStorageClient() {
  const { url } = getSupabaseServerConfig();
  const serviceRoleKey = String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim();
  if (!url || !serviceRoleKey) return null;
  return createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

async function getAdminProfile(auth, userId) {
  const res = await supabaseServiceFetch(
    `spytify_profiles?select=id,username,display_name,email&id=eq.${encodeURIComponent(userId)}&limit=1`
  );
  const profile = res.ok && Array.isArray(res.data) ? res.data[0] : null;
  return isAuthorizedAdminProfile(profile, process.env, auth) ? profile : null;
}

function mapTrack(row) {
  if (!row || typeof row !== 'object') return null;
  const duration = Number(row.duration_secs);
  return {
    id: String(row.id || ''),
    album_id: row.album_id ? String(row.album_id) : null,
    track_no: Number(row.track_no) || 1,
    title: String(row.title || 'Unknown Track'),
    artist: String(row.artist || 'Unknown Artist'),
    album: String(row.album || ''),
    duration_secs: Number.isFinite(duration) ? Math.max(0, Math.floor(duration)) : 0,
    cover_url: row.cover_url || null,
    storage_path: row.storage_path || null,
    mime_type: row.mime_type || null,
    size_bytes: Number(row.size_bytes) || null,
    status: String(row.status || 'pending'),
    created_at: row.created_at || null,
    updated_at: row.updated_at || null,
  };
}

function mapAlbum(row) {
  if (!row || typeof row !== 'object') return null;
  return {
    id: String(row.id || ''),
    title: String(row.title || 'Unknown Album'),
    artist: String(row.artist || 'Unknown Artist'),
    release_year: Number(row.release_year) || null,
    cover_url: row.cover_url || null,
    description: String(row.description || ''),
    visibility: String(row.visibility || 'private'),
    status: String(row.status || 'published'),
    created_at: row.created_at || null,
    updated_at: row.updated_at || null,
  };
}

async function ensureAlbum(title, artist, coverUrl, userId) {
  const cleanTitle = sanitizeText(title, 160) || 'Unknown Album';
  const cleanArtist = sanitizeText(artist, 160) || 'Unknown Artist';
  const existing = await supabaseServiceFetch(
    `catalog_albums?select=id,title,artist,cover_url&title=eq.${encodeURIComponent(cleanTitle)}&artist=eq.${encodeURIComponent(cleanArtist)}&limit=1`
  );
  if (existing.ok && Array.isArray(existing.data) && existing.data[0]?.id) {
    return mapAlbum(existing.data[0]);
  }
  const album = {
    id: sanitizeId('', 'alb'),
    title: cleanTitle,
    artist: cleanArtist,
    cover_url: sanitizeUrl(coverUrl),
    status: 'published',
    visibility: 'private',
    created_by: userId,
    updated_at: new Date().toISOString(),
  };
  const created = await supabaseServiceFetch('catalog_albums?on_conflict=id', {
    method: 'POST',
    prefer: 'resolution=merge-duplicates,return=representation',
    body: album,
  });
  if (!created.ok) return null;
  const row = Array.isArray(created.data) ? created.data[0] : album;
  return mapAlbum(row);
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

  const attest = verifyClientAttestation(req, '/api/catalog');
  if (!attest.ok) {
    return sendJson(res, attest.status || 403, { ok: false, error: attest.error });
  }

  res.setHeader('Cache-Control', 'no-store');

  if (!String(process.env.SUPABASE_SERVICE_ROLE_KEY || '').trim()) {
    return sendJson(res, 503, { ok: false, error: 'Catalog service not configured' });
  }

  const auth = await authenticateApiCaller(req);
  if (!auth.ok) {
    return sendJson(res, auth.status || 401, { ok: false, error: auth.error });
  }

  const verifiedUserId = await resolveVerifiedSpytifyUserId(auth);
  if (!verifiedUserId) {
    return sendJson(res, 401, { ok: false, error: 'Verified user account required' });
  }

  if (
    !(await checkDistributedRateLimit(req, res, {
      bucket: 'catalog_usr',
      limit: 90,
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

  const action = sanitizeText(body?.action, 64);
  const adminProfile = await getAdminProfile(auth, verifiedUserId);
  const isAdmin = Boolean(adminProfile);

  try {
    if (action === 'list_catalog') {
      const includeDrafts = isAdmin && Boolean(body?.includeDrafts);
      const albumsRes = await supabaseServiceFetch(
        'catalog_albums?select=*&order=artist.asc,title.asc&limit=500'
      );
      const trackFilter = includeDrafts ? '' : '&status=eq.published';
      const tracksRes = await supabaseServiceFetch(
        `catalog_tracks?select=*${trackFilter}&order=album.asc,track_no.asc,title.asc&limit=5000`
      );
      if (!albumsRes.ok || !tracksRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to load catalog' });
      }
      return sendJson(res, 200, {
        ok: true,
        isAdmin,
        albums: (Array.isArray(albumsRes.data) ? albumsRes.data : []).map(mapAlbum).filter(Boolean),
        tracks: (Array.isArray(tracksRes.data) ? tracksRes.data : []).map(mapTrack).filter(Boolean),
      });
    }

    if (action === 'get_stream_url') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,storage_path,status&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!track?.storage_path || !['ready', 'published'].includes(String(track.status))) {
        return sendJson(res, 404, { ok: false, error: 'Track is not ready' });
      }
      const storage = getStorageClient();
      if (!storage) return sendJson(res, 503, { ok: false, error: 'Storage not configured' });
      const { data, error } = await storage.storage
        .from(AUDIO_BUCKET)
        .createSignedUrl(String(track.storage_path), 6 * 3600);
      if (error || !data?.signedUrl) {
        return sendJson(res, 502, { ok: false, error: 'Could not sign stream URL' });
      }
      return sendJson(res, 200, { ok: true, url: data.signedUrl, expiresIn: 6 * 3600 });
    }

    const adminOnlyActions = new Set([
      'create_track',
      'create_upload_url',
      'complete_track',
      'update_track',
      'delete_track',
      'delete_album',
      'ensure_album',
    ]);
    if (adminOnlyActions.has(action) && !isAdmin) {
      return sendJson(res, 403, { ok: false, error: 'Admin privileges required' });
    }

    if (action === 'ensure_album') {
      const album = await ensureAlbum(
        body?.title,
        body?.artist,
        body?.coverUrl,
        verifiedUserId
      );
      if (!album) return sendJson(res, 502, { ok: false, error: 'Could not save album' });
      return sendJson(res, 200, { ok: true, album });
    }

    if (action === 'create_track') {
      const title = sanitizeText(body?.title, 200);
      const artist = sanitizeText(body?.artist, 200) || 'Unknown Artist';
      const albumTitle = sanitizeText(body?.album, 200) || 'Singles';
      if (!title) return sendJson(res, 400, { ok: false, error: 'Track title is required' });
      const album = await ensureAlbum(albumTitle, artist, body?.coverUrl, verifiedUserId);
      if (!album) return sendJson(res, 502, { ok: false, error: 'Could not save album' });
      const trackId = sanitizeId('', 'trk');
      const row = {
        id: trackId,
        album_id: album.id,
        track_no: Math.max(1, Math.min(999, Number(body?.trackNo) || 1)),
        title,
        artist,
        album: albumTitle,
        duration_secs: sanitizeDuration(body?.durationSecs),
        cover_url: sanitizeUrl(body?.coverUrl) || album.cover_url || null,
        storage_path: null,
        mime_type: null,
        size_bytes: null,
        status: 'pending',
        created_by: verifiedUserId,
        updated_at: new Date().toISOString(),
      };
      const created = await supabaseServiceFetch('catalog_tracks?on_conflict=id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates,return=representation',
        body: row,
      });
      if (!created.ok) return sendJson(res, 502, { ok: false, error: 'Could not save track' });
      return sendJson(res, 200, {
        ok: true,
        album,
        track: mapTrack(Array.isArray(created.data) ? created.data[0] : row),
      });
    }

    if (action === 'create_upload_url') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      if (!trackRes.ok || !Array.isArray(trackRes.data) || !trackRes.data[0]) {
        return sendJson(res, 404, { ok: false, error: 'Track not found' });
      }
      const mimeType = sanitizeAudioMime(body?.mimeType);
      const fileName = sanitizeText(body?.fileName, 200);
      const ext = extensionForAudio(fileName, mimeType);
      const path = `catalog/${trackId}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
      const storage = getStorageClient();
      if (!storage) return sendJson(res, 503, { ok: false, error: 'Storage not configured' });
      const { data, error } = await storage.storage
        .from(AUDIO_BUCKET)
        .createSignedUploadUrl(path, { upsert: false });
      if (error || !data?.token) {
        return sendJson(res, 502, {
          ok: false,
          error: 'Could not create upload URL. Run supabase_catalog.sql first.',
        });
      }
      await supabaseServiceFetch(`catalog_tracks?id=eq.${encodeURIComponent(trackId)}`, {
        method: 'PATCH',
        body: {
          storage_path: path,
          mime_type: mimeType,
          size_bytes: Math.max(0, Number(body?.sizeBytes) || 0),
          status: 'uploading',
          updated_at: new Date().toISOString(),
        },
      }).catch(() => {});
      return sendJson(res, 200, {
        ok: true,
        bucket: AUDIO_BUCKET,
        path: data.path || path,
        token: data.token,
        signedUrl: data.signedUrl || null,
      });
    }

    if (action === 'complete_track') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,storage_path&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!track?.storage_path) {
        return sendJson(res, 409, { ok: false, error: 'Upload has not started' });
      }
      const storage = getStorageClient();
      if (!storage) return sendJson(res, 503, { ok: false, error: 'Storage not configured' });
      const signed = await storage.storage
        .from(AUDIO_BUCKET)
        .createSignedUrl(String(track.storage_path), 60);
      if (signed.error) {
        return sendJson(res, 409, { ok: false, error: 'Uploaded object not found' });
      }
      const updated = await supabaseServiceFetch(
        `catalog_tracks?id=eq.${encodeURIComponent(trackId)}`,
        {
          method: 'PATCH',
          prefer: 'return=representation',
          body: {
            status: 'published',
            duration_secs: sanitizeDuration(body?.durationSecs),
            ...(body?.coverUrl ? { cover_url: sanitizeUrl(body.coverUrl) } : {}),
            updated_at: new Date().toISOString(),
          },
        }
      );
      if (!updated.ok) return sendJson(res, 502, { ok: false, error: 'Could not publish track' });
      return sendJson(res, 200, {
        ok: true,
        track: mapTrack(Array.isArray(updated.data) ? updated.data[0] : null),
      });
    }

    if (action === 'update_track') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const patch = {};
      if (typeof body?.title === 'string') patch.title = sanitizeText(body.title, 200);
      if (typeof body?.artist === 'string') patch.artist = sanitizeText(body.artist, 200);
      if (typeof body?.album === 'string') patch.album = sanitizeText(body.album, 200);
      if (body?.coverUrl !== undefined) patch.cover_url = sanitizeUrl(body.coverUrl);
      if (body?.durationSecs !== undefined) patch.duration_secs = sanitizeDuration(body.durationSecs);
      patch.updated_at = new Date().toISOString();
      const updated = await supabaseServiceFetch(
        `catalog_tracks?id=eq.${encodeURIComponent(trackId)}`,
        { method: 'PATCH', prefer: 'return=representation', body: patch }
      );
      if (!updated.ok) return sendJson(res, 502, { ok: false, error: 'Could not update track' });
      return sendJson(res, 200, {
        ok: true,
        track: mapTrack(Array.isArray(updated.data) ? updated.data[0] : null),
      });
    }

    if (action === 'delete_track') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,storage_path&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      const storage = getStorageClient();
      if (track?.storage_path && storage) {
        await storage.storage.from(AUDIO_BUCKET).remove([String(track.storage_path)]).catch(() => {});
      }
      const deleted = await supabaseServiceFetch(
        `catalog_tracks?id=eq.${encodeURIComponent(trackId)}`,
        { method: 'DELETE' }
      );
      if (!deleted.ok) return sendJson(res, 502, { ok: false, error: 'Could not delete track' });
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'delete_album') {
      const albumId = sanitizeText(body?.albumId, 96);
      if (!VALID_ID_RE.test(albumId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid album id' });
      }
      const tracksRes = await supabaseServiceFetch(
        `catalog_tracks?select=storage_path&album_id=eq.${encodeURIComponent(albumId)}`
      );
      const paths = (tracksRes.ok && Array.isArray(tracksRes.data) ? tracksRes.data : [])
        .map((row) => row?.storage_path)
        .filter((path) => typeof path === 'string' && path);
      const storage = getStorageClient();
      if (paths.length > 0 && storage) {
        await storage.storage.from(AUDIO_BUCKET).remove(paths).catch(() => {});
      }
      const deleted = await supabaseServiceFetch(
        `catalog_albums?id=eq.${encodeURIComponent(albumId)}`,
        { method: 'DELETE' }
      );
      if (!deleted.ok) return sendJson(res, 502, { ok: false, error: 'Could not delete album' });
      return sendJson(res, 200, { ok: true });
    }

    return sendJson(res, 400, { ok: false, error: 'Unknown catalog action' });
  } catch (err) {
    return sendJson(res, 502, {
      ok: false,
      error: err?.message || 'Catalog request failed',
    });
  }
}
