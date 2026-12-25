import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  clearSpytifyApiToken,
  isSpytifyApiTokenValid,
  registerSupabaseTokenProvider,
  saveSpytifyApiToken,
} from './apiAuth';
import {
  catalogTrackToTrack,
  deleteCatalogTrack,
  fetchCatalogDetailed,
  invalidateCatalogCache,
} from './catalog';

function makeSpytifyToken(sub: string, expSec: number): string {
  const payload = btoa(JSON.stringify({ sub, exp: expSec }))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/g, '');
  return `spytify_v1.${payload}.sig`;
}

describe('catalog caching & session persistence', () => {
  const originalFetch = globalThis.fetch;

  beforeEach(() => {
    invalidateCatalogCache();
    clearSpytifyApiToken();
    registerSupabaseTokenProvider(async () => null);
  });

  afterEach(() => {
    globalThis.fetch = originalFetch;
    vi.restoreAllMocks();
  });

  it('validates spytify_v1 token expiry and subject', () => {
    const now = Math.floor(Date.now() / 1000);
    const fresh = makeSpytifyToken('u1', now + 7200);
    const expired = makeSpytifyToken('u1', now - 10);
    expect(isSpytifyApiTokenValid(fresh, 60, 'u1')).toBe(true);
    expect(isSpytifyApiTokenValid(fresh, 60, 'u2')).toBe(false);
    expect(isSpytifyApiTokenValid(expired, 0, 'u1')).toBe(false);
    expect(isSpytifyApiTokenValid('not-a-token')).toBe(false);
  });

  it('deduplicates concurrent list_catalog calls, caches results, and invalidates on mutation', async () => {
    const now = Math.floor(Date.now() / 1000);
    saveSpytifyApiToken(makeSpytifyToken('u1', now + 86400));

    const fetchMock = vi.fn().mockImplementation(async () => ({
      status: 200,
      json: async () => ({
        ok: true,
        isAdmin: false,
        myArtist: null,
        artistSubmissions: [],
        artists: [{ id: 'a1', user_id: 'u1', stage_name: 'tyrise', bio: '', status: 'approved' }],
        albums: [],
        tracks: [],
      }),
    }));
    globalThis.fetch = fetchMock as any;

    const [r1, r2] = await Promise.all([
      fetchCatalogDetailed(false),
      fetchCatalogDetailed(false),
    ]);
    expect(r1.data?.artists).toHaveLength(1);
    expect(r2.data?.artists).toHaveLength(1);
    expect(fetchMock).toHaveBeenCalledTimes(1);

    // Subsequent call within TTL hits cache without fetching
    const r3 = await fetchCatalogDetailed(false);
    expect(r3.data?.artists).toHaveLength(1);
    expect(fetchMock).toHaveBeenCalledTimes(1);

    // Mutation invalidates cache so next fetch hits network
    await deleteCatalogTrack('trk_123');
    await fetchCatalogDetailed(false);
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it('falls back to valid spytify_v1 token when Supabase token gets 401', async () => {
    const now = Math.floor(Date.now() / 1000);
    const longToken = makeSpytifyToken('u1', now + 86400);
    saveSpytifyApiToken(longToken);
    registerSupabaseTokenProvider(async () => 'stale-supabase-jwt');

    const seenAuthHeaders: string[] = [];
    const fetchMock = vi.fn().mockImplementation(async (_url: string, init?: RequestInit) => {
      const auth = (init?.headers as Record<string, string>)?.Authorization || '';
      seenAuthHeaders.push(auth);
      if (auth === 'Bearer stale-supabase-jwt') {
        return { status: 401, json: async () => ({ ok: false, error: 'expired' }) };
      }
      return {
        status: 200,
        json: async () => ({
          ok: true,
          isAdmin: false,
          myArtist: null,
          artistSubmissions: [],
          artists: [],
          albums: [],
          tracks: [],
        }),
      };
    });
    globalThis.fetch = fetchMock as any;

    const res = await fetchCatalogDetailed(false);
    expect(res.status).toBe(200);
    expect(seenAuthHeaders).toEqual(['Bearer stale-supabase-jwt', `Bearer ${longToken}`]);
  });

  it('uses the album cover for catalog tracks that have no cover of their own', () => {
    const baseTrack = {
      id: 'trk_1',
      album_id: 'alb_1',
      track_no: 1,
      title: 'Sea',
      artist: 'tyrise',
      album: 'Seasons',
      duration_secs: 200,
      cover_url: null,
      status: 'published',
    };

    const inherited = catalogTrackToTrack(baseTrack, 'https://cdn.example/sea.mp3', null, 'https://cdn.example/album-cover.jpg');
    expect(inherited.cover_art).toBe('https://cdn.example/album-cover.jpg');

    const ownCover = catalogTrackToTrack(
      { ...baseTrack, cover_url: 'https://cdn.example/track-cover.jpg' },
      'https://cdn.example/sea.mp3',
      null,
      'https://cdn.example/album-cover.jpg'
    );
    expect(ownCover.cover_art).toBe('https://cdn.example/track-cover.jpg');

    const noCover = catalogTrackToTrack(baseTrack, 'https://cdn.example/sea.mp3');
    expect(noCover.cover_art).toBeNull();
  });
});
