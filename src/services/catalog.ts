import { invoke } from '@tauri-apps/api/core';
import { getSupabaseClient } from './supabase';
import {
  getApiAuthToken,
  getClientAttestationHeaders,
  resolveApiEndpoint,
  DEFAULT_API_ORIGIN,
} from './apiAuth';

export interface CatalogAlbum {
  id: string;
  title: string;
  artist: string;
  release_year?: number | null;
  cover_url?: string | null;
  description?: string;
  visibility?: string;
  status?: string;
  artist_id?: string | null;
  created_by?: string | null;
  created_at?: string | null;
  updated_at?: string | null;
}

export interface CatalogArtist {
  id: string;
  user_id: string;
  stage_name: string;
  bio: string;
  avatar_url?: string | null;
  status: string;
  review_note?: string | null;
  reviewed_at?: string | null;
  created_at?: string | null;
  updated_at?: string | null;
}

export interface CatalogTrack {
  id: string;
  album_id?: string | null;
  track_no: number;
  title: string;
  artist: string;
  album: string;
  duration_secs: number;
  cover_url?: string | null;
  storage_path?: string | null;
  mime_type?: string | null;
  size_bytes?: number | null;
  status: string;
  artist_id?: string | null;
  created_by?: string | null;
  review_note?: string | null;
  has_video?: boolean;
  video_mime_type?: string | null;
  created_at?: string | null;
  updated_at?: string | null;
}

export interface CatalogData {
  albums: CatalogAlbum[];
  tracks: CatalogTrack[];
  isAdmin: boolean;
  myArtist: CatalogArtist | null;
  artistSubmissions: CatalogArtist[];
  artists: CatalogArtist[];
}

export interface CatalogUploadTicket {
  bucket: string;
  path: string;
  token: string;
  signedUrl?: string | null;
}

const DEFAULT_CATALOG_API_ENDPOINT = `${DEFAULT_API_ORIGIN}/api/catalog`;

async function callCatalogApi(
  action: string,
  payload: Record<string, unknown> = {}
): Promise<{ status: number; data: any }> {
  const endpoint = resolveApiEndpoint(
    import.meta.env?.VITE_CATALOG_API_URL,
    '/api/catalog',
    DEFAULT_CATALOG_API_ENDPOINT
  );
  const token = await getApiAuthToken().catch(() => null);
  if (!token) return { status: 401, data: null };
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller ? setTimeout(() => controller.abort(), 15_000) : null;
  try {
    const attestHeaders = await getClientAttestationHeaders('POST', '/api/catalog');
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
        ...attestHeaders,
      },
      body: JSON.stringify({ action, ...payload }),
      signal: controller?.signal,
    });
    const data = await res.json().catch(() => null);
    return { status: res.status, data };
  } catch {
    return { status: 0, data: null };
  } finally {
    if (timeoutId !== null) clearTimeout(timeoutId);
  }
}

export interface CatalogFetchResult {
  data: CatalogData | null;
  status: number;
  error: string | null;
}

export async function fetchCatalogDetailed(includeDrafts = false): Promise<CatalogFetchResult> {
  const res = await callCatalogApi('list_catalog', { includeDrafts });
  if (res.status !== 200 || !res.data?.ok) {
    return {
      data: null,
      status: res.status,
      error: typeof res.data?.error === 'string' ? res.data.error : null,
    };
  }
  return {
    data: {
      albums: Array.isArray(res.data.albums) ? res.data.albums : [],
      tracks: Array.isArray(res.data.tracks) ? res.data.tracks : [],
      isAdmin: Boolean(res.data.isAdmin),
      myArtist: res.data.myArtist || null,
      artistSubmissions: Array.isArray(res.data.artistSubmissions) ? res.data.artistSubmissions : [],
      artists: Array.isArray(res.data.artists) ? res.data.artists : [],
    },
    status: res.status,
    error: null,
  };
}

export async function fetchCatalog(includeDrafts = false): Promise<CatalogData | null> {
  const result = await fetchCatalogDetailed(includeDrafts);
  return result.data;
}

export async function submitArtistProfile(input: {
  stageName: string;
  bio?: string;
  avatarUrl?: string | null;
}): Promise<CatalogArtist | null> {
  const res = await callCatalogApi('submit_artist_profile', {
    stageName: input.stageName,
    bio: input.bio || '',
    avatarUrl: input.avatarUrl || null,
  });
  return res.status === 200 && res.data?.ok && res.data.artist
    ? (res.data.artist as CatalogArtist)
    : null;
}

export async function deleteArtistProfile(artistId: string): Promise<boolean> {
  const res = await callCatalogApi('delete_artist_profile', { artistId });
  return res.status === 200 && Boolean(res.data?.ok);
}

export async function reviewArtistProfile(
  artistId: string,
  decision: 'approved' | 'rejected' | 'changes_requested',
  note = ''
): Promise<boolean> {
  const res = await callCatalogApi('review_artist_profile', {
    artistId,
    decision,
    note,
  });
  return res.status === 200 && Boolean(res.data?.ok);
}

export async function reviewCatalogTrack(
  trackId: string,
  decision: 'published' | 'rejected' | 'changes_requested',
  note = ''
): Promise<CatalogTrack | null> {
  const res = await callCatalogApi('review_track', {
    trackId,
    decision,
    note,
  });
  return res.status === 200 && res.data?.ok && res.data.track
    ? (res.data.track as CatalogTrack)
    : null;
}

export async function ensureCatalogAlbum(
  title: string,
  artist: string,
  coverUrl?: string | null
): Promise<CatalogAlbum | null> {
  const res = await callCatalogApi('ensure_album', { title, artist, coverUrl });
  return res.status === 200 && res.data?.ok ? (res.data.album as CatalogAlbum) : null;
}

export async function createCatalogTrack(input: {
  title: string;
  artist: string;
  album: string;
  durationSecs?: number;
  trackNo?: number;
  coverUrl?: string | null;
  description?: string | null;
}): Promise<{ track: CatalogTrack; album: CatalogAlbum } | null> {
  const res = await callCatalogApi('create_track', input);
  if (res.status !== 200 || !res.data?.ok || !res.data.track) return null;
  return {
    track: res.data.track as CatalogTrack,
    album: res.data.album as CatalogAlbum,
  };
}

export async function createCatalogVideoUploadTicket(
  trackId: string,
  file: File
): Promise<CatalogUploadTicket | null> {
  const res = await callCatalogApi('create_video_upload_url', {
    trackId,
    fileName: file.name,
    mimeType: file.type || 'video/mp4',
    sizeBytes: file.size,
  });
  if (res.status !== 200 || !res.data?.ok || !res.data.bucket || !res.data.path || !res.data.token) {
    return null;
  }
  return {
    bucket: String(res.data.bucket),
    path: String(res.data.path),
    token: String(res.data.token),
    signedUrl: res.data.signedUrl || null,
  };
}

export async function completeCatalogVideo(trackId: string): Promise<boolean> {
  const res = await callCatalogApi('complete_video', { trackId });
  return res.status === 200 && Boolean(res.data?.ok);
}

export async function getCatalogVideoUrl(trackId: string): Promise<string | null> {
  const res = await callCatalogApi('get_video_url', { trackId });
  return res.status === 200 && res.data?.ok && typeof res.data.url === 'string'
    ? res.data.url
    : null;
}

export async function createCatalogUploadTicket(
  trackId: string,
  file: File
): Promise<CatalogUploadTicket | null> {
  const res = await callCatalogApi('create_upload_url', {
    trackId,
    fileName: file.name,
    mimeType: file.type || 'audio/mpeg',
    sizeBytes: file.size,
  });
  if (res.status !== 200 || !res.data?.ok || !res.data.bucket || !res.data.path || !res.data.token) {
    return null;
  }
  return {
    bucket: String(res.data.bucket),
    path: String(res.data.path),
    token: String(res.data.token),
    signedUrl: res.data.signedUrl || null,
  };
}

export async function uploadCatalogAudio(
  ticket: CatalogUploadTicket,
  file: File
): Promise<boolean> {
  const client = getSupabaseClient();
  if (!client) return false;
  const { error } = await client.storage
    .from(ticket.bucket)
    .uploadToSignedUrl(ticket.path, ticket.token, file, {
      contentType: file.type || 'audio/mpeg',
      upsert: false,
    });
  return !error;
}

export async function completeCatalogTrack(
  trackId: string,
  input?: { durationSecs?: number; coverUrl?: string | null }
): Promise<CatalogTrack | null> {
  const res = await callCatalogApi('complete_track', {
    trackId,
    durationSecs: input?.durationSecs,
    coverUrl: input?.coverUrl,
  });
  return res.status === 200 && res.data?.ok && res.data.track
    ? (res.data.track as CatalogTrack)
    : null;
}

export async function updateCatalogTrack(
  trackId: string,
  patch: Partial<Pick<CatalogTrack, 'title' | 'artist' | 'album' | 'duration_secs' | 'cover_url'>>
): Promise<CatalogTrack | null> {
  const res = await callCatalogApi('update_track', {
    trackId,
    title: patch.title,
    artist: patch.artist,
    album: patch.album,
    durationSecs: patch.duration_secs,
    coverUrl: patch.cover_url,
  });
  return res.status === 200 && res.data?.ok && res.data.track
    ? (res.data.track as CatalogTrack)
    : null;
}

export async function deleteCatalogTrack(trackId: string): Promise<boolean> {
  const res = await callCatalogApi('delete_track', { trackId });
  return res.status === 200 && Boolean(res.data?.ok);
}

export async function deleteCatalogAlbum(albumId: string): Promise<boolean> {
  const res = await callCatalogApi('delete_album', { albumId });
  return res.status === 200 && Boolean(res.data?.ok);
}

export async function getCatalogStreamUrl(trackId: string): Promise<string | null> {
  const res = await callCatalogApi('get_stream_url', { trackId });
  return res.status === 200 && res.data?.ok && typeof res.data.url === 'string'
    ? res.data.url
    : null;
}

export function catalogTrackToTrack(
  track: CatalogTrack,
  streamUrl: string,
  videoUrl?: string | null
): {
  id: string;
  title: string;
  artist: string;
  album: string;
  duration_secs: number;
  path_or_url: string;
  cover_art?: string | null;
  source: 'catalog';
  is_downloaded?: boolean;
  video_url?: string | null;
} {
  return {
    id: track.id,
    title: track.title,
    artist: track.artist,
    album: track.album || '',
    duration_secs: track.duration_secs || 0,
    path_or_url: streamUrl,
    cover_art: track.cover_url || null,
    source: 'catalog',
    is_downloaded: false,
    video_url: videoUrl || null,
  };
}

export async function resolveTrackArtwork(
  title: string,
  artist: string,
  album?: string
): Promise<string | null> {
  const cleanTitle = title.trim();
  const cleanArtist = artist.trim();
  if (!cleanTitle) return null;
  try {
    const url = await invoke<string | null>('resolve_track_artwork', {
      title: cleanTitle,
      artist: cleanArtist,
      album: album?.trim() || null,
    });
    if (url) return url;
  } catch {}
  try {
    const normalizedArtist = cleanArtist.toLowerCase();
    const normalizedTitle = cleanTitle.toLowerCase();
    const normalizedAlbum = (album || '').trim().toLowerCase();
    const searchArtwork = async (term: string, entity: 'song' | 'album') => {
      if (!term.trim()) return null;
      const res = await fetch(
        `https://itunes.apple.com/search?term=${encodeURIComponent(term)}&entity=${entity}&limit=8`
      );
      if (!res.ok) return null;
      const data = await res.json();
      const items = Array.isArray(data?.results) ? data.results : [];
      const best =
        items.find((item: any) => {
          const artist = String(item?.artistName || '').toLowerCase();
          const name = String(
            entity === 'album' ? item?.collectionName || '' : item?.trackName || ''
          ).toLowerCase();
          const artistOk = !normalizedArtist || artist.includes(normalizedArtist);
          const nameOk =
            entity === 'album'
              ? !normalizedAlbum || name.includes(normalizedAlbum) || normalizedAlbum.includes(name)
              : !normalizedTitle || name.includes(normalizedTitle) || normalizedTitle.includes(name);
          return artistOk && nameOk;
        }) || items[0];
      const raw = typeof best?.artworkUrl100 === 'string' ? best.artworkUrl100 : '';
      return raw ? raw.replace(/100x100bb/g, '600x600bb') : null;
    };

    const songUrl = await searchArtwork(
      [cleanArtist, cleanTitle].filter(Boolean).join(' '),
      'song'
    );
    if (songUrl) return songUrl;
    if (album) {
      const albumUrl = await searchArtwork(
        [cleanArtist, album].filter(Boolean).join(' '),
        'album'
      );
      if (albumUrl) return albumUrl;
    }
    return null;
  } catch {
    return null;
  }
}
