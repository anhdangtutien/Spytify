import { describe, expect, it } from 'vitest';
import { isLocalVideoCandidate } from './trackUtils';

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
