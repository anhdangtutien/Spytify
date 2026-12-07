import { invoke } from '@tauri-apps/api/core';
import { CommunityMessage, RequestBotTrack } from '../types';

export const isFerrumDesktopRuntime = (): boolean =>
  typeof window !== 'undefined' &&
  ('__TAURI__' in window || '__TAURI_INTERNALS__' in window) &&
  !Boolean((window as any).__TAURI_WEB_SHIM__);

export function resolveDmTtlSeconds(hours: number): number {
  if (hours === -1) return 30;
  if (hours > 0) return Math.round(hours * 3600);
  return 0;
}

export async function ferrumSaveDmMessage(
  roomId: string,
  msg: CommunityMessage,
  createdOrder: number,
  maxMessages = 120
): Promise<void> {
  if (!roomId || !msg?.id) return;
  try {
    await invoke<void>('ferrum_dm_save_message', {
      id: msg.id,
      roomId,
      createdOrder,
      messageJson: JSON.stringify(msg),
      maxMessages,
    });
  } catch (err) {
    console.warn('[Ferrum] ferrum_dm_save_message failed:', err);
  }
}

export async function ferrumGetDmMessages(
  roomId: string,
  maxMessages = 120
): Promise<CommunityMessage[]> {
  if (!roomId) return [];
  try {
    const rows = await invoke<string[]>('ferrum_dm_get_messages', {
      roomId,
      maxMessages,
    });
    if (!Array.isArray(rows)) return [];
    const parsed: CommunityMessage[] = [];
    for (const row of rows) {
      try {
        const msg = JSON.parse(row) as CommunityMessage;
        if (msg?.id) parsed.push(msg);
      } catch {}
    }
    return parsed;
  } catch {
    return [];
  }
}

export async function ferrumDeleteDmMessage(id: string): Promise<void> {
  if (!id) return;
  try {
    await invoke<void>('ferrum_dm_delete_message', { id });
  } catch {}
}

export async function ferrumClearDmRoom(roomId: string): Promise<void> {
  if (!roomId) return;
  try {
    await invoke<void>('ferrum_dm_clear_room', { roomId });
  } catch {}
}

export async function ferrumPurgeExpiredDmMessages(
  roomId: string,
  hours: number
): Promise<number> {
  const ttlSecs = resolveDmTtlSeconds(hours);
  if (!roomId || ttlSecs <= 0) return 0;
  try {
    return await invoke<number>('ferrum_dm_purge_expired', { roomId, ttlSecs });
  } catch {
    return 0;
  }
}

export async function ferrumListDmRooms(): Promise<string[]> {
  try {
    const rooms = await invoke<string[]>('ferrum_dm_list_rooms');
    return Array.isArray(rooms) ? rooms : [];
  } catch {
    return [];
  }
}

export async function ferrumKvSet<T>(scope: string, key: string, value: T): Promise<void> {
  if (!scope || !key) return;
  try {
    await invoke<void>('ferrum_kv_set', {
      scope,
      key,
      valueJson: JSON.stringify(value),
    });
  } catch {}
}

export async function ferrumKvGet<T>(scope: string, key: string): Promise<T | null> {
  if (!scope || !key) return null;
  try {
    const raw = await invoke<string | null>('ferrum_kv_get', { scope, key });
    if (!raw) return null;
    return JSON.parse(raw) as T;
  } catch {
    return null;
  }
}

export async function ferrumKvDelete(scope: string, key: string): Promise<void> {
  if (!scope || !key) return;
  try {
    await invoke<void>('ferrum_kv_delete', { scope, key });
  } catch {}
}

export async function ferrumMediaCachePut(
  cacheKey: string,
  kind: string,
  dataUrl: string,
  maxEntries = 250
): Promise<void> {
  const cleanKey = cacheKey.trim().toLowerCase();
  if (!cleanKey || !dataUrl) return;
  try {
    await invoke<void>('ferrum_media_cache_put', {
      cacheKey: cleanKey,
      kind,
      dataUrl,
      maxEntries,
    });
  } catch {}
}

export async function ferrumMediaCacheListKind(
  kind: string,
  limit = 250
): Promise<Array<[string, string]>> {
  try {
    const entries = await invoke<Array<[string, string]>>('ferrum_media_cache_list_kind', {
      kind,
      limit,
    });
    return Array.isArray(entries) ? entries : [];
  } catch {
    return [];
  }
}

export interface FerrumResolvedBotTrack {
  video_id: string;
  title: string;
  artist: string;
  thumbnail: string | null;
  duration_secs: number | null;
  embeddable: boolean;
  replaced_blocked: boolean;
}

export interface FerrumBotQueueSnapshot {
  current_track: {
    id: string;
    title: string;
    artist: string;
    url_or_id: string;
    requested_by: { id: string; name: string } | null;
    thumbnail: string | null;
    duration_secs: number | null;
  } | null;
  queue: Array<{
    id: string;
    title: string;
    artist: string;
    url_or_id: string;
    requested_by: { id: string; name: string } | null;
    thumbnail: string | null;
    duration_secs: number | null;
  }>;
  is_playing: boolean;
  is_looping: boolean;
  voice_channel_id: string | null;
  started_at: number | null;
}

const toRustBotTrack = (track: RequestBotTrack) => ({
  id: track.id,
  title: track.title,
  artist: track.artist,
  url_or_id: track.url_or_id,
  requested_by: track.requestedBy
    ? { id: track.requestedBy.id, name: track.requestedBy.name }
    : null,
  thumbnail: track.thumbnail ?? null,
  duration_secs: track.duration_secs ?? null,
});

export async function ferrumBotResolveQuery(
  query: string
): Promise<FerrumResolvedBotTrack | null> {
  const clean = query.trim();
  if (!clean) return null;
  try {
    return await invoke<FerrumResolvedBotTrack>('ferrum_bot_resolve_query', {
      query: clean,
    });
  } catch {
    return null;
  }
}

export async function ferrumBotSyncState(
  serverId: string,
  botId: string,
  snapshot: {
    currentTrack: RequestBotTrack | null;
    queue: RequestBotTrack[];
    isPlaying: boolean;
    isLooping: boolean;
    voiceChannelId: string | null;
    startedAt?: number;
  }
): Promise<void> {
  if (!serverId) return;
  try {
    await invoke<FerrumBotQueueSnapshot>('ferrum_bot_sync_state', {
      serverId,
      botId: botId || 'usr_music_bot',
      snapshot: {
        current_track: snapshot.currentTrack ? toRustBotTrack(snapshot.currentTrack) : null,
        queue: (snapshot.queue || []).map(toRustBotTrack),
        is_playing: snapshot.isPlaying,
        is_looping: snapshot.isLooping,
        voice_channel_id: snapshot.voiceChannelId ?? null,
        started_at: snapshot.startedAt ?? null,
      },
    });
  } catch {}
}

export async function ferrumBotClear(serverId: string, botId = 'usr_music_bot'): Promise<void> {
  if (!serverId) return;
  try {
    await invoke<FerrumBotQueueSnapshot>('ferrum_bot_clear', { serverId, botId });
  } catch {}
}
