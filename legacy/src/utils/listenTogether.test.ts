import { describe, expect, it } from 'vitest';
import {
  DOWNLOAD_SPYTIFY_URL,
  LISTEN_TOGETHER_WEB_URL,
  buildDiscordRpcButtons,
  buildListenTogetherUrl,
  buildSpytifyDeepLinkFromSearch,
  parseListenTogetherDeepLink,
  sanitizeHttpsImageUrl,
  sanitizeListenRoomId,
  sanitizeListenTrackId,
} from './listenTogether';

describe('listenTogether utilities', () => {
  it('builds a compact HTTPS listen URL <= 512 chars and strips youtube_ prefix', () => {
    const url = buildListenTogetherUrl({
      roomId: 'spy_ab12cd34',
      hostName: 'Nguyễn Minh Hoàng Anh Vũ',
      track: {
        id: 'youtube_dQw4w9WgXcQ',
        title: 'PIXELATED KISSES (Extended Deluxe Studio Remaster Live Version Feat. Special Guests)',
        artist: 'Joji & Very Long Featured Collaborator Artist Name Here',
        source: 'youtube',
        path_or_url: 'youtube_dQw4w9WgXcQ',
      },
      currentTimeSecs: 24.8,
      isPlaying: true,
      nowMs: 1_700_000_000_000,
    });

    expect(url.startsWith(`${LISTEN_TOGETHER_WEB_URL}?`)).toBe(true);
    expect(url.length).toBeLessThanOrEqual(512);

    const parsed = parseListenTogetherDeepLink(url, 1_700_000_012_000);
    expect(parsed).not.toBeNull();
    expect(parsed?.roomId).toBe('spy_ab12cd34');
    expect(parsed?.source).toBe('youtube');
    expect(parsed?.trackId).toBe('dQw4w9WgXcQ');
    expect(parsed?.elapsedSecs).toBe(24);
    expect(parsed?.effectiveTimeSecs).toBe(36);
    expect(parsed?.isPlaying).toBe(true);
  });

  it('never leaks local filesystem paths into Discord button URLs', () => {
    const url = buildListenTogetherUrl({
      roomId: 'spy_local99',
      hostName: 'Scout',
      track: {
        id: 'local_1234',
        title: 'Glimpse of Us',
        artist: 'Joji',
        source: 'local',
        path_or_url: 'C:\\Users\\scout\\Music\\SecretFolder\\Joji - Glimpse of Us.flac',
      },
      currentTimeSecs: 45,
      isPlaying: false,
      nowMs: 1_700_000_000_000,
    });

    expect(url).not.toContain('Users');
    expect(url).not.toContain('SecretFolder');
    expect(url).not.toContain('.flac');

    const parsed = parseListenTogetherDeepLink(url, 1_700_000_060_000);
    expect(parsed?.source).toBe('local');
    expect(parsed?.trackId).toBeNull();
    expect(parsed?.title).toBe('Glimpse of Us');
    expect(parsed?.artist).toBe('Joji');
    // Paused track should not advance elapsed time
    expect(parsed?.effectiveTimeSecs).toBe(45);
  });

  it('supports spytify://listen deep link round-trip and rejects untrusted origins or schemes', () => {
    const webUrl = buildListenTogetherUrl({
      roomId: 'spy_test123',
      hostName: 'Scout',
      track: {
        id: 'au_9876',
        title: 'Sanctuary',
        artist: 'Joji',
        source: 'audius',
        path_or_url: 'au_9876',
      },
      currentTimeSecs: 10,
      isPlaying: true,
      nowMs: 1_700_000_000_000,
    });
    const search = new URL(webUrl).search;
    const deepLink = buildSpytifyDeepLinkFromSearch(search);
    expect(deepLink.startsWith('spytify://listen?')).toBe(true);

    const parsed = parseListenTogetherDeepLink(deepLink, 1_700_000_005_000);
    expect(parsed?.source).toBe('audius');
    expect(parsed?.trackId).toBe('au_9876');
    expect(parsed?.effectiveTimeSecs).toBe(15);

    expect(parseListenTogetherDeepLink('javascript:alert(1)')).toBeNull();
    expect(parseListenTogetherDeepLink('https://evil.example.com/listen.html?s=yt&id=abc')).toBeNull();
    expect(parseListenTogetherDeepLink('spytify://unknown-route?s=yt&id=abc')).toBeNull();
  });

  it('builds up to 2 Discord RPC buttons including Download fallback', () => {
    const buttons = buildDiscordRpcButtons('https://www.spytify.stream/listen.html?s=yt&id=dQw4w9WgXcQ');
    expect(buttons).toEqual([
      {
        label: 'Cùng nghe trên Spytify',
        url: 'https://www.spytify.stream/listen.html?s=yt&id=dQw4w9WgXcQ',
      },
      {
        label: 'Tải Spytify',
        url: DOWNLOAD_SPYTIFY_URL,
      },
    ]);
  });

  it('strictly validates track IDs, room IDs, and HTTPS cover images against SSRF/injection payloads', () => {
    expect(sanitizeListenTrackId('audius', 'http://127.0.0.1:8080/admin')).toBeNull();
    expect(sanitizeListenTrackId('soundcloud', 'https://evil.com/track')).toBeNull();
    expect(sanitizeListenTrackId('youtube', '../../bad-yt-id')).toBeNull();
    expect(sanitizeListenTrackId('youtube', 'dQw4w9WgXcQ')).toBe('dQw4w9WgXcQ');
    expect(sanitizeListenTrackId('soundcloud', 'https://soundcloud.com/joji/slow-dancing')).toBe(
      'https://soundcloud.com/joji/slow-dancing'
    );
    expect(sanitizeListenTrackId('audius', 'D7KyD')).toBe('D7KyD');
    expect(sanitizeListenTrackId('audius', 'https://dn1.audius.co/v1/tracks/123/stream')).toBe(
      'https://dn1.audius.co/v1/tracks/123/stream'
    );

    expect(sanitizeListenRoomId('spy_0a1b2c3d4e5f6789')).toBe('spy_0a1b2c3d4e5f6789');
    expect(sanitizeListenRoomId('../bad_room')).toBeNull();

    expect(sanitizeHttpsImageUrl('javascript:alert(1)')).toBeNull();
    expect(sanitizeHttpsImageUrl('http://127.0.0.1/a.png')).toBeNull();
    expect(sanitizeHttpsImageUrl('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg')).toBe(
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'
    );

    const dirtyDeepLink = parseListenTogetherDeepLink(
      'spytify://listen?r=bad_room&s=au&id=http://127.0.0.1:8080/admin&ti=TestSong'
    );
    expect(dirtyDeepLink?.roomId).toBeNull();
    expect(dirtyDeepLink?.trackId).toBeNull();
    expect(dirtyDeepLink?.title).toBe('TestSong');
  });
});
