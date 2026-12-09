import { describe, expect, it } from 'vitest';
import {
  IncomingVoiceInviteItem,
  MAX_STACKED_VOICE_INVITES,
  VOICE_INVITE_TTL_MS,
  getVoiceInviteKey,
  orderVoiceInviteDeck,
  pruneExpiredVoiceInvites,
  removeVoiceInviteFromQueue,
  resolveNextSelectedInviteKey,
  upsertVoiceInviteQueue,
} from './voiceInviteQueue';

function makeInvite(overrides: Partial<IncomingVoiceInviteItem>): IncomingVoiceInviteItem {
  return {
    callId: `call_${Math.random().toString(36).slice(2, 7)}`,
    fromUserId: 'user_a',
    fromUserName: 'Alice',
    targetUserId: 'me',
    serverId: 'srv_1',
    serverName: 'Spy HQ',
    channelId: 'ch_voice_1',
    channelName: 'General Voice',
    timestamp: 1000,
    ...overrides,
  };
}

describe('voiceInviteQueue', () => {
  it('stacks simultaneous Voice Room and Private DM invites without overwriting and puts newest arrival at index 0', () => {
    const roomInv = makeInvite({
      fromUserId: 'user_room',
      fromUserName: 'Bob',
      serverId: 'srv_1',
      channelId: 'ch_voice_1',
      isDmCall: false,
      timestamp: 2000,
    });
    const dmInv = makeInvite({
      fromUserId: 'user_dm',
      fromUserName: 'Charlie',
      serverId: 'dm_private',
      channelId: 'dm_voice_room',
      isDmCall: true,
      timestamp: 1500,
    });

    // Room arrives first, DM arrives second -> DM sits at index 0
    let roomThenDm = upsertVoiceInviteQueue([], roomInv, 2000);
    roomThenDm = upsertVoiceInviteQueue(roomThenDm, dmInv, 2100);

    expect(roomThenDm).toHaveLength(2);
    expect(roomThenDm[0].fromUserId).toBe('user_dm');
    expect(roomThenDm[1].fromUserId).toBe('user_room');

    // DM arrives first, Room arrives second -> Room sits at index 0
    let dmThenRoom = upsertVoiceInviteQueue([], dmInv, 2000);
    dmThenRoom = upsertVoiceInviteQueue(dmThenRoom, roomInv, 2100);

    expect(dmThenRoom).toHaveLength(2);
    expect(dmThenRoom[0].fromUserId).toBe('user_room');
    expect(dmThenRoom[1].fromUserId).toBe('user_dm');
  });

  it('deduplicates repeated invites from the same caller & channel while preserving receivedAt', () => {
    const inv1 = makeInvite({ fromUserId: 'u1', channelId: 'ch1', timestamp: 1000 });
    const inv2 = makeInvite({ fromUserId: 'u1', channelId: 'ch1', timestamp: 3000, fromUserName: 'Alice Updated' });

    let queue = upsertVoiceInviteQueue([], inv1, 1000);
    queue = upsertVoiceInviteQueue(queue, inv2, 3000);

    expect(queue).toHaveLength(1);
    expect(queue[0].fromUserName).toBe('Alice Updated');
    expect(queue[0].receivedAt).toBe(1000);
  });

  it('caps the stack at MAX_STACKED_VOICE_INVITES cards', () => {
    let queue: IncomingVoiceInviteItem[] = [];
    for (let i = 1; i <= 5; i++) {
      queue = upsertVoiceInviteQueue(
        queue,
        makeInvite({ fromUserId: `u_${i}`, channelId: `ch_${i}`, timestamp: i * 100 }),
        i * 100
      );
    }
    expect(queue).toHaveLength(MAX_STACKED_VOICE_INVITES);
    expect(queue.map(i => i.fromUserId)).toEqual(['u_5', 'u_4', 'u_3']);
  });

  it('removes only the targeted invite on decline/cancel and keeps others stacked', () => {
    const roomInv = makeInvite({ fromUserId: 'u_room', channelId: 'ch_1', isDmCall: false });
    const dmInv = makeInvite({ fromUserId: 'u_dm', serverId: 'dm_private', channelId: 'dm_1', isDmCall: true });

    let queue = upsertVoiceInviteQueue([], roomInv, 1000);
    queue = upsertVoiceInviteQueue(queue, dmInv, 1100);

    queue = removeVoiceInviteFromQueue(queue, { key: getVoiceInviteKey(dmInv) });
    expect(queue).toHaveLength(1);
    expect(queue[0].fromUserId).toBe('u_room');

    queue = removeVoiceInviteFromQueue(queue, { channelId: 'ch_1', fromUserId: 'u_room' });
    expect(queue).toHaveLength(0);
  });

  it('prunes expired invites cleanly once TTL passes', () => {
    const older = makeInvite({ fromUserId: 'u1', channelId: 'ch1', timestamp: 1000 });
    const fresher = makeInvite({ fromUserId: 'u2', channelId: 'ch2', timestamp: 20_000 });

    let queue = upsertVoiceInviteQueue([], older, 1000);
    queue = upsertVoiceInviteQueue(queue, fresher, 20_000);

    const after = pruneExpiredVoiceInvites(queue, 1000 + VOICE_INVITE_TTL_MS + 500);
    expect(after).toHaveLength(1);
    expect(after[0].fromUserId).toBe('u2');
  });

  it('orders deck by bringing the selected card to index 0 while preserving remaining order', () => {
    const inv1 = makeInvite({ fromUserId: 'u1', channelId: 'ch1', timestamp: 1000 });
    const inv2 = makeInvite({ fromUserId: 'u2', channelId: 'ch2', timestamp: 2000 });
    const inv3 = makeInvite({ fromUserId: 'u3', channelId: 'ch3', timestamp: 3000 });
    const deck = [inv3, inv2, inv1];

    const ordered = orderVoiceInviteDeck(deck, getVoiceInviteKey(inv1));
    expect(ordered.map(i => i.fromUserId)).toEqual(['u1', 'u3', 'u2']);

    const unchanged = orderVoiceInviteDeck(deck, 'missing:key');
    expect(unchanged.map(i => i.fromUserId)).toEqual(['u3', 'u2', 'u1']);
  });

  it('auto-focuses brand-new arrivals, preserves manual selection otherwise, and falls back cleanly', () => {
    const inv1 = makeInvite({ fromUserId: 'u1', channelId: 'ch1', timestamp: 1000 });
    const inv2 = makeInvite({ fromUserId: 'u2', channelId: 'ch2', timestamp: 2000 });
    const inv3 = makeInvite({ fromUserId: 'u3', channelId: 'ch3', timestamp: 3000 });

    const key1 = getVoiceInviteKey(inv1);
    const key2 = getVoiceInviteKey(inv2);
    const key3 = getVoiceInviteKey(inv3);

    // No new invite: preserve user's manual selection of card 1
    expect(resolveNextSelectedInviteKey([inv2, inv1], [inv2, inv1], key1)).toBe(key1);

    // Brand-new invite inv3 arrives at index 0 -> auto-focus inv3
    expect(resolveNextSelectedInviteKey([inv2, inv1], [inv3, inv2, inv1], key1)).toBe(key3);

    // Selected invite inv1 removed -> fall back to index 0 (inv3)
    expect(resolveNextSelectedInviteKey([inv3, inv2, inv1], [inv3, inv2], key1)).toBe(key3);

    // Manual selection kept when non-selected invite removed
    expect(resolveNextSelectedInviteKey([inv3, inv2, inv1], [inv3, inv1], key1)).toBe(key1);

    // Empty queue -> null
    expect(resolveNextSelectedInviteKey([inv2], [], key2)).toBeNull();
  });
});
