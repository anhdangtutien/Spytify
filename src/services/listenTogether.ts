import { RealtimeChannel } from '@supabase/supabase-js';
import { getSupabaseClient } from './supabase';
import { Track } from '../types';

export interface ListenTogetherTrackInfo {
  id: string;
  title: string;
  artist: string;
  album?: string;
  source: 'youtube' | 'soundcloud' | 'audius' | 'local';
  path_or_url: string;
  duration_secs: number;
  cover_art?: string | null;
}

export interface ListenTogetherSnapshot {
  roomId: string;
  hostName: string;
  track: ListenTogetherTrackInfo;
  isPlaying: boolean;
  currentTime: number;
  updatedAt: number;
}

const GUEST_TTL_MS = 10 * 60 * 1000;

let sessionRoomId: string | null = null;
let hostChannel: RealtimeChannel | null = null;
let hostRoomId: string | null = null;
let hostIsSubscribed = false;
const activeGuests = new Map<string, number>();
let hostGuestCountListener: ((count: number) => void) | null = null;
let lastEmittedGuestCount = -1;

function emitHostGuestCount() {
  pruneExpiredGuests();
  const count = activeGuests.size;
  if (count !== lastEmittedGuestCount) {
    lastEmittedGuestCount = count;
    hostGuestCountListener?.(count);
  }
}

export function getActiveHostGuestCount(): number {
  pruneExpiredGuests();
  return activeGuests.size;
}

let guestChannel: RealtimeChannel | null = null;
let guestRoomId: string | null = null;
let currentGuestId: string | null = null;

export function getOrCreateListenRoomId(): string {
  if (!sessionRoomId) {
    let hex = '';
    if (typeof globalThis.crypto?.getRandomValues === 'function') {
      const bytes = new Uint8Array(8);
      globalThis.crypto.getRandomValues(bytes);
      hex = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
    } else {
      hex = `${Math.random().toString(36).slice(2, 10)}${Math.random().toString(36).slice(2, 10)}`.slice(0, 16);
    }
    sessionRoomId = `spy_${hex}`;
  }
  return sessionRoomId;
}

export function serializeListenTrack(track: Track): ListenTogetherTrackInfo {
  const safeSource =
    track.source === 'youtube' ||
    track.source === 'soundcloud' ||
    track.source === 'audius' ||
    track.source === 'local'
      ? track.source
      : 'youtube';

  return {
    id: track.id,
    title: track.title || 'Spytify Track',
    artist: track.artist || 'Unknown Artist',
    album: track.album,
    source: safeSource,
    // Never leak local machine paths over Realtime
    path_or_url: safeSource === 'local' ? '' : track.path_or_url || '',
    duration_secs: Number(track.duration_secs) || 0,
    cover_art:
      track.cover_art && /^https?:\/\//i.test(track.cover_art)
        ? track.cover_art
        : null,
  };
}

function pruneExpiredGuests(nowMs: number = Date.now()) {
  for (const [gid, lastSeen] of activeGuests.entries()) {
    if (nowMs - lastSeen > GUEST_TTL_MS) {
      activeGuests.delete(gid);
    }
  }
}

export function startHostingListenRoom(
  roomId: string,
  _hostName: string,
  getSnapshot: () => ListenTogetherSnapshot | null,
  onGuestCountChange?: (count: number) => void
): void {
  const client = getSupabaseClient();
  if (!client || !roomId) return;

  if (onGuestCountChange) {
    hostGuestCountListener = onGuestCountChange;
  }

  if (hostChannel && hostRoomId === roomId) {
    emitHostGuestCount();
    return;
  }

  stopHostingListenRoom();
  hostGuestCountListener = onGuestCountChange ?? null;

  hostRoomId = roomId;
  hostIsSubscribed = false;
  const channel = client.channel(`listen_along:${roomId}`, {
    config: { broadcast: { self: false } },
  });

  channel.on('broadcast', { event: 'request_sync' }, ({ payload }) => {
    const guestId = String(payload?.guestId || '').trim() || 'guest';
    activeGuests.set(guestId, Date.now());
    emitHostGuestCount();
    const snapshot = getSnapshot();
    if (snapshot && hostIsSubscribed) {
      channel
        .send({
          type: 'broadcast',
          event: 'host_sync',
          payload: snapshot,
        })
        .catch(() => {});
    }
  });

  channel.on('broadcast', { event: 'guest_leave' }, ({ payload }) => {
    const guestId = String(payload?.guestId || '').trim();
    if (guestId) {
      activeGuests.delete(guestId);
      emitHostGuestCount();
    }
  });

  channel.subscribe((status) => {
    if (hostChannel !== channel) return;
    hostIsSubscribed = status === 'SUBSCRIBED';
  });

  hostChannel = channel;
}

export function broadcastHostListenState(snapshot: ListenTogetherSnapshot): void {
  emitHostGuestCount();
  // Zero Supabase egress when no friends are listening along
  if (!hostChannel || !hostIsSubscribed || activeGuests.size === 0) {
    return;
  }
  hostChannel
    .send({
      type: 'broadcast',
      event: 'host_sync',
      payload: snapshot,
    })
    .catch(() => {});
}

export function stopHostingListenRoom(): void {
  activeGuests.clear();
  if (lastEmittedGuestCount !== 0) {
    lastEmittedGuestCount = 0;
    hostGuestCountListener?.(0);
  }
  hostGuestCountListener = null;
  hostIsSubscribed = false;
  hostRoomId = null;
  if (hostChannel) {
    const ch = hostChannel;
    hostChannel = null;
    const client = getSupabaseClient();
    try {
      client?.removeChannel(ch);
    } catch {}
  }
}

export function joinListenRoom(
  roomId: string,
  guestId: string,
  onHostSync: (snapshot: ListenTogetherSnapshot) => void
): void {
  const client = getSupabaseClient();
  if (!client || !roomId) return;

  leaveListenRoom();

  guestRoomId = roomId;
  currentGuestId = guestId;
  const channel = client.channel(`listen_along:${roomId}`, {
    config: { broadcast: { self: false } },
  });

  channel.on('broadcast', { event: 'host_sync' }, ({ payload }) => {
    if (payload && payload.track) {
      onHostSync(payload as ListenTogetherSnapshot);
    }
  });

  channel.subscribe((status) => {
    if (guestChannel !== channel) return;
    if (status === 'SUBSCRIBED') {
      channel
        .send({
          type: 'broadcast',
          event: 'request_sync',
          payload: { guestId },
        })
        .catch(() => {});
    }
  });

  guestChannel = channel;
}

export function leaveListenRoom(): void {
  const ch = guestChannel;
  const gid = currentGuestId;
  guestChannel = null;
  guestRoomId = null;
  currentGuestId = null;
  if (ch) {
    try {
      if (gid) {
        ch.send({
          type: 'broadcast',
          event: 'guest_leave',
          payload: { guestId: gid },
        }).catch(() => {});
      }
      const client = getSupabaseClient();
      client?.removeChannel(ch);
    } catch {}
  }
}

export function getActiveGuestRoomId(): string | null {
  return guestRoomId;
}
