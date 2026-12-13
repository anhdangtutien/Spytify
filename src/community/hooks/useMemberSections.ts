import { useEffect, useMemo, useState } from 'react';
import { splitMemberSectionsNative } from '../../components/CommunityShared';

export interface MemberLike {
  id: string;
  status?: string;
  isHost?: boolean;
}

interface MemberSections<T> {
  bots: T[];
  online: T[];
  offline: T[];
}

/**
 * Splits Spy Jam members into bots / online humans / offline humans.
 * The grouping itself runs in the Rust core (with a JS fallback), so the
 * component only deals with the resulting arrays.
 */
export function useMemberSections<T extends MemberLike>(
  members: T[],
  activeBotIds: Iterable<string>,
  demandBotIds: string[]
): MemberSections<T> {
  const [nativeSplit, setNativeSplit] = useState<MemberSections<T> | null>(null);

  useEffect(() => {
    if (members.length === 0) {
      setNativeSplit(null);
      return;
    }
    let cancelled = false;
    splitMemberSectionsNative(members, activeBotIds, demandBotIds)
      .then(result => {
        if (!cancelled) setNativeSplit(result as MemberSections<T>);
      })
      .catch(() => {
        if (!cancelled) setNativeSplit(null);
      });
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [members, demandBotIds.join('|')]);

  const jsSplit = () => {
    const active = Array.from(activeBotIds);
    const isBot = (m: T) =>
      active.includes(m.id) ||
      m.isHost === true ||
      m.id === 'usr_host' ||
      m.id === 'usr_agent_01' ||
      m.id === 'usr_luna_lofi' ||
      m.id === 'usr_music_bot' ||
      m.id.startsWith('usr_music_bot') ||
      demandBotIds.includes(m.id);
    const bots: T[] = [];
    const online: T[] = [];
    const offline: T[] = [];
    for (const m of members) {
      if (isBot(m)) bots.push(m);
      else if (m.status === 'online' || m.status === 'dnd') online.push(m);
      else if (m.status === 'offline') offline.push(m);
    }
    return { bots, online, offline };
  };

  const fallback = useMemo(jsSplit, [members, demandBotIds.join('|')]);
  return {
    bots: nativeSplit?.bots ?? fallback.bots,
    online: nativeSplit?.online ?? fallback.online,
    offline: nativeSplit?.offline ?? fallback.offline,
  };
}