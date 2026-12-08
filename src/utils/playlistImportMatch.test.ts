import { describe, expect, it } from 'vitest';
import {
  detectExternalPlaylistProvider,
  pickBestYoutubeMatchForImportedTrack,
} from './playlistImportMatch';
import { SearchResult } from '../types';

describe('detectExternalPlaylistProvider', () => {
  it('detects YouTube and YouTube Music playlist URLs', () => {
    expect(
      detectExternalPlaylistProvider(
        'https://www.youtube.com/playlist?list=PLRBp0Fe2GpgnIh0AiYKh7o7HnYAej-5ph'
      )
    ).toBe('youtube');
    expect(
      detectExternalPlaylistProvider(
        'https://music.youtube.com/playlist?list=OLAK5uy_nTest12345&si=xyz'
      )
    ).toBe('youtube');
    expect(
      detectExternalPlaylistProvider('https://www.youtube.com/watch?v=abc123def45')
    ).toBeNull();
  });

  it('detects Spotify playlist, album, and short links', () => {
    expect(
      detectExternalPlaylistProvider(
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc'
      )
    ).toBe('spotify');
    expect(
      detectExternalPlaylistProvider(
        'https://open.spotify.com/intl-vi/album/65edimIChzNNK8VGn56pIK'
      )
    ).toBe('spotify');
    expect(detectExternalPlaylistProvider('https://spotify.link/testShort')).toBe('spotify');
    expect(
      detectExternalPlaylistProvider(
        'https://open.spotify.com/track/6gExa9cxGhE0TFvhcZrVfe'
      )
    ).toBeNull();
  });

  it('detects SoundCloud playlist, likes, track, and short links', () => {
    expect(
      detectExternalPlaylistProvider(
        'https://soundcloud.com/mrsuicidesheep/sets/chilled-vibes?si=abc123'
      )
    ).toBe('soundcloud');
    expect(
      detectExternalPlaylistProvider('https://on.soundcloud.com/xYz123Abc')
    ).toBe('soundcloud');
    expect(
      detectExternalPlaylistProvider('https://m.soundcloud.com/joji-official/likes')
    ).toBe('soundcloud');
    expect(detectExternalPlaylistProvider('https://soundcloud.com/')).toBeNull();
    expect(
      detectExternalPlaylistProvider('https://soundcloud.com/search?q=lofi')
    ).toBeNull();
  });
});

describe('pickBestYoutubeMatchForImportedTrack', () => {
  const makeCand = (
    id: string,
    title: string,
    artist: string,
    duration_secs: number
  ): SearchResult => ({
    title,
    artist,
    album: 'YouTube',
    duration_secs,
    source: 'youtube',
    url_or_id: id,
    thumbnail: `https://i.ytimg.com/vi/${id}/hqdefault.jpg`,
  });

  it('prefers matching official audio/duration over karaoke, slowed, or cover edits', () => {
    const picked = pickBestYoutubeMatchForImportedTrack(
      { title: 'SLOW DANCING IN THE DARK', artist: 'Joji', duration_secs: 209 },
      [
        makeCand('kara1111111', 'SLOW DANCING IN THE DARK (Karaoke Version)', 'Sing King', 210),
        makeCand('slow1111111', 'SLOW DANCING IN THE DARK (Slowed + Reverb)', 'LoFi Vibes', 245),
        makeCand('orig1111111', 'Joji - SLOW DANCING IN THE DARK (Official Audio)', '88rising', 209),
      ]
    );
    expect(picked?.url_or_id).toBe('orig1111111');
  });

  it('allows slowed or cover when the target title explicitly requests it', () => {
    const picked = pickBestYoutubeMatchForImportedTrack(
      { title: 'After Dark (Slowed + Reverb)', artist: 'Mr.Kitty', duration_secs: 285 },
      [
        makeCand('fast1111111', 'Mr.Kitty - After Dark', 'Mr.Kitty', 257),
        makeCand('slow2222222', 'Mr.Kitty - After Dark (Slowed + Reverb)', 'Mr.Kitty', 284),
      ]
    );
    expect(picked?.url_or_id).toBe('slow2222222');
  });
});
