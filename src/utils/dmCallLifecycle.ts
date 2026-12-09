export const DM_CALL_RING_TIMEOUT_SECONDS = 30;
export const DM_CALL_RECONNECT_GRACE_SECONDS = 60;

export type DmCallWaitMode = 'connected' | 'ringing' | 'reconnecting';

export interface ActiveDmRejoinBanner {
  friendId: string;
  friendName: string;
  friendAvatar?: string | null;
  channelId: string;
  expiresAt: number;
}

export function resolveDmCallWaitMode(params: {
  isConnected: boolean;
  hasConnectedOnce: boolean;
}): DmCallWaitMode {
  if (params.isConnected) return 'connected';
  if (params.hasConnectedOnce) return 'reconnecting';
  return 'ringing';
}

export function getDmCallTimeoutSeconds(mode: DmCallWaitMode): number {
  if (mode === 'reconnecting') return DM_CALL_RECONNECT_GRACE_SECONDS;
  if (mode === 'ringing') return DM_CALL_RING_TIMEOUT_SECONDS;
  return 0;
}

export function shouldPlayOutgoingRingtone(params: {
  isDmCall: boolean;
  waitMode: DmCallWaitMode;
  isBot: boolean;
  hasIncomingInvites: boolean;
}): boolean {
  return Boolean(
    params.isDmCall &&
      params.waitMode === 'ringing' &&
      !params.isBot &&
      !params.hasIncomingInvites
  );
}

export function getRemainingGraceSeconds(expiresAt: number, now = Date.now()): number {
  return Math.max(0, Math.ceil((expiresAt - now) / 1000));
}

export function isGraceBannerActive(
  banner: ActiveDmRejoinBanner | null,
  friendId: string | undefined,
  now = Date.now()
): boolean {
  return Boolean(banner && friendId && banner.friendId === friendId && banner.expiresAt > now);
}
