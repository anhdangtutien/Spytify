import { invoke } from '@tauri-apps/api/core';
import { User } from '../types';
import { getSupabaseClient, isSupabaseConfigured } from './supabase';

export const READ_STATE_ROOM_ID = '__spytify_read_state__';

export interface CloudReadState {
  dmReadAt: Record<string, string>;
  channelReadAt: Record<string, string>;
  updatedAt: string;
}

export function getReadStateRowId(userId: string): string {
  return `read_state_${userId}`;
}

export function getLocalReadStateKey(userId: string): string {
  return `spytify_read_state_${userId}`;
}

export function createEmptyReadState(): CloudReadState {
  return {
    dmReadAt: {},
    channelReadAt: {},
    updatedAt: '',
  };
}

export function toEpochMs(isoOrMs?: string | number | null): number {
  if (isoOrMs === null || isoOrMs === undefined || isoOrMs === '') return 0;
  if (typeof isoOrMs === 'number') {
    return Number.isFinite(isoOrMs) && isoOrMs > 0 ? isoOrMs : 0;
  }
  const trimmed = String(isoOrMs).trim();
  if (!trimmed) return 0;
  if (/^\d{10,13}$/.test(trimmed)) {
    const num = Number(trimmed);
    return Number.isFinite(num) && num > 0 ? (trimmed.length === 10 ? num * 1000 : num) : 0;
  }
  const parsed = Date.parse(trimmed);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
}

export function maxIsoTimestamp(...candidates: Array<string | null | undefined>): string {
  let bestMs = 0;
  let bestIso = '';
  for (const candidate of candidates) {
    const ms = toEpochMs(candidate);
    if (ms > bestMs) {
      bestMs = ms;
      bestIso = new Date(ms).toISOString();
    }
  }
  return bestIso || new Date().toISOString();
}

function sanitizeTimestampMap(raw: unknown): Record<string, string> {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  const out: Record<string, string> = {};
  for (const [key, val] of Object.entries(raw as Record<string, unknown>)) {
    if (!key || typeof val !== 'string') continue;
    const ms = toEpochMs(val);
    if (ms > 0) {
      out[key] = new Date(ms).toISOString();
    }
  }
  return out;
}

function normalizeReadState(raw: unknown): CloudReadState {
  if (!raw || typeof raw !== 'object') return createEmptyReadState();
  const obj = raw as Record<string, unknown>;
  const dmReadAt = sanitizeTimestampMap(obj.dmReadAt);
  const channelReadAt = sanitizeTimestampMap(obj.channelReadAt);
  const updatedMs = toEpochMs(typeof obj.updatedAt === 'string' ? obj.updatedAt : '');
  return {
    dmReadAt,
    channelReadAt,
    updatedAt: updatedMs > 0 ? new Date(updatedMs).toISOString() : '',
  };
}

function mergeTimestampMaps(
  localMap: Record<string, string>,
  remoteMap: Record<string, string>
): Record<string, string> {
  const merged: Record<string, string> = {};
  const keys = new Set([...Object.keys(localMap), ...Object.keys(remoteMap)]);
  for (const key of keys) {
    const localMs = toEpochMs(localMap[key]);
    const remoteMs = toEpochMs(remoteMap[key]);
    const winnerMs = Math.max(localMs, remoteMs);
    if (winnerMs > 0) {
      merged[key] = new Date(winnerMs).toISOString();
    }
  }
  return merged;
}

/**
 * Monotonically merges local and remote read-state watermarks so read timestamps never regress.
 */
export function mergeReadStates(local: CloudReadState, remote: CloudReadState): CloudReadState {
  const safeLocal = normalizeReadState(local);
  const safeRemote = normalizeReadState(remote);
  const localUpdatedMs = toEpochMs(safeLocal.updatedAt);
  const remoteUpdatedMs = toEpochMs(safeRemote.updatedAt);
  const bestUpdatedMs = Math.max(localUpdatedMs, remoteUpdatedMs);
  return {
    dmReadAt: mergeTimestampMaps(safeLocal.dmReadAt, safeRemote.dmReadAt),
    channelReadAt: mergeTimestampMaps(safeLocal.channelReadAt, safeRemote.channelReadAt),
    updatedAt: bestUpdatedMs > 0 ? new Date(bestUpdatedMs).toISOString() : '',
  };
}

/**
 * Returns true if the message timestamp is at or before the saved read watermark.
 */
export function isMessageAlreadyReadByWatermark(
  messageSentAt?: string | null,
  readAtIso?: string | null
): boolean {
  const readMs = toEpochMs(readAtIso);
  const msgMs = toEpochMs(messageSentAt);
  return readMs > 0 && msgMs > 0 && msgMs <= readMs;
}

/**
 * Returns target IDs whose read watermark strictly advanced from `prevMap` to `nextMap`.
 */
export function findAdvancedReadTargets(
  prevMap: Record<string, string>,
  nextMap: Record<string, string>
): string[] {
  const advanced: string[] = [];
  for (const [key, nextVal] of Object.entries(nextMap)) {
    const nextMs = toEpochMs(nextVal);
    const prevMs = toEpochMs(prevMap[key]);
    if (nextMs > prevMs) {
      advanced.push(key);
    }
  }
  return advanced;
}

/**
 * Decides whether an incoming historical DM row should increment unread notifications.
 */
export function shouldCountIncomingDmAsUnread(params: {
  messageSentAt?: string | null;
  dmReadAt?: string | null;
  isAlreadyInitialized: boolean;
  hasCloudReadState: boolean;
}): boolean {
  if (isMessageAlreadyReadByWatermark(params.messageSentAt, params.dmReadAt)) {
    return false;
  }
  if (!params.isAlreadyInitialized && !params.hasCloudReadState) {
    return false;
  }
  return true;
}

export function loadLocalReadState(userId: string): CloudReadState {
  if (typeof localStorage === 'undefined' || !userId) return createEmptyReadState();
  try {
    const raw = localStorage.getItem(getLocalReadStateKey(userId));
    if (!raw) return createEmptyReadState();
    return normalizeReadState(JSON.parse(raw));
  } catch {
    return createEmptyReadState();
  }
}

export function saveLocalReadState(userId: string, state: CloudReadState): void {
  if (typeof localStorage === 'undefined' || !userId) return;
  try {
    localStorage.setItem(getLocalReadStateKey(userId), JSON.stringify(normalizeReadState(state)));
  } catch {}
}

export async function cloudFetchReadState(
  userId: string
): Promise<{ state: CloudReadState; existsInCloud: boolean }> {
  const local = loadLocalReadState(userId);
  const client = getSupabaseClient();
  if (!client || !isSupabaseConfigured() || !userId) {
    return { state: local, existsInCloud: false };
  }

  try {
    const { data, error } = await client
      .from('spytify_direct_messages')
      .select('content, sent_at')
      .eq('id', getReadStateRowId(userId))
      .maybeSingle();

    if (!error && data?.content) {
      const parsed = normalizeReadState(JSON.parse(data.content));
      if (!parsed.updatedAt && data.sent_at) {
        parsed.updatedAt = maxIsoTimestamp(data.sent_at);
      }
      const merged = mergeReadStates(local, parsed);
      saveLocalReadState(userId, merged);
      return { state: merged, existsInCloud: true };
    }
  } catch {}

  return { state: local, existsInCloud: false };
}

export async function cloudPushReadState(
  user: Pick<User, 'id' | 'username' | 'display_name'>,
  state: CloudReadState
): Promise<void> {
  if (!user?.id) return;
  const normalized = normalizeReadState(state);
  saveLocalReadState(user.id, normalized);

  const client = getSupabaseClient();
  if (!client || !isSupabaseConfigured()) return;

  const sentAt = normalized.updatedAt || new Date().toISOString();
  await client.from('spytify_direct_messages').upsert(
    {
      id: getReadStateRowId(user.id),
      room_id: READ_STATE_ROOM_ID,
      sender_id: user.id,
      receiver_id: user.id,
      sender_username: user.username || 'operative',
      sender_display_name: user.display_name || user.username || 'Operative',
      content: JSON.stringify({ ...normalized, updatedAt: sentAt }),
      sent_at: sentAt,
    },
    { onConflict: 'id' }
  );
}
// ---------------------------------------------------------------------------
// Native (Rust) fast paths — same semantics as the JS implementations above.
// ---------------------------------------------------------------------------

const canInvokeNative = (): boolean =>
  typeof window !== 'undefined' && '__TAURI_INTERNALS__' in (window as any);

export async function mergeReadStatesNative(
  local: CloudReadState,
  remote: CloudReadState
): Promise<CloudReadState> {
  if (!canInvokeNative()) return mergeReadStates(local, remote);
  try {
    const merged = await invoke<CloudReadState>('merge_read_states', { local, remote });
    if (merged && typeof merged === 'object') {
      return {
        dmReadAt: merged.dmReadAt || {},
        channelReadAt: merged.channelReadAt || {},
        updatedAt: merged.updatedAt || '',
      };
    }
    return mergeReadStates(local, remote);
  } catch {
    return mergeReadStates(local, remote);
  }
}

export async function findAdvancedReadTargetsNative(
  prevMap: Record<string, string>,
  nextMap: Record<string, string>
): Promise<string[]> {
  if (!canInvokeNative()) return findAdvancedReadTargets(prevMap, nextMap);
  try {
    return await invoke<string[]>('find_advanced_read_targets', {
      prevMap,
      nextMap,
    });
  } catch {
    return findAdvancedReadTargets(prevMap, nextMap);
  }
}
