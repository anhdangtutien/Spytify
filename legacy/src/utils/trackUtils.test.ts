import { describe, expect, it } from 'vitest';
import { isLocalVideoCandidate, optimizeThumbnailUrl } from './trackUtils';

describe('isLocalVideoCandidate', () => {
  it('returns true for local .mp4 paths regardless of case or separators', () => {
    expect(
      isLocalVideoCandidate({
        id: 'local_1',
        source: 'local',
        path_or_url: 'C:\\Users\\Music\\Daft Punk - One More Time.mp4',
      })
    ).toBe(true);

    expect(
      isLocalVideoCandidate({
        id: 'local_2',
        source: 'local',
        path_or_url: '/Users/music/Video Clip.MP4?t=123',
      })
    ).toBe(true);
  });

  it('returns true when web-imported track stores blob: URL with .mp4 id', () => {
    expect(
      isLocalVideoCandidate({
        id: 'local_file_demo_42000.mp4',
        source: 'local',
        path_or_url: 'indexeddb://local_file_demo_42000.mp4',
      })
    ).toBe(true);

    expect(
      isLocalVideoCandidate({
        id: 'local_file_demo_42000.mp4',
        source: 'local',
        path_or_url: 'blob:http://localhost:5173/abc-123',
      })
    ).toBe(true);
  });

  it('returns false for audio-only local formats, non-local sources, or nullish tracks', () => {
    expect(
      isLocalVideoCandidate({
        id: 'local_m4a',
        source: 'local',
        path_or_url: 'E:\\Music\\Song.m4a',
      })
    ).toBe(false);

    expect(
      isLocalVideoCandidate({
        id: 'local_mp3',
        source: 'local',
        path_or_url: 'E:\\Music\\Song.mp3',
      })
    ).toBe(false);

    expect(
      isLocalVideoCandidate({
        id: 'yt_1',
        source: 'youtube',
        path_or_url: 'https://example.com/video.mp4',
      })
    ).toBe(false);

    expect(isLocalVideoCandidate(null)).toBe(false);
    expect(isLocalVideoCandidate(undefined)).toBe(false);
  });
});

describe('optimizeThumbnailUrl', () => {
  it('downsizes oversized mzstatic, dzcdn, sndcdn, and YouTube covers for thumb and card presets while keeping hero full-res', () => {
    const apple = 'https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/aa/bb/1200x1200bb.jpg';
    expect(optimizeThumbnailUrl(apple, undefined, 'thumb')).toBe(
      'https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/aa/bb/200x200bb.jpg'
    );
    expect(optimizeThumbnailUrl(apple, undefined, 'card')).toBe(
      'https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/aa/bb/400x400bb.jpg'
    );
    expect(optimizeThumbnailUrl(apple, undefined, 'hero')).toBe(apple);

    const deezer = 'https://e-cdns-images.dzcdn.net/images/cover/abc123/1000x1000-000000-80-0-0.jpg';
    expect(optimizeThumbnailUrl(deezer, undefined, 'thumb')).toBe(
      'https://e-cdns-images.dzcdn.net/images/cover/abc123/250x250-000000-80-0-0.jpg'
    );
    expect(optimizeThumbnailUrl(deezer, undefined, 'card')).toBe(
      'https://e-cdns-images.dzcdn.net/images/cover/abc123/500x500-000000-80-0-0.jpg'
    );

    const sc = 'https://i1.sndcdn.com/artworks-12345-abcde-original.jpg';
    expect(optimizeThumbnailUrl(sc, undefined, 'thumb')).toBe(
      'https://i1.sndcdn.com/artworks-12345-abcde-t300x300.jpg'
    );
    expect(optimizeThumbnailUrl(sc, undefined, 'card')).toBe(
      'https://i1.sndcdn.com/artworks-12345-abcde-t500x500.jpg'
    );

    const yt = 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg';
    expect(optimizeThumbnailUrl(yt, undefined, 'thumb')).toBe(
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg'
    );
    expect(optimizeThumbnailUrl(yt, undefined, 'hero')).toBe(yt);
  });

  it('does not upscale already small CDN covers', () => {
    const smallApple = 'https://is1-ssl.mzstatic.com/image/thumb/Music/100x100bb.jpg';
    expect(optimizeThumbnailUrl(smallApple, undefined, 'card')).toBe(smallApple);
  });
});
