import { useRef, useState } from 'react';
import { invoke } from '@tauri-apps/api/core';
import type { CommunityMessage, CommunityServer } from '../../types';
import { MAX_CHAT_MESSAGES_LIMIT } from '../cloud';
import {
  getMessageIdTimestamp,
  getSystemNoticeDedupeMeta,
  parseMsgTimestamp,
} from '../../components/CommunityMessageUtils';
import { storageGet, storageRemove, storageSet } from '../storage';

interface UseChatMessagesParams {
  userId?: string | null;
  selectedServer: CommunityServer;
}

/**
 * Core chat-message state: chronological ordering, system-notice de-dupe,
 * localStorage cache and per-server message limits. Extracted from
 * CommunityView so the component only consumes the results.
 */
export function useChatMessages({ userId, selectedServer }: UseChatMessagesParams) {
  const sortMessagesChronologically = (msgs: CommunityMessage[]): CommunityMessage[] =>
    [...msgs].sort((a, b) => {
      const diff = parseMsgTimestamp(a.created_at, a.id) - parseMsgTimestamp(b.created_at, b.id);
      if (diff !== 0) return diff;
      const idDiff = getMessageIdTimestamp(a.id) - getMessageIdTimestamp(b.id);
      if (idDiff !== 0) return idDiff;
      return (a.id || '').localeCompare(b.id || '');
    });

  const dedupeSystemNoticeMessages = (msgs: CommunityMessage[]): CommunityMessage[] => {
    const sorted = sortMessagesChronologically(msgs);
    const lastTsByKey = new Map<string, number>();
    return sorted.filter(m => {
      const meta = getSystemNoticeDedupeMeta(m);
      if (!meta) return true;
      const ts = parseMsgTimestamp(m.created_at, m.id) || Date.now();
      const prevTs = lastTsByKey.get(meta.key);
      if (prevTs !== undefined && Math.abs(ts - prevTs) <= meta.windowMs) return false;
      lastTsByKey.set(meta.key, ts);
      return true;
    });
  };

  const [messages, setMessages] = useState<CommunityMessage[]>(() => {
    if (!userId) return [];
    try {
      const saved =
        storageGet(`spytify_server_messages_${userId || 'guest'}`) ||
        storageGet('spytify_server_messages');
      if (saved) {
        const parsed = JSON.parse(saved);
        if (Array.isArray(parsed)) return sortMessagesChronologically(parsed);
      }
    } catch {}
    return [];
  });

  const messagesRef = useRef<CommunityMessage[]>(messages);
  messagesRef.current = messages;

  const persistChainRef = useRef<Promise<void>>(Promise.resolve());

  const writeCompactCacheToStorage = (key: string, list: CommunityMessage[]) => {

    const PER_SERVER_CACHE_LIMIT = 60;

    const perServerCount = new Map<string, number>();

    const compact: CommunityMessage[] = [];

    const isHeavyDataUrl = (v?: string | null) =>

      typeof v === 'string' && v.startsWith('data:') && v.length > 4096;

    for (let i = list.length - 1; i >= 0; i--) {

      const m = list[i];

      const serverKey = m.server_id || 'srv_unknown';

      const count = perServerCount.get(serverKey) || 0;

      if (count >= PER_SERVER_CACHE_LIMIT) continue;

      perServerCount.set(serverKey, count + 1);

      compact.push({

        ...m,

        image_url: isHeavyDataUrl(m.image_url) ? null : m.image_url,

        avatar: isHeavyDataUrl(m.avatar) ? null : m.avatar,

        file_attachment:

          m.file_attachment && isHeavyDataUrl((m.file_attachment as any).url) ? null : m.file_attachment,

      });

    }

    compact.reverse();

    try {

      storageSet(key, JSON.stringify(compact));

    } catch {

      storageRemove(key);

    }

  };



  // Cache compaction now runs in Rust; writes are serialised so an older

  // snapshot can never overwrite a newer one.

  const persistServerMessagesCache = (targetUserId: string | undefined | null, list: CommunityMessage[]) => {

    if (!targetUserId) return;

    const key = `spytify_server_messages_${targetUserId}`;

    const snapshot = list;

    const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;

    if (!canInvoke) {

      writeCompactCacheToStorage(key, snapshot);

      return;

    }

    persistChainRef.current = persistChainRef.current

      .then(async () => {

        try {

          const compact = await invoke<CommunityMessage[]>('compact_message_cache', {

            messages: snapshot,

            perServerLimit: 60,

          });

          try {

            storageSet(key, JSON.stringify(compact));

          } catch {

            storageRemove(key);

          }

        } catch {

          writeCompactCacheToStorage(key, snapshot);

        }

      })

      .catch(() => {});

  };

  const getEffectiveMsgLimit = (srv?: CommunityServer) =>
    Math.min(srv?.message_limit || selectedServer?.message_limit || MAX_CHAT_MESSAGES_LIMIT, MAX_CHAT_MESSAGES_LIMIT);

  return {
    messages,
    setMessages,
    messagesRef,
    sortMessagesChronologically,
    dedupeSystemNoticeMessages,
    persistServerMessagesCache,
    getEffectiveMsgLimit,
  };
}