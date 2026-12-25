import { describe, expect, it } from 'vitest';
import {
  sanitizeTrackEmbed,
  sanitizeFileAttachment,
  sanitizeCloudMessageRow,
  sanitizeCloudServer,
  sanitizeRealtimeCommunityMessage,
  sanitizeSafeMediaUrl,
} from './communitySanitizer';
import { encodeMessageEnvelope, decodeMessageEnvelope, MESSAGE_ENVELOPE_V2_PREFIX } from '../services/messageEnvelope';

describe('communitySanitizer (poison-pill UI crash protection)', () => {
  it('blocks non-string / object poison pills inside track_embed', () => {
    // Previously React crashed with "Objects are not valid as a React child" when title/artist was an object
    expect(
      sanitizeTrackEmbed({
        id: 'tr_1',
        title: { crash: true },
        artist: 'Artist',
        path_or_url: 'abc123',
        source: 'youtube',
      })
    ).toBeNull();

    expect(
      sanitizeTrackEmbed({
        id: 'tr_2',
        title: 'Valid Song',
        artist: { bad: 1 },
        path_or_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        cover_art: 'javascript:alert(1)',
        duration_secs: NaN,
        source: 'invalid_source',
      })
    ).toEqual({
      id: 'tr_2',
      title: 'Valid Song',
      artist: 'Unknown Artist',
      album: '',
      duration_secs: 0,
      path_or_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      cover_art: null,
      source: 'youtube',
      is_downloaded: false,
    });

    expect(
      sanitizeTrackEmbed({
        id: 'tr_rce_1',
        title: 'RCE Flag',
        source: 'soundcloud',
        path_or_url: '--exec=calc.exe',
      })
    ).toBeNull();
    expect(
      sanitizeTrackEmbed({
        id: 'tr_rce_2',
        title: 'RCE Config',
        source: 'soundcloud',
        path_or_url: '--config-locations=\\\\evil\\share\\pwn.conf',
      })
    ).toBeNull();
  });

  it('rejects javascript:/data:text/html URLs and oversized payloads', () => {
    expect(sanitizeSafeMediaUrl('javascript:alert(1)', true)).toBeNull();
    expect(sanitizeSafeMediaUrl('data:text/html;base64,PGgxPkZha2U8L2gxPg==', true)).toBeNull();
    expect(sanitizeSafeMediaUrl('https://cdn.spytify.stream/img/test.webp')).toBe(
      'https://cdn.spytify.stream/img/test.webp'
    );
  });

  it('sanitizes malformed file attachments and database/realtime rows safely', () => {
    expect(sanitizeFileAttachment({ name: { bad: 1 }, mime_type: 'text/plain', size: 10, storage_path: 'a' })).toBeNull();
    expect(sanitizeFileAttachment({ name: 'ok.txt', mime_type: 'text/plain', size: 999999999, storage_path: 'a' })).toBeNull();

    const row = sanitizeCloudMessageRow({
      id: 12345,
      room_id: 'dm_u1_u2',
      sender_id: 'u1',
      sender_username: { exploit: 1 },
      content: `${MESSAGE_ENVELOPE_V2_PREFIX}${JSON.stringify({
        content: 'hello',
        album_embed: {
          name: 'Bad Album',
          tracks: [
            null,
            { title: { bad: 1 }, path_or_url: 123 },
            { title: { bad: 1 }, path_or_url: 'dQw4w9WgXcQ' },
          ],
        },
      })}`,
      track_embed: { title: ['array_crash'], path_or_url: 'x' },
      file_attachment: 'corrupted-string',
    });

    expect(typeof row.id).toBe('string');
    expect(row.sender_username).toBe('operative');
    expect(row.track_embed).toBeNull();
    expect(row.file_attachment).toBeNull();
    expect(row.album_embed?.tracks).toHaveLength(1);
    expect(row.album_embed?.tracks[0]?.title).toBe('Unknown Track');

    const rt = sanitizeRealtimeCommunityMessage({
      id: 'msg_rt_1',
      user_id: 'u1',
      content: 'hi',
      track_embed: { title: { nested: 'boom' }, path_or_url: 'dQw4w9WgXcQ' },
      reactions: { '🔥': 123, '👍': ['u1', 999] } as any,
      reply_to: { id: 'r1', display_name: { crash: true } } as any,
    });
    expect(rt).not.toBeNull();
    expect(rt?.track_embed).toBeNull();
    expect(rt?.reactions).toEqual({ '👍': ['u1'] });
    expect(rt?.reply_to?.display_name).toBe('User');
  });

  it('sanitizes malformed CommunityServer payloads without crashing', () => {
    expect(sanitizeCloudServer('not-an-object')).toBeNull();
    expect(sanitizeCloudServer({ id: 'srv_1', name: { bad: 1 } })).toBeNull();

    const clean = sanitizeCloudServer({
      id: 'srv_1',
      name: 'Safe Room',
      owner_id: 'u1',
      member_ids: ['u1', 42, null, ''],
      channels: [null, { id: 'ch_1', name: 'general', type: 'text' }, { id: 999 }],
      bots: [{ id: 'bot_1', name: 'DJ' }, 'bad-bot'],
      icon: 'javascript:alert(1)',
    });

    expect(clean?.member_ids).toEqual(['u1']);
    expect(clean?.channels).toHaveLength(1);
    expect(clean?.bots).toHaveLength(1);
    expect(clean?.icon).toBe('javascript:alert(1)'.slice(0, 24));
    expect(decodeMessageEnvelope('plain', 'corrupt' as any).file_attachment).toBeNull();
  });

  it('preserves pinned metadata through encodeMessageEnvelope, decodeMessageEnvelope, and sanitizeCloudMessageRow', () => {
    const pinnedAt = '2026-12-10T16:35:00.000Z';
    const encoded = encodeMessageEnvelope({
      content: 'Important rule',
      reactions: { '👍': ['u1'] },
      pinned: true,
      pinned_by: 'usr_admin',
      pinned_at: pinnedAt,
    });
    const decoded = decodeMessageEnvelope(encoded);
    expect(decoded.content).toBe('Important rule');
    expect(decoded.pinned).toBe(true);
    expect(decoded.pinned_by).toBe('usr_admin');
    expect(decoded.pinned_at).toBe(pinnedAt);
    expect(decoded.reactions).toEqual({ '👍': ['u1'] });

    const cloudRow = sanitizeCloudMessageRow({
      id: 'msg_pin_1',
      room_id: 'dm_u1_u2',
      sender_id: 'u1',
      content: encoded,
    });
    expect(cloudRow.pinned).toBe(true);
    expect(cloudRow.pinned_by).toBe('usr_admin');
    expect(cloudRow.pinned_at).toBe(pinnedAt);

    const unpinnedEncoded = encodeMessageEnvelope({
      content: 'Plain again',
      pinned: false,
      pinned_by: 'usr_admin',
      pinned_at: pinnedAt,
    });
    expect(unpinnedEncoded).toBe('Plain again');
  });

  it('preserves edit_history metadata through encodeMessageEnvelope, decodeMessageEnvelope, and sanitizeCloudMessageRow', () => {
    const history = [
      { content: 'First draft', edited_at: '2026-12-10T16:40:00.000Z' },
      { content: 'Second draft', edited_at: '2026-12-10T16:42:00.000Z' },
    ];
    const encoded = encodeMessageEnvelope({
      content: 'Final version',
      pinned: true,
      pinned_by: 'usr_admin',
      pinned_at: '2026-12-10T16:45:00.000Z',
      edit_history: history,
    });
    const decoded = decodeMessageEnvelope(encoded);
    expect(decoded.content).toBe('Final version');
    expect(decoded.pinned).toBe(true);
    expect(decoded.edit_history).toEqual(history);

    const cloudRow = sanitizeCloudMessageRow({
      id: 'msg_hist_1',
      room_id: 'dm_u1_u2',
      sender_id: 'u1',
      content: encoded,
    });
    expect(cloudRow.edited).toBe(true);
    expect(cloudRow.edit_history).toEqual(history);
    expect(cloudRow.pinned).toBe(true);
  });
});
