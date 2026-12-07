import { describe, expect, it } from 'vitest';
import {
  extractYouTubeId,
  sortMessagesChronologically,
  dedupeServersById,
  sanitizeModeratorIds,
  resolveServerRoleFlags,
  getDemandBotKey,
  parseDemandBotKey,
  getServerRythmBotFromRecord,
  stripDepartedMemberFromServer,
  extractDepartedUserIdsFromMessages,
  reconcileServerMemberIds,
} from './serverHelpers';
import { EMPTY_DEMAND_BOT_STATE } from './constants';
import type { CommunityMessage, CommunityServer } from '../../types';

describe('serverHelpers', () => {
  it('extracts 11-character YouTube IDs across URL formats', () => {
    expect(extractYouTubeId('dQw4w9WgXcQ')).toBe('dQw4w9WgXcQ');
    expect(extractYouTubeId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42')).toBe(
      'dQw4w9WgXcQ'
    );
    expect(extractYouTubeId('https://youtu.be/sVx1mJDeUj8?si=abc')).toBe('sVx1mJDeUj8');
    expect(extractYouTubeId('https://www.youtube.com/live/4xDzrJKXOOY')).toBe('4xDzrJKXOOY');
    expect(extractYouTubeId('not a url')).toBeNull();
  });

  it('sorts community messages chronologically using ISO timestamps and ID fallbacks', () => {
    const msgs: CommunityMessage[] = [
      {
        id: 'msg_1700000003000_b',
        server_id: 'srv_1',
        channel_id: 'ch_1',
        user_id: 'usr_1',
        username: 'a',
        display_name: 'A',
        content: 'third',
        created_at: '2026-12-08T00:00:03.000Z',
      },
      {
        id: 'msg_1700000001000_a',
        server_id: 'srv_1',
        channel_id: 'ch_1',
        user_id: 'usr_1',
        username: 'a',
        display_name: 'A',
        content: 'first',
        created_at: '2026-12-08T00:00:01.000Z',
      },
      {
        id: 'msg_1700000002000_c',
        server_id: 'srv_1',
        channel_id: 'ch_1',
        user_id: 'usr_1',
        username: 'a',
        display_name: 'A',
        content: 'second',
        created_at: '2026-12-08T00:00:02.000Z',
      },
    ];
    const sorted = sortMessagesChronologically(msgs);
    expect(sorted.map(m => m.content)).toEqual(['first', 'second', 'third']);
  });

  it('deduplicates servers and resolves role flags + moderator sanitization', () => {
    const baseServer: CommunityServer = {
      id: 'srv_custom_1',
      name: 'Ferrum Room',
      description: 'Rust test',
      icon: '⚡',
      badge: 'OWNER',
      accent_color: '#FF2A55',
      channels: [],
      is_custom: true,
      owner_id: 'usr_owner',
      moderator_ids: ['usr_mod', 'usr_owner', 'usr_kicked', 'usr_me'],
      kicked_ids: ['usr_kicked'],
    };

    expect(
      sanitizeModeratorIds(
        baseServer.moderator_ids,
        baseServer.owner_id,
        baseServer.kicked_ids,
        'usr_owner'
      )
    ).toEqual(['usr_mod']);

    expect(resolveServerRoleFlags(baseServer, 'usr_owner').badge).toBe('OWNER');
    expect(resolveServerRoleFlags(baseServer, 'usr_mod').badge).toBe('MOD');
    expect(resolveServerRoleFlags(baseServer, 'usr_other').badge).toBe('MEMBER');

    const deduped = dedupeServersById([
      { ...baseServer, id: 'srv_none' },
      baseServer,
      { ...baseServer, name: 'Updated' },
    ]);
    expect(deduped).toHaveLength(1);
    expect(deduped[0].name).toBe('Updated');
  });

  it('resolves demand bot keys and falls back safely', () => {
    const key = getDemandBotKey('srv_1', 'usr_bot_2');
    expect(key).toBe('srv_1::usr_bot_2');
    expect(parseDemandBotKey(key)).toEqual({ srvId: 'srv_1', botId: 'usr_bot_2' });
    expect(parseDemandBotKey('srv_legacy')).toEqual({
      srvId: 'srv_legacy',
      botId: 'usr_music_bot',
    });

    const record = {
      [key]: { ...EMPTY_DEMAND_BOT_STATE, isPlaying: true },
    };
    expect(getServerRythmBotFromRecord(record, 'srv_1', 'usr_bot_2').isPlaying).toBe(true);
    expect(getServerRythmBotFromRecord(record, 'srv_1', 'usr_other').isPlaying).toBe(false);
  });

  it('strips departed members from member_ids, moderator_ids, and member_tags', () => {
    const srv: CommunityServer = {
      id: 'srv_custom_2',
      name: 'Night City',
      description: '',
      icon: '⚡',
      badge: 'OWNER',
      accent_color: '#FF2A55',
      channels: [],
      is_custom: true,
      owner_id: 'usr_owner',
      member_ids: ['usr_owner', 'usr_minhtriet2077'],
      moderator_ids: ['usr_minhtriet2077'],
      member_tags: {
        usr_owner: ['tag_music'],
        usr_minhtriet2077: ['tag_chill'],
      },
    };

    const stripped = stripDepartedMemberFromServer(srv, 'usr_minhtriet2077');
    expect(stripped).not.toBeNull();
    expect(stripped?.member_ids).toEqual(['usr_owner']);
    expect(stripped?.moderator_ids).toEqual([]);
    expect(stripped?.member_tags).toEqual({ usr_owner: ['tag_music'] });
    expect(stripDepartedMemberFromServer(srv, 'usr_owner')).toBeNull();
    expect(stripDepartedMemberFromServer(stripped!, 'usr_minhtriet2077')).toBeNull();
  });

  it('extracts departed users from msg_leave_ unless a newer msg_welcome_ rejoined them', () => {
    const departed = extractDepartedUserIdsFromMessages([
      {
        id: 'msg_welcome_srv_usr_a_1700000001000',
        sender_id: 'usr_a',
        created_at: '2026-12-08T01:00:00.000Z',
      },
      {
        id: 'msg_leave_srv_usr_a_1700000005000',
        sender_id: 'usr_a',
        created_at: '2026-12-08T02:29:00.000Z',
      },
      {
        id: 'msg_leave_srv_usr_b_1700000002000',
        sender_id: 'usr_b',
        created_at: '2026-12-08T01:30:00.000Z',
      },
      {
        id: 'msg_welcome_srv_usr_b_1700000008000',
        sender_id: 'usr_b',
        created_at: '2026-12-08T02:40:00.000Z',
      },
    ]);

    expect(departed.has('usr_a')).toBe(true);
    expect(departed.has('usr_b')).toBe(false);
  });

  it('reconciles authoritative cloud member_ids without resurrecting departed members', () => {
    const merged = reconcileServerMemberIds({
      cloudMemberIds: ['usr_owner', 'usr_minhtriet2077', 'usr_active'],
      localMemberIds: ['usr_owner', 'usr_stale_ghost'],
      ownerId: 'usr_owner',
      currentUserId: 'usr_owner',
      kickedIds: [],
      departedIds: new Set(['usr_minhtriet2077']),
    });
    expect(merged).toEqual(['usr_owner', 'usr_active']);
  });
});
