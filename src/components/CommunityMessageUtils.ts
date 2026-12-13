// Pure CommunityView chat-message helpers (timestamp parsing/formatting and
// system-notice dedupe). Module-level so they can be unit-tested and later
// ported to the Rust core.
import type { CommunityMessage } from '../types';

export const getMessageIdTimestamp = (id?: string) => {
  const match = id?.match(/(\d{13})/);
  return match ? Number(match[1]) : 0;
};

export const parseMsgTimestamp = (timeStr?: string, messageId?: string): number => {
  if (timeStr && /^\d{4}-\d{2}-\d{2}/.test(timeStr)) {
    const parsed = new Date(timeStr).getTime();
    if (Number.isFinite(parsed) && parsed > 0) return parsed;
  }
  const idTimestamp = getMessageIdTimestamp(messageId);
  if (idTimestamp && idTimestamp > 0) return idTimestamp;

  if (timeStr) {
    const match = String(timeStr).match(/^(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(AM|PM)?$/i);
    if (match) {
      let hours = parseInt(match[1], 10);
      const minutes = parseInt(match[2], 10);
      const isPm = match[4]?.toUpperCase() === 'PM';
      if (isPm && hours < 12) hours += 12;
      if (!isPm && hours === 12) hours = 0;
      const d = new Date();
      d.setHours(hours, minutes, 0, 0);
      return d.getTime();
    }
    const parsed = new Date(timeStr).getTime();
    if (Number.isFinite(parsed)) return parsed;
  }
  return 0;
};

export const formatMessageTimestamp = (timeStr?: string) => {
  if (!timeStr) return '';
  if (/^\d{1,2}:\d{2}(?::\d{2})?\s*(AM|PM)?$/i.test(timeStr)) return timeStr;
  const date = new Date(timeStr);
  if (Number.isNaN(date.getTime())) return timeStr;
  const now = new Date();
  const isToday =
    date.getDate() === now.getDate() &&
    date.getMonth() === now.getMonth() &&
    date.getFullYear() === now.getFullYear();
  const timeStrFormatted = date.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  if (isToday) return timeStrFormatted;
  const dateStrFormatted = date.toLocaleDateString([], { day: '2-digit', month: '2-digit' });
  return `${dateStrFormatted} ${timeStrFormatted}`;
};

export const WELCOME_NOTICE_DEDUPE_MS = 10 * 60 * 1000;
export const LEAVE_NOTICE_DEDUPE_MS = 30 * 1000;

export const getSystemNoticeDedupeMeta = (
  msg: Pick<CommunityMessage, 'id' | 'server_id' | 'channel_id' | 'user_id' | 'username'>
): { key: string; windowMs: number } | null => {
  const idStr = String(msg?.id || '');
  const actor = String(msg?.user_id || msg?.username || '').trim().toLowerCase();
  if (idStr.startsWith('msg_welcome_')) {
    return {
      key: `welcome|${msg.server_id || ''}|${msg.channel_id || ''}|${actor}`,
      windowMs: WELCOME_NOTICE_DEDUPE_MS,
    };
  }
  if (idStr.startsWith('msg_leave_')) {
    return {
      key: `leave|${msg.server_id || ''}|${msg.channel_id || ''}|${actor}`,
      windowMs: LEAVE_NOTICE_DEDUPE_MS,
    };
  }
  return null;
};

export const isDuplicateSystemNotice = (
  existingMsgs: CommunityMessage[],
  candidate: CommunityMessage
): boolean => {
  const meta = getSystemNoticeDedupeMeta(candidate);
  if (!meta) return false;
  const candidateTs = parseMsgTimestamp(candidate.created_at, candidate.id) || Date.now();
  return existingMsgs.some(existing => {
    if (existing.id === candidate.id) return true;
    const existingMeta = getSystemNoticeDedupeMeta(existing);
    if (!existingMeta || existingMeta.key !== meta.key) return false;
    const existingTs = parseMsgTimestamp(existing.created_at, existing.id) || candidateTs;
    return Math.abs(candidateTs - existingTs) <= meta.windowMs;
  });
};


import { invoke } from '@tauri-apps/api/core';

const canInvoke = () => typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;

const jsSort = <T extends CommunityMessage>(messages: T[]): T[] =>
  [...messages].sort((a, b) => {
    const ta = parseMsgTimestamp(a.created_at, a.id);
    const tb = parseMsgTimestamp(b.created_at, b.id);
    if (ta !== tb) return ta - tb;
    const ia = getMessageIdTimestamp(a.id);
    const ib = getMessageIdTimestamp(b.id);
    if (ia !== ib) return ia - ib;
    return (a.id || '').localeCompare(b.id || '');
  });

/** Rust-backed chronological sort (falls back to the JS helper off-Tauri). */
export async function sortMessagesNative<T extends CommunityMessage>(messages: T[]): Promise<T[]> {
  if (!canInvoke()) return jsSort(messages);
  try {
    return await invoke<T[]>('sort_messages', { messages });
  } catch {
    return jsSort(messages);
  }
}

/** Rust-backed merge + de-dupe by id (falls back to the JS helper off-Tauri). */
export async function mergeMessagesNative<T extends CommunityMessage>(existing: T[], incoming: T[]): Promise<T[]> {
  const jsMerge = () => {
    const byId = new Map<string, T>();
    for (const msg of [...existing, ...incoming]) {
      if (!msg.id) continue;
      byId.set(msg.id, msg);
    }
    return jsSort([...byId.values()]);
  };
  if (!canInvoke()) return jsMerge();
  try {
    return await invoke<T[]>('merge_messages', { existing, incoming });
  } catch {
    return jsMerge();
  }
}
/**
 * Serializes message merges so Rust-backed `await` steps can never interleave
 * and drop a message. Callers pass a getter for the latest list and a setter
 * that applies the merged result.
 */
export function createMessageMergeQueue(
  applyMerged: (merged: CommunityMessage[]) => void
): (incoming: CommunityMessage[], getCurrent: () => CommunityMessage[]) => Promise<void> {
  let chain: Promise<void> = Promise.resolve();
  return (incoming, getCurrent) => {
    chain = chain
      .then(async () => {
        const current = getCurrent();
        const merged = await mergeMessagesNative(current, incoming);
        applyMerged(merged);
      })
      .catch(() => {});
    return chain;
  };
}