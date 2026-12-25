import { describe, expect, it } from 'vitest';
import {
  ActiveDmRejoinBanner,
  DM_CALL_RECONNECT_GRACE_SECONDS,
  DM_CALL_RING_TIMEOUT_SECONDS,
  getDmCallTimeoutSeconds,
  getRemainingGraceSeconds,
  isGraceBannerActive,
  resolveDmCallWaitMode,
  shouldPlayOutgoingRingtone,
} from './dmCallLifecycle';

describe('dmCallLifecycle', () => {
  it('resolves wait mode cleanly for ringing, connected, and reconnecting states', () => {
    expect(resolveDmCallWaitMode({ isConnected: false, hasConnectedOnce: false })).toBe('ringing');
    expect(resolveDmCallWaitMode({ isConnected: true, hasConnectedOnce: false })).toBe('connected');
    expect(resolveDmCallWaitMode({ isConnected: true, hasConnectedOnce: true })).toBe('connected');
    expect(resolveDmCallWaitMode({ isConnected: false, hasConnectedOnce: true })).toBe(
      'reconnecting'
    );
  });

  it('uses 30s timeout for initial ringing, 60s grace for reconnecting, and 0 when connected', () => {
    expect(getDmCallTimeoutSeconds('ringing')).toBe(DM_CALL_RING_TIMEOUT_SECONDS);
    expect(getDmCallTimeoutSeconds('ringing')).toBe(30);
    expect(getDmCallTimeoutSeconds('reconnecting')).toBe(DM_CALL_RECONNECT_GRACE_SECONDS);
    expect(getDmCallTimeoutSeconds('reconnecting')).toBe(60);
    expect(getDmCallTimeoutSeconds('connected')).toBe(0);
  });

  it('plays outgoing ringtone only during initial ringing and suppresses it during reconnect grace', () => {
    expect(
      shouldPlayOutgoingRingtone({
        isDmCall: true,
        waitMode: 'ringing',
        isBot: false,
        hasIncomingInvites: false,
      })
    ).toBe(true);

    expect(
      shouldPlayOutgoingRingtone({
        isDmCall: true,
        waitMode: 'reconnecting',
        isBot: false,
        hasIncomingInvites: false,
      })
    ).toBe(false);

    expect(
      shouldPlayOutgoingRingtone({
        isDmCall: true,
        waitMode: 'connected',
        isBot: false,
        hasIncomingInvites: false,
      })
    ).toBe(false);

    expect(
      shouldPlayOutgoingRingtone({
        isDmCall: true,
        waitMode: 'ringing',
        isBot: true,
        hasIncomingInvites: false,
      })
    ).toBe(false);

    expect(
      shouldPlayOutgoingRingtone({
        isDmCall: true,
        waitMode: 'ringing',
        isBot: false,
        hasIncomingInvites: true,
      })
    ).toBe(false);
  });

  it('tracks remaining grace seconds and active banner matching/expiry accurately', () => {
    const banner: ActiveDmRejoinBanner = {
      friendId: 'friend_1',
      friendName: 'Alice',
      channelId: 'dm_room_1',
      expiresAt: 100_000,
    };

    expect(getRemainingGraceSeconds(banner.expiresAt, 40_000)).toBe(60);
    expect(getRemainingGraceSeconds(banner.expiresAt, 99_100)).toBe(1);
    expect(getRemainingGraceSeconds(banner.expiresAt, 100_000)).toBe(0);
    expect(getRemainingGraceSeconds(banner.expiresAt, 105_000)).toBe(0);

    expect(isGraceBannerActive(banner, 'friend_1', 99_999)).toBe(true);
    expect(isGraceBannerActive(banner, 'friend_2', 99_999)).toBe(false);
    expect(isGraceBannerActive(banner, undefined, 99_999)).toBe(false);
    expect(isGraceBannerActive(banner, 'friend_1', 100_000)).toBe(false);
    expect(isGraceBannerActive(null, 'friend_1', 50_000)).toBe(false);
  });
});
