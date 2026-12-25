import { beforeEach, describe, expect, it, vi } from 'vitest';
import { UserAlbum } from '../types';
import {
  clearDeletedAlbumId,
  getDeletedAlbumIds,
  getSyncedAlbumIds,
  markAlbumsAsCloudSynced,
  mergeCloudAlbumsWithLocal,
  recordDeletedAlbumId,
} from './supabase';
import appSource from '../App.tsx?raw';

function setupStorage(seed: Record<string, string> = {}) {
  const store = new Map<string, string>(Object.entries(seed));
  vi.stubGlobal('localStorage', {
    getItem: (k: string) => (store.has(k) ? store.get(k)! : null),
    setItem: (k: string, v: string) => {
      store.set(k, String(v));
    },
    removeItem: (k: string) => {
      store.delete(k);
    },
    clear: () => {
      store.clear();
    },
  });
}

const makeAlbum = (id: string, title: string): UserAlbum => ({
  id,
  title,
  description: '',
  tracks: [],
  created_at: '2026-12-08T00:00:00Z',
});

describe('album deletion tombstones & cloud merge', () => {
  beforeEach(() => {
    setupStorage();
  });

  it('prevents deleted albums from resurrecting while preserving active cloud albums', () => {
    const albumA = makeAlbum('album_101', 'Stay Local');
    const albumDeleted = makeAlbum('album_202', 'Deleted Album');
    const albumOtherDevice = makeAlbum('album_303', 'From Phone');

    recordDeletedAlbumId('user_1', 'album_202');

    const merged = mergeCloudAlbumsWithLocal(
      'user_1',
      [albumA, albumDeleted],
      [albumA, albumDeleted, albumOtherDevice]
    );

    expect(merged.map((a) => a.id)).toEqual(['album_101', 'album_303']);
  });

  it('scopes album tombstones per user and supports clearing a tombstone cleanly', () => {
    recordDeletedAlbumId('user_a', 'album_shared');

    expect(getDeletedAlbumIds('user_a').has('album_shared')).toBe(true);
    expect(getDeletedAlbumIds('user_b').has('album_shared')).toBe(false);

    const cloudForB = [makeAlbum('album_shared', 'User B Copy')];
    expect(mergeCloudAlbumsWithLocal('user_b', [], cloudForB).map((a) => a.id)).toEqual([
      'album_shared',
    ]);

    clearDeletedAlbumId('user_a', 'album_shared');
    expect(getDeletedAlbumIds('user_a').has('album_shared')).toBe(false);
  });

  it('removes albums deleted on another device when authoritative cloud snapshot omits previously synced IDs', () => {
    const syncedAlive = makeAlbum('album_alive', 'Keep Me');
    const deletedElsewhere = makeAlbum('album_zombie', 'Deleted On Other PC');
    const localOfflineDraft = makeAlbum('album_local_new', 'Created Offline');

    markAlbumsAsCloudSynced('user_1', ['album_alive', 'album_zombie']);

    const merged = mergeCloudAlbumsWithLocal(
      'user_1',
      [syncedAlive, deletedElsewhere, localOfflineDraft],
      [syncedAlive],
      { cloudAlbumsAuthoritative: true }
    );

    expect(merged.map((a) => a.id)).toEqual(['album_alive', 'album_local_new']);
    expect(getDeletedAlbumIds('user_1').has('album_zombie')).toBe(true);
    expect(getSyncedAlbumIds('user_1').has('album_zombie')).toBe(false);
    expect(getSyncedAlbumIds('user_1').has('album_alive')).toBe(true);
  });

  it('clears previously synced local albums when the last album was deleted on cloud', () => {
    const lastSynced = makeAlbum('album_last', 'Last One');
    markAlbumsAsCloudSynced('user_1', ['album_last']);

    const merged = mergeCloudAlbumsWithLocal('user_1', [lastSynced], [], {
      cloudAlbumsAuthoritative: true,
    });

    expect(merged).toEqual([]);
    expect(getDeletedAlbumIds('user_1').has('album_last')).toBe(true);
  });

  it('never assigns raw data.albums directly to state in App.tsx without merging tombstones', () => {
    expect(appSource).not.toContain('setAlbums(data.albums)');
  });
});
