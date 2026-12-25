import { describe, expect, it } from 'vitest';
import { isTrackLiveBroadcast } from './liveTrack';

const base = {
  source: 'youtube' as const,
  title: 'Some regular video',
  album: 'YouTube',
  duration_secs: 0 as number,
};

describe('isTrackLiveBroadcast', () => {
  it('treats a YouTube item without duration as live', () => {
    expect(isTrackLiveBroadcast({ ...base })).toBe(true);
    expect(isTrackLiveBroadcast({ ...base, duration_secs: -1 })).toBe(true);
  });

  it('never marks non-YouTube sources as live', () => {
    expect(isTrackLiveBroadcast({ ...base, source: 'local' })).toBe(false);
    expect(isTrackLiveBroadcast({ ...base, source: 'soundcloud' })).toBe(false);
    expect(isTrackLiveBroadcast(null)).toBe(false);
    expect(isTrackLiveBroadcast(undefined)).toBe(false);
  });

  it('honours the explicit is_live flag over the duration heuristic', () => {
    // Channel-RSS videos have no duration yet but are regular uploads.
    expect(isTrackLiveBroadcast({ ...base, is_live: false })).toBe(false);
    expect(isTrackLiveBroadcast({ ...base, duration_secs: 203, is_live: true })).toBe(true);
  });

  it('treats a YouTube item with a real duration as a regular video', () => {
    expect(isTrackLiveBroadcast({ ...base, duration_secs: 245 })).toBe(false);
  });

  it('detects 24/7 radio streams even when a filler duration is present', () => {
    expect(
      isTrackLiveBroadcast({
        ...base,
        title: 'sleep lofi radio 🌊 relaxing music to chill',
        duration_secs: 210,
      })
    ).toBe(true);
    expect(
      isTrackLiveBroadcast({
        ...base,
        title: 'lofi hip hop radio 📚 beats to relax/study to [LIVE 24/7]',
        duration_secs: 0,
      })
    ).toBe(true);
  });

  it('keeps recorded live sessions seekable', () => {
    expect(
      isTrackLiveBroadcast({ ...base, title: 'Live at Wembley 1986', duration_secs: 4200 })
    ).toBe(false);
    expect(
      isTrackLiveBroadcast({ ...base, title: 'Acoustic Live Session', duration_secs: 0 })
    ).toBe(false);
  });

  it('ignores the on-demand queue album pseudo-source', () => {
    expect(isTrackLiveBroadcast({ ...base, album: 'On-Demand Music Queue' })).toBe(false);
  });
});
