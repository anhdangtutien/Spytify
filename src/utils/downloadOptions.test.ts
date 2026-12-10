import { describe, expect, it } from 'vitest';
import { Track } from '../types';
import {
  canTrackDownloadVideo,
  getDefaultAlbumChecklistIds,
  getTrackLocalDownloadState,
} from './downloadOptions';

const makeTrack = (overrides: Partial<Track>): Track => ({
  id: 'yt_1',
  title: 'Song One',
  artist: 'Artist A',
  album: 'Test Album',
  duration_secs: 200,
  path_or_url: 'yt_1',
  source: 'youtube',
  ...overrides,
});

describe('downloadOptions helpers', () => {
  it('allows video download only for youtube tracks', () => {
    expect(canTrackDownloadVideo({ source: 'youtube' })).toBe(true);
    expect(canTrackDownloadVideo({ source: 'soundcloud' })).toBe(false);
    expect(canTrackDownloadVideo({ source: 'audius' })).toBe(false);
    expect(canTrackDownloadVideo({ source: 'local' })).toBe(false);
    expect(canTrackDownloadVideo(null)).toBe(false);
  });

  it('distinguishes local audio-only (.m4a) from local video (.mp4)', () => {
    const onlineYt = makeTrack({ id: 'yt_abc', title: 'MV Track', artist: 'Singer X' });

    const localM4a = makeTrack({
      id: 'local_1',
      title: 'MV Track',
      artist: 'Singer X',
      source: 'local',
      path_or_url: 'E:\\Music\\Singer X - MV Track.m4a',
    });

    const localMp4 = makeTrack({
      id: 'local_2',
      title: 'MV Track',
      artist: 'Singer X',
      source: 'local',
      path_or_url: 'E:\\Music\\Singer X - MV Track.mp4',
    });

    expect(getTrackLocalDownloadState(onlineYt, [localM4a])).toEqual({
      hasLocalAudio: true,
      hasLocalVideo: false,
    });

    expect(getTrackLocalDownloadState(onlineYt, [localM4a, localMp4])).toEqual({
      hasLocalAudio: true,
      hasLocalVideo: true,
    });
  });

  it('pre-selects only missing items per format mode and allows upgrading m4a tracks to video mp4', () => {
    const ytAudioDownloaded = makeTrack({
      id: 'yt_has_m4a',
      title: 'Audio Only Downloaded',
      artist: 'Artist 1',
      path_or_url: 'yt_has_m4a',
      source: 'youtube',
    });
    const ytVideoDownloaded = makeTrack({
      id: 'yt_has_mp4',
      title: 'Video Already Downloaded',
      artist: 'Artist 2',
      path_or_url: 'yt_has_mp4',
      source: 'youtube',
    });
    const ytNotDownloaded = makeTrack({
      id: 'yt_new',
      title: 'Brand New',
      artist: 'Artist 3',
      path_or_url: 'yt_new',
      source: 'youtube',
    });
    const scAudioDownloaded = makeTrack({
      id: 'sc_done',
      title: 'SC Song',
      artist: 'Artist 4',
      source: 'soundcloud',
      path_or_url: 'https://soundcloud.com/artist4/sc-song',
    });
    const pureLocal = makeTrack({
      id: 'local_pure',
      title: 'Local Original',
      artist: 'Artist 5',
      source: 'local',
      path_or_url: 'E:\\Music\\local.mp3',
    });

    const localLibrary: Track[] = [
      makeTrack({
        id: 'local_m4a',
        title: 'Audio Only Downloaded',
        artist: 'Artist 1',
        source: 'local',
        path_or_url: 'E:\\Music\\Artist 1 - Audio Only Downloaded.m4a',
      }),
      makeTrack({
        id: 'local_mp4',
        title: 'Video Already Downloaded',
        artist: 'Artist 2',
        source: 'local',
        path_or_url: 'E:\\Music\\Artist 2 - Video Already Downloaded.mp4',
      }),
      makeTrack({
        id: 'local_sc',
        title: 'SC Song',
        artist: 'Artist 4',
        source: 'local',
        path_or_url: 'E:\\Music\\Artist 4 - SC Song.mp3',
      }),
      pureLocal,
    ];

    const albumTracks = [
      ytAudioDownloaded,
      ytVideoDownloaded,
      ytNotDownloaded,
      scAudioDownloaded,
      pureLocal,
    ];

    // Audio mode: only yt_new is missing audio
    expect(getDefaultAlbumChecklistIds(albumTracks, localLibrary, 'audio')).toEqual(['yt_new']);

    // Video mode: yt_has_m4a is also selected so user can download MP4 video version, while yt_has_mp4 & sc_done are skipped
    expect(getDefaultAlbumChecklistIds(albumTracks, localLibrary, 'video')).toEqual([
      'yt_has_m4a',
      'yt_new',
    ]);
  });
});
