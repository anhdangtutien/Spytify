import { describe, expect, it } from 'vitest';
import { pickBestItunesArtistArtwork } from './artistAvatars';

describe('pickBestItunesArtistArtwork', () => {
  it('picks the target artist own track artwork and rejects a featured track by another artist at index 0', () => {
    const results = [
      {
        artistName: 'Don Toliver',
        trackName: 'Leave This Moment (feat. Malcolm Todd)',
        artworkUrl100: 'https://is1-ssl.mzstatic.com/image/thumb/don-toliver-car/100x100bb.jpg',
      },
      {
        artistName: 'Malcolm Todd',
        trackName: 'Earrings',
        artworkUrl100: 'https://is1-ssl.mzstatic.com/image/thumb/malcolm-earrings/100x100bb.jpg',
      },
    ];

    expect(pickBestItunesArtistArtwork(results, 'Malcolm Todd')).toBe(
      'https://is1-ssl.mzstatic.com/image/thumb/malcolm-earrings/600x600bb.jpg'
    );
  });

  it('returns null if only tracks by other primary artists exist', () => {
    const results = [
      {
        artistName: 'Don Toliver',
        trackName: 'Leave This Moment (feat. Malcolm Todd)',
        artworkUrl100: 'https://is1-ssl.mzstatic.com/image/thumb/don-toliver-car/100x100bb.jpg',
      },
    ];

    expect(pickBestItunesArtistArtwork(results, 'Malcolm Todd')).toBeNull();
  });
});
