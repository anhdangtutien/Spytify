import { describe, expect, it } from 'vitest';
import { Track } from '../types';
import {
  PLAYED_ONLINE_TRACKS_KEY,
  filterPlayedTracksByOnlineSource,
  isOnlineStreamSource,
  loadPlayedOnlineTracks,
  markPlayedOnlineTrackDownloaded,
  recordPlayedOnlineTrack,
  savePlayedOnlineTracks,
} from './playedOnlineLibrary';

function createMemoryStorage(seed: Record<string, string> = {}) {
  const map = new Map<string, string>(Object.entries(seed));
  return {
    getItem: (key: string) => (map.has(key) ? map.get(key)! : null),
    setItem: (key: string, value: string) => {
      map.set(key, String(value));
    },
  };
}

function makeTrack(overrides: Partial<Track>): Track {
  return {
    id: overrides.id || 'yt_1',
    title: overrides.title || 'Sample Song',
    artist: overrides.artist || 'Sample Artist',
    album: overrides.album || 'Single',
    duration_secs: overrides.duration_secs ?? 200,
    path_or_url: overrides.path_or_url || 'https://youtu.be/abc123',
    source: overrides.source || 'youtube',
    is_downloaded: overrides.is_downloaded,
  };
}

describe('playedOnlineLibrary', () => {
  it('identifies online stream sources and ignores local tracks when recording played songs', () => {
    expect(isOnlineStreamSource('youtube')).toBe(true);
    expect(isOnlineStreamSource('soundcloud')).toBe(true);
    expect(isOnlineStreamSource('audius')).toBe(true);
    expect(isOnlineStreamSource('local')).toBe(false);

    const localTrack = makeTrack({ id: 'local_1', title: 'Local Song', source: 'local', path_or_url: 'C:/Music/a.mp3' });
    const initial: Track[] = [];
    expect(recordPlayedOnlineTrack(initial, localTrack)).toBe(initial);

    const yt = makeTrack({ id: 'yt_1', title: 'Song A', artist: 'Artist A', source: 'youtube', path_or_url: 'vidA' });
    const sc = makeTrack({ id: 'sc_1', title: 'Song B', artist: 'Artist B', source: 'soundcloud', path_or_url: 'scUrlB' });
    const au = makeTrack({ id: 'au_1', title: 'Song C', artist: 'Artist C', source: 'audius', path_or_url: 'auUrlC' });

    let list = recordPlayedOnlineTrack([], yt);
    list = recordPlayedOnlineTrack(list, sc);
    list = recordPlayedOnlineTrack(list, au);

    expect(list.map(t => t.id)).toEqual(['au_1', 'sc_1', 'yt_1']);
  });

  it('keeps most recently played track first, deduplicates, and preserves is_downloaded flag', () => {
    const first = makeTrack({
      id: 'yt_idol',
      title: 'YOASOBI - Idol',
      artist: 'YOASOBI',
      source: 'youtube',
      path_or_url: 'ZRtdQ_FNjPU',
      is_downloaded: true,
    });
    const other = makeTrack({
      id: 'yt_2',
      title: 'Other Track',
      artist: 'Another Artist',
      source: 'youtube',
      path_or_url: 'xyz999',
    });
    const replayedWithoutDownloadFlag = makeTrack({
      id: 'yt_idol_alt',
      title: 'YOASOBI - Idol',
      artist: 'YOASOBI',
      source: 'youtube',
      path_or_url: 'ZRtdQ_FNjPU',
    });

    let list = recordPlayedOnlineTrack([], first);
    list = recordPlayedOnlineTrack(list, other);
    list = recordPlayedOnlineTrack(list, replayedWithoutDownloadFlag);

    expect(list).toHaveLength(2);
    expect(list[0].title).toBe('YOASOBI - Idol');
    expect(list[0].is_downloaded).toBe(true);
    expect(list[1].id).toBe('yt_2');
  });

  it('isolates youtube, soundcloud, and audius strictly when filtering', () => {
    const list = [
      makeTrack({ id: 'yt_1', title: 'YT Song', source: 'youtube', path_or_url: 'yt1' }),
      makeTrack({ id: 'sc_1', title: 'SC Song', source: 'soundcloud', path_or_url: 'sc1' }),
      makeTrack({ id: 'au_1', title: 'AU Song', source: 'audius', path_or_url: 'au1' }),
    ];

    expect(filterPlayedTracksByOnlineSource(list, 'youtube').map(t => t.id)).toEqual(['yt_1']);
    expect(filterPlayedTracksByOnlineSource(list, 'soundcloud').map(t => t.id)).toEqual(['sc_1']);
    expect(filterPlayedTracksByOnlineSource(list, 'audius').map(t => t.id)).toEqual(['au_1']);
  });

  it('marks existing played tracks as downloaded without adding unplayed tracks', () => {
    const played = makeTrack({ id: 'yt_1', title: 'Played Track', source: 'youtube', path_or_url: 'p1' });
    const unplayed = makeTrack({ id: 'yt_unplayed', title: 'Unplayed Track', source: 'youtube', path_or_url: 'u1' });

    const unchanged = markPlayedOnlineTrackDownloaded([played], unplayed);
    expect(unchanged).toHaveLength(1);
    expect(unchanged[0].id).toBe('yt_1');
    expect(unchanged[0].is_downloaded).toBeUndefined();

    const updated = markPlayedOnlineTrackDownloaded([played], played);
    expect(updated).toHaveLength(1);
    expect(updated[0].is_downloaded).toBe(true);
  });

  it('round-trips persistence and drops invalid or local records on load', () => {
    const storage = createMemoryStorage({
      [PLAYED_ONLINE_TRACKS_KEY]: JSON.stringify([
        makeTrack({ id: 'yt_ok', title: 'Valid YT', source: 'youtube', path_or_url: 'v1' }),
        makeTrack({ id: 'loc_skip', title: 'Local Skip', source: 'local', path_or_url: 'C:/a.mp3' }),
        { bad: true },
      ]),
    });

    const loaded = loadPlayedOnlineTracks(storage);
    expect(loaded.map(t => t.id)).toEqual(['yt_ok']);

    const sc = makeTrack({ id: 'sc_ok', title: 'Valid SC', source: 'soundcloud', path_or_url: 'sc1' });
    savePlayedOnlineTracks([sc, ...loaded], storage);
    expect(loadPlayedOnlineTracks(storage).map(t => t.id)).toEqual(['sc_ok', 'yt_ok']);
  });
});
