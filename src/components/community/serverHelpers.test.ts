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
});
