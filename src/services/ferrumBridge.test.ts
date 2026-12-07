import { describe, expect, it, vi, beforeEach } from 'vitest';
import {
  resolveDmTtlSeconds,
  ferrumSaveDmMessage,
  ferrumGetDmMessages,
  ferrumKvSet,
  ferrumKvGet,
  ferrumMediaCachePut,
} from './ferrumBridge';
import { invoke } from '@tauri-apps/api/core';

vi.mock('@tauri-apps/api/core', () => ({
  invoke: vi.fn(),
}));

describe('ferrumBridge', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('maps auto-delete hours to exact TTL seconds', () => {
    expect(resolveDmTtlSeconds(0)).toBe(0);
    expect(resolveDmTtlSeconds(-1)).toBe(30);
    expect(resolveDmTtlSeconds(6)).toBe(21600);
    expect(resolveDmTtlSeconds(12)).toBe(43200);
    expect(resolveDmTtlSeconds(24)).toBe(86400);
  });

  it('serializes DM messages and filters malformed rows on read', async () => {
    const mockedInvoke = vi.mocked(invoke);
    mockedInvoke.mockResolvedValueOnce(undefined);
    await ferrumSaveDmMessage(
      'dm_a__b',
      {
        id: 'dm_1',
        server_id: 'dm_private',
        channel_id: 'dm_a__b',
        user_id: 'usr_a',
        username: 'alpha',
        display_name: 'Alpha',
        content: 'hello ferrum',
        created_at: '2026-12-08T00:00:00Z',
      },
      123456,
      120
    );
    expect(mockedInvoke).toHaveBeenCalledWith(
      'ferrum_dm_save_message',
      expect.objectContaining({
        id: 'dm_1',
        roomId: 'dm_a__b',
        createdOrder: 123456,
        maxMessages: 120,
      })
    );

    mockedInvoke.mockResolvedValueOnce([
      JSON.stringify({ id: 'dm_1', content: 'ok' }),
      'not-json',
    ]);
    const loaded = await ferrumGetDmMessages('dm_a__b');
    expect(loaded).toHaveLength(1);
    expect(loaded[0].id).toBe('dm_1');
  });

  it('round-trips KV payloads and normalizes media cache keys', async () => {
    const mockedInvoke = vi.mocked(invoke);
    mockedInvoke.mockResolvedValueOnce(undefined);
    await ferrumKvSet('usr_1', 'nicknames', { srv_1: 'FerrumPilot' });
    expect(mockedInvoke).toHaveBeenCalledWith('ferrum_kv_set', {
      scope: 'usr_1',
      key: 'nicknames',
      valueJson: JSON.stringify({ srv_1: 'FerrumPilot' }),
    });

    mockedInvoke.mockResolvedValueOnce(JSON.stringify({ srv_1: 'FerrumPilot' }));
    const parsed = await ferrumKvGet<Record<string, string>>('usr_1', 'nicknames');
    expect(parsed).toEqual({ srv_1: 'FerrumPilot' });

    mockedInvoke.mockResolvedValueOnce(undefined);
    await ferrumMediaCachePut('Usr_ABC', 'avatar', 'data:image/png;base64,xyz');
    expect(mockedInvoke).toHaveBeenCalledWith('ferrum_media_cache_put', {
      cacheKey: 'usr_abc',
      kind: 'avatar',
      dataUrl: 'data:image/png;base64,xyz',
      maxEntries: 250,
    });
  });
});
