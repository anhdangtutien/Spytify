export interface IncomingVoiceInviteItem {
  callId?: string;
  isDmCall?: boolean;
  isTextRoom?: boolean;
  roomId?: string;
  fromUserId: string;
  fromUserName: string;
  fromUserAvatar?: string | null;
  targetUserId: string;
  targetUserName?: string;
  serverId: string;
  serverName: string;
  channelId: string;
  channelName: string;
  timestamp: number;
  receivedAt?: number;
}

export const MAX_STACKED_VOICE_INVITES = 3;
export const VOICE_INVITE_TTL_MS = 30_000;

export function isDmVoiceInvite(inv: Pick<IncomingVoiceInviteItem, 'isDmCall' | 'serverId'>): boolean {
  return Boolean(inv.isDmCall || inv.serverId === 'dm_private');
}

export function getVoiceInviteKey(
  inv: Pick<IncomingVoiceInviteItem, 'isDmCall' | 'serverId' | 'fromUserId' | 'channelId'>
): string {
  const kind = isDmVoiceInvite(inv) ? 'dm' : 'room';
  return `${kind}:${inv.fromUserId || ''}:${inv.channelId || inv.serverId || ''}`;
}

export function upsertVoiceInviteQueue(
  queue: IncomingVoiceInviteItem[],
  incoming: IncomingVoiceInviteItem,
  now = Date.now()
): IncomingVoiceInviteItem[] {
  if (!incoming || !incoming.fromUserId) return queue;
  const key = getVoiceInviteKey(incoming);
  const existing = queue.find(item => getVoiceInviteKey(item) === key);
  const entry: IncomingVoiceInviteItem = {
    ...incoming,
    receivedAt: existing?.receivedAt ?? now,
  };

  const withoutDup = queue.filter(item => getVoiceInviteKey(item) !== key);
  const merged = [entry, ...withoutDup];

  return merged.slice(0, MAX_STACKED_VOICE_INVITES);
}

export function removeVoiceInviteFromQueue(
  queue: IncomingVoiceInviteItem[],
  matcher: {
    key?: string;
    callId?: string;
    channelId?: string;
    fromUserId?: string;
  }
): IncomingVoiceInviteItem[] {
  if (matcher.key) {
    return queue.filter(item => getVoiceInviteKey(item) !== matcher.key);
  }
  return queue.filter(item => {
    if (matcher.callId && item.callId === matcher.callId) return false;
    if (matcher.channelId) {
      const sameChannel = item.channelId === matcher.channelId;
      const sameSender = !matcher.fromUserId || item.fromUserId === matcher.fromUserId;
      if (sameChannel && sameSender) return false;
    } else if (matcher.fromUserId && item.fromUserId === matcher.fromUserId) {
      return false;
    }
    return true;
  });
}

export function pruneExpiredVoiceInvites(
  queue: IncomingVoiceInviteItem[],
  now = Date.now(),
  ttlMs = VOICE_INVITE_TTL_MS
): IncomingVoiceInviteItem[] {
  return queue.filter(item => {
    const started = item.receivedAt ?? item.timestamp ?? now;
    return now - started < ttlMs;
  });
}

export function orderVoiceInviteDeck(
  invites: IncomingVoiceInviteItem[],
  selectedKey: string | null
): IncomingVoiceInviteItem[] {
  if (!selectedKey || invites.length <= 1) return invites;
  const selected = invites.find(item => getVoiceInviteKey(item) === selectedKey);
  if (!selected) return invites;
  return [selected, ...invites.filter(item => getVoiceInviteKey(item) !== selectedKey)];
}

export function resolveNextSelectedInviteKey(
  prevInvites: IncomingVoiceInviteItem[],
  nextInvites: IncomingVoiceInviteItem[],
  currentSelectedKey: string | null
): string | null {
  if (nextInvites.length === 0) return null;
  const prevKeySet = new Set(prevInvites.map(getVoiceInviteKey));
  if (nextInvites.some(item => !prevKeySet.has(getVoiceInviteKey(item)))) {
    return getVoiceInviteKey(nextInvites[0]);
  }
  if (
    currentSelectedKey &&
    nextInvites.some(item => getVoiceInviteKey(item) === currentSelectedKey)
  ) {
    return currentSelectedKey;
  }
  return getVoiceInviteKey(nextInvites[0]);
}
