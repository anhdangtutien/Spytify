import { describe, expect, it } from 'vitest';
import {
  BOT_SLASH_COMMANDS,
  filterSlashCommands,
  matchPlayAlbumQuery,
  matchSlashBotMention,
} from './slashCommands';

describe('slashCommands helpers', () => {
  it('filters commands matching /p and /pa prefixes and aliases', () => {
    const pMatches = filterSlashCommands('/p').map(c => c.name);
    expect(pMatches).toContain('/play');
    expect(pMatches).toContain('/p');
    expect(pMatches).toContain('/pa');
    expect(pMatches).toContain('/pause');

    const paMatches = filterSlashCommands('/pa').map(c => c.name);
    expect(paMatches).toEqual(['/pa', '/pause']);
  });

  it('returns empty list for non-slash inputs or commands containing spaces', () => {
    expect(filterSlashCommands('')).toEqual([]);
    expect(filterSlashCommands('hello')).toEqual([]);
    expect(filterSlashCommands('/play after dark')).toEqual([]);
    expect(filterSlashCommands('/nonexistent')).toEqual([]);
    expect(BOT_SLASH_COMMANDS.length).toBeGreaterThan(10);
  });

  it('matches @id_bot mention autocomplete after supported commands', () => {
    const match1 = matchSlashBotMention('/play @ry');
    expect(match1?.[1]).toBe('/play ');
    expect(match1?.[2]).toBe('ry');

    const match2 = matchSlashBotMention('/sk @');
    expect(match2?.[1]).toBe('/sk ');
    expect(match2?.[2]).toBe('');

    expect(matchSlashBotMention('/play something')).toBeNull();
    expect(matchSlashBotMention('hello @user')).toBeNull();
  });

  it('matches /pa album queries with or without an explicit @bot prefix', () => {
    const m1 = matchPlayAlbumQuery('/pa Chill');
    expect(m1?.[1]).toBe('/pa ');
    expect(m1?.[2]).toBe('Chill');

    const m2 = matchPlayAlbumQuery('/pa @bot_1 Lofi Beats');
    expect(m2?.[1]).toBe('/pa @bot_1 ');
    expect(m2?.[2]).toBe('Lofi Beats');

    expect(matchPlayAlbumQuery('/play Chill')).toBeNull();
  });
});
