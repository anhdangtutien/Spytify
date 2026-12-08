import { describe, expect, it } from 'vitest';
import {
  findAdvancedReadTargets,
  isMessageAlreadyReadByWatermark,
  mergeReadStates,
  shouldCountIncomingDmAsUnread,
} from './readStateSync';

describe('readStateSync helpers', () => {
  it('merges local and remote read watermarks keeping the newest timestamp per thread', () => {
    const local = {
      dmReadAt: {
        usr_a: '2026-12-08T10:00:00.000Z',
        usr_b: '2026-12-08T14:00:00.000Z',
      },
      channelReadAt: {
        ch_1: '2026-12-08T09:00:00.000Z',
      },
      updatedAt: '2026-12-08T14:00:00.000Z',
    };
    const remote = {
      dmReadAt: {
        usr_a: '2026-12-08T15:30:00.000Z',
        usr_c: '2026-12-08T12:00:00.000Z',
      },
      channelReadAt: {
        ch_1: '2026-12-08T08:00:00.000Z',
        ch_2: '2026-12-08T16:00:00.000Z',
      },
      updatedAt: '2026-12-08T16:00:00.000Z',
    };

    const merged = mergeReadStates(local, remote);
    expect(merged.dmReadAt).toEqual({
      usr_a: '2026-12-08T15:30:00.000Z',
      usr_b: '2026-12-08T14:00:00.000Z',
      usr_c: '2026-12-08T12:00:00.000Z',
    });
    expect(merged.channelReadAt).toEqual({
      ch_1: '2026-12-08T09:00:00.000Z',
      ch_2: '2026-12-08T16:00:00.000Z',
    });
    expect(merged.updatedAt).toBe('2026-12-08T16:00:00.000Z');
  });

  it('determines whether a message timestamp was already read by watermark', () => {
    const watermark = '2026-12-08T12:00:00.000Z';
    expect(isMessageAlreadyReadByWatermark('2026-12-08T11:59:59.000Z', watermark)).toBe(true);
    expect(isMessageAlreadyReadByWatermark('2026-12-08T12:00:00.000Z', watermark)).toBe(true);
    expect(isMessageAlreadyReadByWatermark('2026-12-08T12:00:01.000Z', watermark)).toBe(false);
    expect(isMessageAlreadyReadByWatermark(null, watermark)).toBe(false);
    expect(isMessageAlreadyReadByWatermark('2026-12-08T11:00:00.000Z', null)).toBe(false);
  });

  it('suppresses already-read DMs on a new device while alerting on genuinely new DMs', () => {
    // Already read on Device A before Device B logged in -> do not mark unread
    expect(
      shouldCountIncomingDmAsUnread({
        messageSentAt: '2026-12-08T11:00:00.000Z',
        dmReadAt: '2026-12-08T12:00:00.000Z',
        isAlreadyInitialized: false,
        hasCloudReadState: true,
      })
    ).toBe(false);

    // Genuinely new message arrived after Device A last read -> DO mark unread on Device B
    expect(
      shouldCountIncomingDmAsUnread({
        messageSentAt: '2026-12-08T13:00:00.000Z',
        dmReadAt: '2026-12-08T12:00:00.000Z',
        isAlreadyInitialized: false,
        hasCloudReadState: true,
      })
    ).toBe(true);

    // Legacy first bootstrap with zero cloud read-state yet -> avoid flooding old history as unread
    expect(
      shouldCountIncomingDmAsUnread({
        messageSentAt: '2026-12-08T10:00:00.000Z',
        dmReadAt: undefined,
        isAlreadyInitialized: false,
        hasCloudReadState: false,
      })
    ).toBe(false);
  });

  it('finds threads whose read watermark advanced so stale badges clear across devices', () => {
    const prev = {
      usr_a: '2026-12-08T10:00:00.000Z',
      usr_b: '2026-12-08T12:00:00.000Z',
    };
    const next = {
      usr_a: '2026-12-08T10:00:00.000Z',
      usr_b: '2026-12-08T12:05:00.000Z',
      usr_c: '2026-12-08T09:00:00.000Z',
    };
    expect(findAdvancedReadTargets(prev, next)).toEqual(['usr_b', 'usr_c']);
  });
});
