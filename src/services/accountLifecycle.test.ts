import { beforeEach, describe, expect, it } from 'vitest';
import {
  clearLocalAccountStorage,
  getLocalPausedKey,
  matchesDeleteConfirmation,
  removeSavedAccountEntry,
  SAVED_ACCOUNTS_KEY,
  stripSavedPasswordForUser,
} from './accountLifecycle';

function createMemoryStorage() {
  const map = new Map<string, string>();
  return {
    getItem: (k: string) => map.get(k) ?? null,
    setItem: (k: string, v: string) => {
      map.set(k, v);
    },
    removeItem: (k: string) => {
      map.delete(k);
    },
    clear: () => map.clear(),
  };
}

describe('accountLifecycle helpers', () => {
  beforeEach(() => {
    (globalThis as any).localStorage = createMemoryStorage();
  });

  it('strips savedPassword only for the paused user while preserving other accounts', () => {
    const raw = JSON.stringify([
      { id: 'usr_1', username: 'alice', savedPassword: 'secret' },
      { id: 'usr_2', username: 'bob', savedPassword: 'keep' },
    ]);
    const updated = JSON.parse(stripSavedPasswordForUser(raw, 'usr_1'));
    expect(updated).toHaveLength(2);
    expect(updated[0]).toEqual({ id: 'usr_1', username: 'alice' });
    expect(updated[1]).toEqual({ id: 'usr_2', username: 'bob', savedPassword: 'keep' });
  });

  it('removes a deleted account completely from saved accounts', () => {
    const raw = JSON.stringify([
      { id: 'usr_1', username: 'alice' },
      { id: 'usr_2', username: 'bob' },
    ]);
    const updated = JSON.parse(removeSavedAccountEntry(raw, 'usr_1'));
    expect(updated).toEqual([{ id: 'usr_2', username: 'bob' }]);
  });

  it('matches delete confirmation case-insensitively with optional leading @', () => {
    expect(matchesDeleteConfirmation('minhtriet', 'minhtriet')).toBe(true);
    expect(matchesDeleteConfirmation('  @MinhTriet ', 'minhtriet')).toBe(true);
    expect(matchesDeleteConfirmation('wronguser', 'minhtriet')).toBe(false);
    expect(matchesDeleteConfirmation('', 'minhtriet')).toBe(false);
    expect(matchesDeleteConfirmation('anything', '')).toBe(false);
  });

  it('clears all per-user localStorage keys and active session on deletion', () => {
    const ls = (globalThis as any).localStorage;
    ls.setItem(
      SAVED_ACCOUNTS_KEY,
      JSON.stringify([
        { id: 'usr_1', username: 'alice' },
        { id: 'usr_2', username: 'bob' },
      ])
    );
    ls.setItem('spytify_active_user_id', 'usr_1');
    ls.setItem('soundify_active_user_id', 'usr_1');
    ls.setItem('spytify_albums_usr_1', '[]');
    ls.setItem('spytify_user_avatar_usr_1', 'img');
    ls.setItem('spytify_user_avatar_alice', 'img');
    ls.setItem('spytify_terms_accepted_usr_1', '2026-12-09');
    ls.setItem(getLocalPausedKey('usr_1'), '2026-12-09T00:00:00Z');
    ls.setItem('spytify_albums_usr_2', '["keep"]');

    clearLocalAccountStorage('usr_1', 'Alice');

    expect(JSON.parse(ls.getItem(SAVED_ACCOUNTS_KEY))).toEqual([{ id: 'usr_2', username: 'bob' }]);
    expect(ls.getItem('spytify_active_user_id')).toBeNull();
    expect(ls.getItem('spytify_albums_usr_1')).toBeNull();
    expect(ls.getItem('spytify_user_avatar_alice')).toBeNull();
    expect(ls.getItem('spytify_terms_accepted_usr_1')).toBeNull();
    expect(ls.getItem(getLocalPausedKey('usr_1'))).toBeNull();
    expect(ls.getItem('spytify_albums_usr_2')).toBe('["keep"]');
  });
});
