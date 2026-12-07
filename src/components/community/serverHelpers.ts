import {
  CommunityMessage,
  CommunityServer,
  CommunityServerTag,
  CommunityUserProfile,
} from '../../types';
import { getDeletedServerIds } from '../../services/supabase';
import {
  DEFAULT_SERVER_TAGS,
  DJ_BOT_TAGS,
  EMPTY_DEMAND_BOT_STATE,
  ServerDemandBotState,
} from './constants';

export const getServerTags = (server: CommunityServer): CommunityServerTag[] => {
  const custom = server.tags || [];
  const map = new Map<string, CommunityServerTag>();
  DEFAULT_SERVER_TAGS.forEach(t => map.set(t.id, t));
  custom.forEach(t => map.set(t.id, t));
  return Array.from(map.values());
};

export const getCleanMemberUsername = (
  member: { id: string; name?: string; username?: string; userProfile?: any },
  registeredUsersList: CommunityUserProfile[] = [],
  currentLoggedInUser: any = null
): string => {
  const raw = member.username || member.userProfile?.username;
  if (raw && !/^[0-9a-f\-]{12,}$/i.test(raw) && raw !== 'me' && raw !== 'usr_me') {
    return raw.startsWith('@') ? raw.slice(1) : raw;
  }
  const registered = registeredUsersList.find(u => u.id === member.id);
  if (registered?.username && !/^[0-9a-f\-]{12,}$/i.test(registered.username)) {
    return registered.username;
  }
  const candidateName = member.name || member.userProfile?.display_name || '';
  const sanitized = candidateName.toLowerCase().replace(/[^a-z0-9_]/g, '');
  if (sanitized && sanitized.length >= 2) {
    return sanitized;
  }
  if (
    currentLoggedInUser?.username &&
    (member.id === 'usr_me' || member.id === currentLoggedInUser.id)
  ) {
    return currentLoggedInUser.username;
  }
  return member.id.replace(/^usr_/, '');
};

export const getMemberTags = (
  userId: string,
  server: CommunityServer,
  currentUserId?: string,
  myParticipantId?: string,
  userNameOrDisplay?: string,
  realtimePresences?: Record<string, any>
): CommunityServerTag[] => {
  if (DJ_BOT_TAGS[userId]) {
    return DJ_BOT_TAGS[userId];
  }
  const allTags = getServerTags(server);
  const isMe =
    userId === 'usr_me' ||
    Boolean(currentUserId && userId === currentUserId) ||
    Boolean(myParticipantId && userId === myParticipantId);

  const memberTags = server.member_tags || {};
  let tagIds: string[] = [];
  let hasServerTagData = false;

  if (isMe) {
    const candidateKeys = [currentUserId, myParticipantId, 'usr_me', userId].filter(
      Boolean
    ) as string[];
    for (const k of candidateKeys) {
      if (Array.isArray(memberTags[k])) {
        tagIds = memberTags[k];
        hasServerTagData = true;
        break;
      }
    }
  } else {
    if (Array.isArray(memberTags[userId])) {
      tagIds = memberTags[userId];
      hasServerTagData = true;
    } else if (userNameOrDisplay && Array.isArray(memberTags[userNameOrDisplay])) {
      tagIds = memberTags[userNameOrDisplay];
      hasServerTagData = true;
    }
  }

  if (!hasServerTagData) {
    const rtTags = realtimePresences?.[userId]?.tags || realtimePresences?.[userId]?.tag_ids;
    if (Array.isArray(rtTags)) {
      return allTags.filter(t => rtTags.includes(t.id));
    }
  }

  return allTags.filter(t => tagIds.includes(t.id));
};

// Trích xuất video ID 11 ký tự từ link YouTube hoặc chuỗi ID (hỗ trợ watch, live, embed, shorts, youtu.be)
export const extractYouTubeId = (urlOrQuery: string): string | null => {
  if (!urlOrQuery) return null;
  const trimmed = urlOrQuery.trim();
  const regExp =
    /(?:youtu\.be\/|youtube\.com\/(?:embed\/|v\/|watch\?v=|watch\?.+&v=|live\/|shorts\/))([\w-]{11})/;
  const match = trimmed.match(regExp);
  if (match && match[1]) return match[1];
  if (/^[a-zA-Z0-9_-]{11}$/.test(trimmed)) return trimmed;
  try {
    const urlObj = new URL(trimmed.startsWith('http') ? trimmed : `https://${trimmed}`);
    const v = urlObj.searchParams.get('v');
    if (v && /^[a-zA-Z0-9_-]{11}$/.test(v)) return v;
    const pathParts = urlObj.pathname.split('/').filter(Boolean);
    const lastPart = pathParts[pathParts.length - 1];
    if (lastPart && /^[a-zA-Z0-9_-]{11}$/.test(lastPart)) return lastPart;
  } catch {}
  return null;
};

export const formatChatFileSize = (size: number): string =>
  size >= 1024 * 1024
    ? `${(size / (1024 * 1024)).toFixed(2)} MB`
    : `${(size / 1024).toFixed(1)} KB`;

export const sanitizeModeratorIds = (
  mods: unknown,
  ownerId?: string | null,
  kickedIds?: unknown,
  currentUserId?: string | null
): string[] => {
  if (!Array.isArray(mods)) return [];
  const kickedSet = new Set<string>(
    Array.isArray(kickedIds) ? kickedIds.filter(Boolean) : []
  );
  return Array.from(
    new Set(
      mods.filter(
        (id): id is string =>
          typeof id === 'string' &&
          Boolean(id) &&
          id !== ownerId &&
          !kickedSet.has(id) &&
          (!currentUserId || id !== 'usr_me')
      )
    )
  );
};

export const resolveServerRoleFlags = (srv: CommunityServer, userId?: string | null) => {
  if (!srv || srv.id === 'srv_none') {
    return { isOwner: false, isMod: false, canManage: false, badge: 'MEMBER' as const };
  }
  const isOwner = userId
    ? srv.owner_id === userId
    : !srv.owner_id || srv.owner_id === 'usr_me';
  const mods = Array.isArray(srv.moderator_ids) ? srv.moderator_ids : [];
  const isMod = Boolean(
    !isOwner && (userId ? mods.includes(userId) : mods.includes('usr_me'))
  );
  const badge: 'OWNER' | 'MOD' | 'MEMBER' = isOwner ? 'OWNER' : isMod ? 'MOD' : 'MEMBER';
  return { isOwner, isMod, canManage: isOwner || isMod, badge };
};

export const saveServerOrderIds = (
  userId: string | undefined | null,
  list: CommunityServer[]
): void => {
  if (!userId) return;
  try {
    localStorage.setItem(
      `spytify_server_order_${userId}`,
      JSON.stringify(list.filter(s => s.id !== 'srv_none').map(s => s.id))
    );
  } catch {}
};

export const applySavedServerOrder = (
  userId: string | undefined | null,
  list: CommunityServer[]
): CommunityServer[] => {
  if (!userId || list.length <= 1) return list;
  try {
    const raw = localStorage.getItem(`spytify_server_order_${userId}`);
    if (!raw) return list;
    const savedIds: string[] = JSON.parse(raw);
    if (!Array.isArray(savedIds) || savedIds.length === 0) return list;
    const rank = new Map<string, number>();
    savedIds.forEach((id, idx) => rank.set(id, idx));
    return [...list].sort((a, b) => {
      const ra = rank.has(a.id) ? rank.get(a.id)! : Number.MAX_SAFE_INTEGER;
      const rb = rank.has(b.id) ? rank.get(b.id)! : Number.MAX_SAFE_INTEGER;
      return ra - rb;
    });
  } catch {
    return list;
  }
};

export const dedupeServersById = (list: CommunityServer[]): CommunityServer[] => {
  const map = new Map<string, CommunityServer>();
  for (const s of list) {
    if (!s?.id || s.id === 'srv_none') continue;
    map.set(s.id, s);
  }
  return Array.from(map.values());
};

export const loadUserServersFromStorage = (userId?: string | null): CommunityServer[] => {
  if (!userId) {
    try {
      localStorage.removeItem('spytify_user_servers');
    } catch {}
    return [];
  }
  try {
    const userKey = `spytify_user_servers_${userId}`;
    let saved = localStorage.getItem(userKey);
    const legacySaved = localStorage.getItem('spytify_user_servers');
    if (!saved && legacySaved) {
      saved = legacySaved;
      localStorage.removeItem('spytify_user_servers');
    } else if (legacySaved) {
      localStorage.removeItem('spytify_user_servers');
    }
    if (saved) {
      const migratedFlag = localStorage.getItem('spytify_custom_srv_zero_members_v1');
      const parsed: CommunityServer[] = JSON.parse(saved);
      const deletedIds = getDeletedServerIds(userId);
      const cleaned = parsed
        .filter(s => !deletedIds.has(s.id))
        .filter(s => s.id.startsWith('srv_custom_') || s.is_custom)
        .filter(s => {
          const resolvedOwner = !s.owner_id || s.owner_id === 'usr_me' ? userId : s.owner_id;
          if (
            resolvedOwner !== userId &&
            Array.isArray(s.kicked_ids) &&
            s.kicked_ids.includes(userId)
          ) {
            return false;
          }
          const isOwnedByMe = resolvedOwner === userId;
          const isMemberOrMod =
            (Array.isArray(s.member_ids) && s.member_ids.includes(userId)) ||
            (Array.isArray(s.moderator_ids) && s.moderator_ids.includes(userId));
          return isOwnedByMe || isMemberOrMod;
        })
        .map(s => {
          const isOldDefaultMembers =
            !migratedFlag &&
            Array.isArray(s.member_ids) &&
            s.member_ids.length === 3 &&
            s.member_ids.includes('usr_me') &&
            s.member_ids.includes('usr_host') &&
            s.member_ids.includes('usr_agent_01');
          const resolvedOwnerId = !s.owner_id || s.owner_id === 'usr_me' ? userId : s.owner_id;
          const sanitizedMods = sanitizeModeratorIds(
            s.moderator_ids,
            resolvedOwnerId,
            s.kicked_ids,
            userId
          );
          const rawMembers = isOldDefaultMembers
            ? [userId]
            : (s.member_ids || [userId]).filter(id => id && id !== 'usr_me');
          const memberSet = new Set(rawMembers);
          memberSet.add(userId);
          const draft: CommunityServer = {
            ...s,
            is_custom: true,
            owner_id: resolvedOwnerId,
            channels: s.channels.filter(c => c.type !== 'stage'),
            member_ids: Array.from(memberSet),
            moderator_ids: sanitizedMods,
          };
          const { badge } = resolveServerRoleFlags(draft, userId);
          return {
            ...draft,
            badge,
          };
        });
      const ordered = applySavedServerOrder(userId, dedupeServersById(cleaned));
      if (!migratedFlag) {
        localStorage.setItem('spytify_custom_srv_zero_members_v1', '1');
      }
      localStorage.setItem(userKey, JSON.stringify(ordered));
      return ordered;
    }
  } catch {}
  return [];
};

export const getMessageIdTimestamp = (id?: string): number => {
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

export const formatMessageTimestamp = (timeStr?: string): string => {
  if (!timeStr) return '';
  if (/^\d{1,2}:\d{2}(?::\d{2})?\s*(AM|PM)?$/i.test(timeStr)) return timeStr;
  const date = new Date(timeStr);
  if (Number.isNaN(date.getTime())) return timeStr;
  const now = new Date();
  const isToday =
    date.getDate() === now.getDate() &&
    date.getMonth() === now.getMonth() &&
    date.getFullYear() === now.getFullYear();
  const timeStrFormatted = date.toLocaleTimeString([], {
    hour: '2-digit',
    minute: '2-digit',
  });
  if (isToday) return timeStrFormatted;
  const dateStrFormatted = date.toLocaleDateString([], {
    day: '2-digit',
    month: '2-digit',
  });
  return `${dateStrFormatted} ${timeStrFormatted}`;
};

export const sortMessagesChronologically = (
  msgs: CommunityMessage[]
): CommunityMessage[] => {
  return [...msgs].sort((a, b) => {
    const diff = parseMsgTimestamp(a.created_at, a.id) - parseMsgTimestamp(b.created_at, b.id);
    if (diff !== 0) return diff;
    const idDiff = getMessageIdTimestamp(a.id) - getMessageIdTimestamp(b.id);
    if (idDiff !== 0) return idDiff;
    return (a.id || '').localeCompare(b.id || '');
  });
};

export const getDemandBotKey = (
  srvId: string,
  botId: string = 'usr_music_bot'
): string => `${srvId}::${botId}`;

export const parseDemandBotKey = (key: string): { srvId: string; botId: string } => {
  const idx = key.indexOf('::');
  if (idx !== -1) {
    return { srvId: key.slice(0, idx), botId: key.slice(idx + 2) };
  }
  return { srvId: key, botId: 'usr_music_bot' };
};

export const getServerRythmBotFromRecord = (
  all: Record<string, ServerDemandBotState>,
  srvId: string,
  botId: string = 'usr_music_bot'
): ServerDemandBotState => {
  const key = getDemandBotKey(srvId, botId);
  if (all[key]) return all[key];
  if (
    all[srvId] &&
    (botId === 'usr_music_bot' || !Object.keys(all).some(k => k.startsWith(`${srvId}::`)))
  ) {
    return all[srvId];
  }
  return EMPTY_DEMAND_BOT_STATE;
};

/**
 * Remove a departed member from server member_ids, moderator_ids, and member_tags.
 * Returns null if the server does not contain that member (or if target is the server owner).
 */
export const stripDepartedMemberFromServer = (
  srv: CommunityServer,
  departedUserId: string
): CommunityServer | null => {
  if (!srv || srv.id === 'srv_none' || !departedUserId || srv.owner_id === departedUserId) {
    return null;
  }
  const hadMember = Array.isArray(srv.member_ids) && srv.member_ids.includes(departedUserId);
  const hadMod = Array.isArray(srv.moderator_ids) && srv.moderator_ids.includes(departedUserId);
  const hadTags = Boolean(srv.member_tags && Object.prototype.hasOwnProperty.call(srv.member_tags, departedUserId));
  if (!hadMember && !hadMod && !hadTags) {
    return null;
  }
  let nextMemberTags = srv.member_tags;
  if (hadTags && srv.member_tags) {
    nextMemberTags = { ...srv.member_tags };
    delete nextMemberTags[departedUserId];
  }
  return {
    ...srv,
    member_ids: Array.isArray(srv.member_ids)
      ? srv.member_ids.filter(id => id !== departedUserId)
      : srv.member_ids,
    moderator_ids: Array.isArray(srv.moderator_ids)
      ? srv.moderator_ids.filter(id => id !== departedUserId)
      : srv.moderator_ids,
    ...(nextMemberTags !== srv.member_tags ? { member_tags: nextMemberTags } : {}),
  };
};

/**
 * Inspect system join/leave notices (`msg_welcome_` vs `msg_leave_`) and return user IDs
 * whose latest leave notice is newer than their latest join notice.
 */
export const extractDepartedUserIdsFromMessages = (
  messages: Array<{ id?: string; sender_id?: string; user_id?: string; created_at?: string }>
): Set<string> => {
  const latestLeave = new Map<string, number>();
  const latestJoin = new Map<string, number>();

  for (const msg of messages) {
    const id = String(msg?.id || '');
    const uid = msg?.sender_id || msg?.user_id || '';
    if (!uid || uid === 'usr_me') continue;
    const ts = parseMsgTimestamp(msg?.created_at, id);

    if (id.startsWith('msg_leave_')) {
      const prev = latestLeave.get(uid) ?? -1;
      if (ts >= prev) latestLeave.set(uid, ts);
    } else if (id.startsWith('msg_welcome_')) {
      const prev = latestJoin.get(uid) ?? -1;
      if (ts >= prev) latestJoin.set(uid, ts);
    }
  }

  const departed = new Set<string>();
  latestLeave.forEach((leaveTs, uid) => {
    const joinTs = latestJoin.get(uid) ?? -1;
    if (leaveTs >= 0 && leaveTs > joinTs) {
      departed.add(uid);
    }
  });
  return departed;
};

/**
 * Reconcile authoritative cloud member_ids (when present) without resurrecting stale local
 * or historical chat authors, filtering out kicked and departed users (except owner).
 */
export const reconcileServerMemberIds = (params: {
  cloudMemberIds?: string[] | null;
  localMemberIds?: string[] | null;
  ownerId?: string | null;
  currentUserId?: string | null;
  kickedIds?: string[] | null;
  departedIds?: Iterable<string> | null;
}): string[] => {
  const {
    cloudMemberIds,
    localMemberIds,
    ownerId,
    currentUserId,
    kickedIds,
    departedIds,
  } = params;
  const hasCloudAuthority = Array.isArray(cloudMemberIds);
  const baseMembers = hasCloudAuthority
    ? (cloudMemberIds as string[])
    : Array.isArray(localMemberIds)
    ? localMemberIds
    : [];

  const kickedSet = new Set<string>(Array.isArray(kickedIds) ? kickedIds.filter(Boolean) : []);
  const departedSet = new Set<string>(departedIds ? Array.from(departedIds).filter(Boolean) : []);

  const combined = new Set<string>(baseMembers);
  if (ownerId && ownerId !== 'usr_me') {
    combined.add(ownerId);
  }
  if (
    currentUserId &&
    currentUserId !== 'usr_me' &&
    !kickedSet.has(currentUserId) &&
    !departedSet.has(currentUserId)
  ) {
    combined.add(currentUserId);
  }

  return Array.from(combined).filter(id => {
    if (!id || id === 'usr_me') return false;
    if (id === ownerId) return true;
    return !kickedSet.has(id) && !departedSet.has(id);
  });
};
