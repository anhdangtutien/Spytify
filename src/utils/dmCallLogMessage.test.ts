import { describe, expect, it } from 'vitest';
import {
  DM_CALL_LOG_PREFIX,
  encodeDmCallLogContent,
  formatDmCallLogText,
  parseDmCallLogContent,
} from './dmCallLogMessage';

describe('dmCallLogMessage', () => {
  it('encodes and parses active and ended call logs cleanly', () => {
    const activeEncoded = encodeDmCallLogContent({ status: 'active' });
    expect(activeEncoded.startsWith(DM_CALL_LOG_PREFIX)).toBe(true);
    expect(parseDmCallLogContent(activeEncoded)).toEqual({ status: 'active' });

    const endedEncoded = encodeDmCallLogContent({ status: 'ended', durationSec: 42.6 });
    expect(parseDmCallLogContent(endedEncoded)).toEqual({
      status: 'ended',
      durationSec: 43,
    });
  });

  it('returns null for normal messages and malformed payloads', () => {
    expect(parseDmCallLogContent(null)).toBeNull();
    expect(parseDmCallLogContent(undefined)).toBeNull();
    expect(parseDmCallLogContent('hello world')).toBeNull();
    expect(parseDmCallLogContent(`${DM_CALL_LOG_PREFIX}{not_json}`)).toBeNull();
    expect(parseDmCallLogContent(`${DM_CALL_LOG_PREFIX}{"status":"unknown"}`)).toBeNull();
  });

  it('formats active, few seconds, minutes, and hours across languages', () => {
    expect(formatDmCallLogText({ status: 'active' }, 'vi')).toBe('đã bắt đầu cuộc gọi.');
    expect(formatDmCallLogText({ status: 'active' }, 'en-US')).toBe('started a call.');
    expect(formatDmCallLogText({ status: 'active' }, 'ja')).toBe('通話を開始しました。');

    expect(formatDmCallLogText({ status: 'ended', durationSec: 12 }, 'vi')).toBe(
      'đã bắt đầu cuộc gọi kéo dài trong vài giây.'
    );
    expect(formatDmCallLogText({ status: 'ended', durationSec: 12 }, 'en-US')).toBe(
      'started a call that lasted a few seconds.'
    );

    expect(formatDmCallLogText({ status: 'ended', durationSec: 60 }, 'en-US')).toBe(
      'started a call that lasted 1 minute.'
    );
    expect(formatDmCallLogText({ status: 'ended', durationSec: 300 }, 'vi')).toBe(
      'đã bắt đầu cuộc gọi kéo dài 5 phút.'
    );

    expect(formatDmCallLogText({ status: 'ended', durationSec: 3600 }, 'vi')).toBe(
      'đã bắt đầu cuộc gọi kéo dài 1 giờ.'
    );
    expect(formatDmCallLogText({ status: 'ended', durationSec: 4500 }, 'en-US')).toBe(
      'started a call that lasted 1 hour 15 minutes.'
    );
  });
});
