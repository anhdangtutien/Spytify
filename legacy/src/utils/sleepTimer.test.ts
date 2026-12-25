import { describe, expect, it } from 'vitest';
import {
  MAX_CUSTOM_SLEEP_MINUTES,
  SLEEP_TIMER_END_OF_ALBUM,
  SLEEP_TIMER_END_OF_TRACK,
  formatSleepDurationLabel,
  formatSleepTimerRemaining,
  parseCustomSleepMinutes,
  shouldStopAtEndOfAlbum,
} from './sleepTimer';

describe('sleepTimer', () => {
  it('parses custom hours and minutes accurately and clamps to 24h', () => {
    expect(parseCustomSleepMinutes('', '25')).toBe(25);
    expect(parseCustomSleepMinutes('2', '')).toBe(120);
    expect(parseCustomSleepMinutes('1', '45')).toBe(105);
    expect(parseCustomSleepMinutes('30', '0')).toBe(MAX_CUSTOM_SLEEP_MINUTES);
    expect(parseCustomSleepMinutes('0', '2000')).toBe(MAX_CUSTOM_SLEEP_MINUTES);

    expect(parseCustomSleepMinutes('', '')).toBeNull();
    expect(parseCustomSleepMinutes('0', '0')).toBeNull();
    expect(parseCustomSleepMinutes('-1', '15')).toBeNull();
    expect(parseCustomSleepMinutes('abc', '10')).toBeNull();
    expect(parseCustomSleepMinutes('1', '1.5')).toBeNull();
  });

  it('formats duration labels cleanly across languages', () => {
    expect(formatSleepDurationLabel(25, 'vi')).toBe('25 phút');
    expect(formatSleepDurationLabel(1, 'en-US')).toBe('1 minute');
    expect(formatSleepDurationLabel(25, 'en-US')).toBe('25 minutes');
    expect(formatSleepDurationLabel(60, 'vi')).toBe('1 giờ');
    expect(formatSleepDurationLabel(90, 'vi')).toBe('1 giờ 30 phút');
    expect(formatSleepDurationLabel(90, 'en-US')).toBe('1h 30m');
  });

  it('formats remaining sleep timer for off, end of track, end of album, M:SS, and H:MM:SS', () => {
    expect(formatSleepTimerRemaining(null, null, 'vi')).toBe('Tắt');
    expect(formatSleepTimerRemaining(null, null, 'en-US')).toBe('Off');

    expect(formatSleepTimerRemaining(SLEEP_TIMER_END_OF_TRACK, null, 'vi')).toBe('Hết bài');
    expect(formatSleepTimerRemaining(SLEEP_TIMER_END_OF_TRACK, null, 'en-US', true)).toBe('End');

    expect(formatSleepTimerRemaining(SLEEP_TIMER_END_OF_ALBUM, null, 'vi')).toBe('Hết album');
    expect(formatSleepTimerRemaining(SLEEP_TIMER_END_OF_ALBUM, null, 'en-US')).toBe('End of album');
    expect(formatSleepTimerRemaining(SLEEP_TIMER_END_OF_ALBUM, null, 'en-US', true)).toBe('Album');

    expect(formatSleepTimerRemaining(15, 899, 'vi')).toBe('14:59');
    expect(formatSleepTimerRemaining(90, 5405, 'en-US')).toBe('1:30:05');
    expect(formatSleepTimerRemaining(45, null, 'vi')).toBe('45m');
  });

  it('stops only on natural track end at the last track when set to end of album', () => {
    const queue = [
      { id: 't1', title: 'Track 1', artist: 'Artist A' },
      { id: 't2', title: 'Track 2', artist: 'Artist A' },
      { id: 't3', title: 'Track 3', artist: 'Artist A' },
    ];

    // Manual skip should not trigger end-of-album stop
    expect(
      shouldStopAtEndOfAlbum({
        currentTrack: queue[2],
        queue,
        isManualSkip: true,
        sleepTimerMinutes: SLEEP_TIMER_END_OF_ALBUM,
      })
    ).toBe(false);

    // Non-album timer should not trigger
    expect(
      shouldStopAtEndOfAlbum({
        currentTrack: queue[2],
        queue,
        isManualSkip: false,
        sleepTimerMinutes: 30,
      })
    ).toBe(false);

    // Middle of album continues playing
    expect(
      shouldStopAtEndOfAlbum({
        currentTrack: queue[0],
        queue,
        isManualSkip: false,
        sleepTimerMinutes: SLEEP_TIMER_END_OF_ALBUM,
      })
    ).toBe(false);
    expect(
      shouldStopAtEndOfAlbum({
        currentTrack: queue[1],
        queue,
        isManualSkip: false,
        sleepTimerMinutes: SLEEP_TIMER_END_OF_ALBUM,
      })
    ).toBe(false);

    // Last track stops playback
    expect(
      shouldStopAtEndOfAlbum({
        currentTrack: queue[2],
        queue,
        isManualSkip: false,
        sleepTimerMinutes: SLEEP_TIMER_END_OF_ALBUM,
      })
    ).toBe(true);

    // Empty queue stops playback
    expect(
      shouldStopAtEndOfAlbum({
        currentTrack: queue[0],
        queue: [],
        isManualSkip: false,
        sleepTimerMinutes: SLEEP_TIMER_END_OF_ALBUM,
      })
    ).toBe(true);
  });
});
