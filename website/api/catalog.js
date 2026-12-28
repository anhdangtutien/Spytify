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
const VIDEO_MIME_RE = /^video\/(mp4|webm)$/;
const ALLOWED_AUDIO_EXT = new Set(['mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'webm', 'mp4']);
const ALLOWED_VIDEO_EXT = new Set(['mp4', 'webm']);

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
  if (typeof value === 'string') {
    const dataUrl = value.trim();
    if (
      dataUrl.length <= 400_000 &&
      /^data:image\/(png|jpeg|jpg|webp|gif);base64,[A-Za-z0-9+/=]+$/i.test(dataUrl)
    ) {
      return dataUrl;
    }
  }
  const raw = sanitizeText(value, 2048);
  if (!raw) return null;
  if (!/^https?:\/\//i.test(raw)) return null;
  return raw;
}

function sanitizeAudioMime(value) {
  const clean = sanitizeText(value, 64).toLowerCase();
  return AUDIO_MIME_RE.test(clean) ? clean : 'audio/mpeg';
}

function sanitizeVideoMime(value) {
  const clean = sanitizeText(value, 64).toLowerCase();
  return VIDEO_MIME_RE.test(clean) ? clean : 'video/mp4';
}

function videoExtensionFor(fileName, mimeType) {
  const fromName = sanitizeText(fileName, 200).split('.').pop()?.toLowerCase() || '';
  if (ALLOWED_VIDEO_EXT.has(fromName)) return fromName;
  return mimeType.includes('webm') ? 'webm' : 'mp4';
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

async function getArtistProfileByUser(userId) {
  const res = await supabaseServiceFetch(
    `catalog_artists?select=*&user_id=eq.${encodeURIComponent(userId)}&limit=1`
  );
  return res.ok && Array.isArray(res.data) ? res.data[0] || null : null;
}

async function getArtistProfileById(artistId) {
  if (!artistId) return null;
  const res = await supabaseServiceFetch(
    `catalog_artists?select=*&id=eq.${encodeURIComponent(artistId)}&limit=1`
  );
  return res.ok && Array.isArray(res.data) ? res.data[0] || null : null;
}

function canManageTrack(track, userId, isAdmin) {
  return Boolean(isAdmin || (track && track.created_by && track.created_by === userId));
}

function mapArtist(row) {
  if (!row || typeof row !== 'object') return null;
  return {
    id: String(row.id || ''),
    user_id: String(row.user_id || ''),
    stage_name: String(row.stage_name || ''),
    bio: String(row.bio || ''),
    avatar_url: row.avatar_url || null,
    status: String(row.status || 'pending'),
    review_note: row.review_note || null,
    reviewed_at: row.reviewed_at || null,
    created_at: row.created_at || null,
    updated_at: row.updated_at || null,
  };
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
    artist_id: row.artist_id ? String(row.artist_id) : null,
    created_by: row.created_by ? String(row.created_by) : null,
    review_note: row.review_note || null,
    has_video: Boolean(row.video_storage_path),
    video_mime_type: row.video_mime_type || null,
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
    artist_id: row.artist_id ? String(row.artist_id) : null,
    created_by: row.created_by ? String(row.created_by) : null,
    created_at: row.created_at || null,
    updated_at: row.updated_at || null,
  };
}

async function ensureAlbum(title, artist, coverUrl, userId, artistId = null) {
  const cleanTitle = sanitizeText(title, 160) || 'Unknown Album';
  const cleanArtist = sanitizeText(artist, 160) || 'Unknown Artist';
  const artistFilter = artistId ? `&artist_id=eq.${encodeURIComponent(artistId)}` : '';
  const existing = await supabaseServiceFetch(
    `catalog_albums?select=*&title=eq.${encodeURIComponent(cleanTitle)}&artist=eq.${encodeURIComponent(cleanArtist)}${artistFilter}&limit=1`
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
    artist_id: artistId || null,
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
      const myArtistRow = await getArtistProfileByUser(verifiedUserId);
      const albumsRes = await supabaseServiceFetch(
        'catalog_albums?select=*&order=artist.asc,title.asc&limit=500'
      );

      let trackFilter = '&status=eq.published';
      if (isAdmin) {
        trackFilter = includeDrafts ? '' : '&status=eq.published';
      } else if (myArtistRow) {
        trackFilter = `&or=(status.eq.published,created_by.eq.${encodeURIComponent(verifiedUserId)})`;
      }

      const tracksRes = await supabaseServiceFetch(
        `catalog_tracks?select=*${trackFilter}&order=album.asc,track_no.asc,title.asc&limit=5000`
      );
      if (!albumsRes.ok || !tracksRes.ok) {
        return sendJson(res, 502, { ok: false, error: 'Failed to load catalog' });
      }

      const allAlbums = (Array.isArray(albumsRes.data) ? albumsRes.data : []).map(mapAlbum).filter(Boolean);
      const visibleTracks = (Array.isArray(tracksRes.data) ? tracksRes.data : []).map(mapTrack).filter(Boolean);
      const visibleAlbumIds = new Set(visibleTracks.map((track) => track.album_id).filter(Boolean));
      const albums = isAdmin
        ? allAlbums
        : allAlbums.filter(
            (album) =>
              visibleAlbumIds.has(album.id) ||
              Boolean(myArtistRow && album.artist_id === myArtistRow.id)
          );

      // Tracks created without their own cover inherit the album cover so the
      // player, queue and offline downloads can show artwork for catalog tracks.
      const albumCoverById = new Map();
      albums.forEach((album) => {
        if (album.id && album.cover_url) albumCoverById.set(album.id, album.cover_url);
      });
      const visibleTracksWithCover = visibleTracks.map((track) => ({
        ...track,
        cover_url:
          track.cover_url ||
          (track.album_id ? albumCoverById.get(track.album_id) : null) ||
          null,
      }));

      const publicArtistsRes = await supabaseServiceFetch(
        'catalog_artists?select=*&status=eq.approved&order=stage_name.asc&limit=500'
      );
      const artists = (publicArtistsRes.ok && Array.isArray(publicArtistsRes.data)
        ? publicArtistsRes.data
        : []
      )
        .map(mapArtist)
        .filter(Boolean);

      let artistSubmissions = [];
      if (isAdmin) {
        const artistsRes = await supabaseServiceFetch(
          'catalog_artists?select=*&order=created_at.desc&limit=500'
        );
        if (artistsRes.ok) {
          artistSubmissions = (Array.isArray(artistsRes.data) ? artistsRes.data : [])
            .map(mapArtist)
            .filter(Boolean);
        }
      }

      return sendJson(res, 200, {
        ok: true,
        isAdmin,
        myArtist: mapArtist(myArtistRow),
        artistSubmissions,
        artists,
        albums,
        tracks: visibleTracksWithCover,
      });
    }

    if (action === 'get_stream_url') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,storage_path,status,created_by&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      const isPublished = track && ['ready', 'published'].includes(String(track.status));
      if (!track?.storage_path || (!isPublished && !canManageTrack(track, verifiedUserId, isAdmin))) {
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

    if (
      ['delete_album', 'delete_artist_profile', 'review_artist_profile', 'review_track'].includes(action) &&
      !isAdmin
    ) {
      return sendJson(res, 403, { ok: false, error: 'Admin privileges required' });
    }

    if (action === 'submit_artist_profile') {
      if (isAdmin) {
        return sendJson(res, 400, { ok: false, error: 'Admin accounts do not need artist review' });
      }
      const stageName = sanitizeText(body?.stageName, 80);
      const bio = sanitizeText(body?.bio, 2000);
      const avatarUrl = sanitizeUrl(body?.avatarUrl);
      if (stageName.length < 2) {
        return sendJson(res, 400, { ok: false, error: 'Stage name is required' });
      }
      const existing = await getArtistProfileByUser(verifiedUserId);
      const row = {
        id: existing?.id || sanitizeId('', 'art'),
        user_id: verifiedUserId,
        stage_name: stageName,
        bio,
        avatar_url: avatarUrl,
        status: 'pending',
        review_note: null,
        reviewed_by: null,
        reviewed_at: null,
        updated_at: new Date().toISOString(),
      };
      const saved = await supabaseServiceFetch('catalog_artists?on_conflict=user_id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates,return=representation',
        body: row,
      });
      if (!saved.ok) {
        return sendJson(res, 502, { ok: false, error: 'Could not save artist profile. Run the updated supabase_catalog.sql first.' });
      }
      return sendJson(res, 200, {
        ok: true,
        artist: mapArtist(Array.isArray(saved.data) ? saved.data[0] : row),
      });
    }

    if (action === 'delete_artist_profile') {
      if (!isAdmin) {
        return sendJson(res, 403, { ok: false, error: 'Admin access required' });
      }
      const artistId = sanitizeText(body?.artistId, 96);
      if (!VALID_ID_RE.test(artistId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid artist id' });
      }
      const deleted = await supabaseServiceFetch(
        `catalog_artists?id=eq.${encodeURIComponent(artistId)}`,
        { method: 'DELETE' }
      );
      if (!deleted.ok) return sendJson(res, 502, { ok: false, error: 'Could not delete artist profile' });
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'review_artist_profile') {
      if (!isAdmin) {
        return sendJson(res, 403, { ok: false, error: 'Admin access required' });
      }
      const artistId = sanitizeText(body?.artistId, 96);
      const decision = sanitizeText(body?.decision, 32);
      const note = sanitizeText(body?.note, 1000);
      if (!VALID_ID_RE.test(artistId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid artist id' });
      }
      if (!['approved', 'rejected', 'changes_requested'].includes(decision)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid review decision' });
      }
      const updated = await supabaseServiceFetch(
        `catalog_artists?id=eq.${encodeURIComponent(artistId)}`,
        {
          method: 'PATCH',
          prefer: 'return=representation',
          body: {
            status: decision,
            review_note: decision === 'approved' ? null : note || null,
            reviewed_by: verifiedUserId,
            reviewed_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          },
        }
      );
      if (!updated.ok) return sendJson(res, 502, { ok: false, error: 'Could not review artist' });
      return sendJson(res, 200, {
        ok: true,
        artist: mapArtist(Array.isArray(updated.data) ? updated.data[0] : null),
      });
    }

    if (action === 'review_track') {
      if (!isAdmin) {
        return sendJson(res, 403, { ok: false, error: 'Admin access required' });
      }
      const trackId = sanitizeText(body?.trackId, 96);
      const decision = sanitizeText(body?.decision, 32);
      const note = sanitizeText(body?.note, 1000);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      if (!['published', 'rejected', 'changes_requested'].includes(decision)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid review decision' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,storage_path&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const reviewTrackRow = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!reviewTrackRow) {
        return sendJson(res, 404, { ok: false, error: 'Track not found' });
      }
      if (decision === 'published' && !reviewTrackRow.storage_path) {
        return sendJson(res, 409, { ok: false, error: 'Track audio has not been uploaded yet' });
      }
      const updated = await supabaseServiceFetch(
        `catalog_tracks?id=eq.${encodeURIComponent(trackId)}`,
        {
          method: 'PATCH',
          prefer: 'return=representation',
          body: {
            status: decision,
            review_note: decision === 'published' ? null : note || null,
            reviewed_by: verifiedUserId,
            reviewed_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          },
        }
      );
      if (!updated.ok) return sendJson(res, 502, { ok: false, error: 'Could not review track' });
      return sendJson(res, 200, {
        ok: true,
        track: mapTrack(Array.isArray(updated.data) ? updated.data[0] : null),
      });
    }

    const myArtistForUpload = isAdmin ? null : await getArtistProfileByUser(verifiedUserId);
    const canArtistUpload = myArtistForUpload?.status === 'approved';

    if (action === 'ensure_album') {
      if (!isAdmin && !canArtistUpload) {
        return sendJson(res, 403, { ok: false, error: 'Approved artist profile required' });
      }
      const album = await ensureAlbum(
        body?.title,
        isAdmin ? body?.artist : myArtistForUpload?.stage_name,
        body?.coverUrl,
        verifiedUserId,
        isAdmin ? null : myArtistForUpload?.id
      );
      if (!album) return sendJson(res, 502, { ok: false, error: 'Could not save album' });
      return sendJson(res, 200, { ok: true, album });
    }

    if (action === 'create_track') {
      if (!isAdmin && !canArtistUpload) {
        return sendJson(res, 403, { ok: false, error: 'Approved artist profile required' });
      }
      const title = sanitizeText(body?.title, 200);
      const artist = isAdmin
        ? sanitizeText(body?.artist, 200) || 'Unknown Artist'
        : myArtistForUpload.stage_name;
      const albumTitle = sanitizeText(body?.album, 200) || 'Singles';
      if (!title) return sendJson(res, 400, { ok: false, error: 'Track title is required' });
      const artistId = isAdmin ? null : myArtistForUpload.id;
      const album = await ensureAlbum(albumTitle, artist, body?.coverUrl, verifiedUserId, artistId);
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
        artist_id: artistId,
        created_by: verifiedUserId,
        review_note: null,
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

    if (action === 'create_upload_url' || action === 'create_video_upload_url') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,created_by&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const uploadTrack = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!uploadTrack || !canManageTrack(uploadTrack, verifiedUserId, isAdmin)) {
        return sendJson(res, 404, { ok: false, error: 'Track not found' });
      }
      const isVideo = action === 'create_video_upload_url' || body?.kind === 'video';
      const fileName = sanitizeText(body?.fileName, 200);
      const mimeType = isVideo
        ? sanitizeVideoMime(body?.mimeType)
        : sanitizeAudioMime(body?.mimeType);
      const ext = isVideo
        ? videoExtensionFor(fileName, mimeType)
        : extensionForAudio(fileName, mimeType);
      const path = isVideo
        ? `catalog/video/${trackId}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`
        : `catalog/${trackId}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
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
      const patchBody = isVideo
        ? {
            video_storage_path: path,
            video_mime_type: mimeType,
            video_size_bytes: Math.max(0, Number(body?.sizeBytes) || 0),
            updated_at: new Date().toISOString(),
          }
        : {
            storage_path: path,
            mime_type: mimeType,
            size_bytes: Math.max(0, Number(body?.sizeBytes) || 0),
            status: 'uploading',
            updated_at: new Date().toISOString(),
          };
      await supabaseServiceFetch(`catalog_tracks?id=eq.${encodeURIComponent(trackId)}`, {
        method: 'PATCH',
        body: patchBody,
      }).catch(() => {});
      return sendJson(res, 200, {
        ok: true,
        bucket: AUDIO_BUCKET,
        kind: isVideo ? 'video' : 'audio',
        path: data.path || path,
        token: data.token,
        signedUrl: data.signedUrl || null,
      });
    }

    if (action === 'complete_video') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,video_storage_path,created_by&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!track || !canManageTrack(track, verifiedUserId, isAdmin)) {
        return sendJson(res, 404, { ok: false, error: 'Track not found' });
      }
      if (!track.video_storage_path) {
        return sendJson(res, 409, { ok: false, error: 'Video upload has not started' });
      }
      const storage = getStorageClient();
      if (!storage) return sendJson(res, 503, { ok: false, error: 'Storage not configured' });
      const signed = await storage.storage
        .from(AUDIO_BUCKET)
        .createSignedUrl(String(track.video_storage_path), 60);
      if (signed.error) {
        return sendJson(res, 409, { ok: false, error: 'Uploaded video not found' });
      }
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'get_video_url') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,video_storage_path,status,created_by&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!track?.video_storage_path) {
        return sendJson(res, 404, { ok: false, error: 'Video not available' });
      }
      const published = ['ready', 'published'].includes(String(track.status));
      if (!published && !canManageTrack(track, verifiedUserId, isAdmin)) {
        return sendJson(res, 404, { ok: false, error: 'Video not available' });
      }
      const storage = getStorageClient();
      if (!storage) return sendJson(res, 503, { ok: false, error: 'Storage not configured' });
      const { data, error } = await storage.storage
        .from(AUDIO_BUCKET)
        .createSignedUrl(String(track.video_storage_path), 6 * 3600);
      if (error || !data?.signedUrl) {
        return sendJson(res, 502, { ok: false, error: 'Could not sign video URL' });
      }
      return sendJson(res, 200, { ok: true, url: data.signedUrl, expiresIn: 6 * 3600 });
    }

    if (action === 'complete_track') {
      const trackId = sanitizeText(body?.trackId, 96);
      if (!VALID_ID_RE.test(trackId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid track id' });
      }
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,storage_path,created_by&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!track || !canManageTrack(track, verifiedUserId, isAdmin)) {
        return sendJson(res, 404, { ok: false, error: 'Track not found' });
      }
      if (!track.storage_path) {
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
            status: isAdmin ? 'published' : 'pending',
            duration_secs: sanitizeDuration(body?.durationSecs),
            ...(body?.coverUrl ? { cover_url: sanitizeUrl(body.coverUrl) } : {}),
            review_note: null,
            reviewed_by: null,
            reviewed_at: null,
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
      const trackRes = await supabaseServiceFetch(
        `catalog_tracks?select=id,created_by&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const editTrack = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!editTrack || !canManageTrack(editTrack, verifiedUserId, isAdmin)) {
        return sendJson(res, 404, { ok: false, error: 'Track not found' });
      }
      const patch = {};
      if (typeof body?.title === 'string') patch.title = sanitizeText(body.title, 200);
      if (typeof body?.artist === 'string') patch.artist = sanitizeText(body.artist, 200);
      if (typeof body?.album === 'string') patch.album = sanitizeText(body.album, 200);
      if (body?.coverUrl !== undefined) patch.cover_url = sanitizeUrl(body.coverUrl);
      if (body?.durationSecs !== undefined) patch.duration_secs = sanitizeDuration(body.durationSecs);
      if (!isAdmin) {
        if (myArtistForUpload?.stage_name) patch.artist = myArtistForUpload.stage_name;
        patch.status = 'pending';
        patch.review_note = null;
        patch.reviewed_by = null;
        patch.reviewed_at = null;
      }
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
        `catalog_tracks?select=id,storage_path,video_storage_path,created_by&id=eq.${encodeURIComponent(trackId)}&limit=1`
      );
      const track = trackRes.ok && Array.isArray(trackRes.data) ? trackRes.data[0] : null;
      if (!track || !canManageTrack(track, verifiedUserId, isAdmin)) {
        return sendJson(res, 404, { ok: false, error: 'Track not found' });
      }
      const storage = getStorageClient();
      const removePaths = [track?.storage_path, track?.video_storage_path]
        .filter((path) => typeof path === 'string' && path);
      if (removePaths.length > 0 && storage) {
        await storage.storage.from(AUDIO_BUCKET).remove(removePaths).catch(() => {});
      }
      const deleted = await supabaseServiceFetch(
        `catalog_tracks?id=eq.${encodeURIComponent(trackId)}`,
        { method: 'DELETE' }
      );
      if (!deleted.ok) return sendJson(res, 502, { ok: false, error: 'Could not delete track' });
      return sendJson(res, 200, { ok: true });
    }

    if (action === 'delete_album') {
      if (!isAdmin) {
        return sendJson(res, 403, { ok: false, error: 'Admin access required' });
      }
      const albumId = sanitizeText(body?.albumId, 96);
      if (!VALID_ID_RE.test(albumId)) {
        return sendJson(res, 400, { ok: false, error: 'Invalid album id' });
      }
      const tracksRes = await supabaseServiceFetch(
        `catalog_tracks?select=storage_path,video_storage_path&album_id=eq.${encodeURIComponent(albumId)}`
      );
      const paths = (tracksRes.ok && Array.isArray(tracksRes.data) ? tracksRes.data : [])
        .flatMap((row) => [row?.storage_path, row?.video_storage_path])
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
