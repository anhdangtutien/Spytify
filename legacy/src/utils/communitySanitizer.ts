import { invoke } from '@tauri-apps/api/core';
import {
  CommunityFileAttachment,
  CommunityMessage,
  Track,
} from '../types';
import {
  decodeMessageEnvelope,
  MAX_CHAT_FILE_SIZE_LIMIT,
  sanitizeReactions,
  sanitizeReplyRef,
} from '../services/messageEnvelope';

export const MAX_MESSAGE_CONTENT_LEN = 12000;
const MAX_DATA_IMAGE_LEN = 400_000;
const ALLOWED_TRACK_SOURCES = new Set<Track['source']>([
  'local',
  'youtube',
  'soundcloud',
  'audius',
  'catalog',
]);

function coerceCleanString(raw: unknown, maxLen: number, fallback = ''): string {
  if (typeof raw !== 'string') return fallback;
  return raw.slice(0, maxLen);
}

/**
 * Allows only safe http(s) media URLs (or bounded data:image/ URLs when explicitly allowed).
 * Rejects javascript:, vbscript:, data:text/html, or non-string poison-pill payloads.
 */
export function sanitizeSafeMediaUrl(raw: unknown, allowDataImage = false): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > MAX_DATA_IMAGE_LEN) return null;
  const lower = trimmed.toLowerCase();

  if (lower.startsWith('https://') || lower.startsWith('http://')) {
    return trimmed;
  }

  if (allowDataImage && /^data:image\/(?:png|jpeg|jpg|webp|gif);base64,[a-z0-9+/=\s]+$/i.test(trimmed)) {
    return trimmed;
  }

  return null;
}

export function sanitizeTrackPathOrUrl(raw: unknown, source: Track['source']): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed.startsWith('-') || /[\u0000-\u001f\u007f]/.test(trimmed)) {
    return null;
  }
  if (source === 'soundcloud' || source === 'audius' || source === 'catalog') {
    if (/\s/.test(trimmed) || !/^https:\/\//i.test(trimmed)) {
      return null;
    }
    return trimmed.slice(0, 1024);
  }
  if (source === 'youtube') {
    if (/^https:\/\//i.test(trimmed)) {
      if (/\s/.test(trimmed)) return null;
      try {
        const parsed = new URL(trimmed);
        const host = parsed.hostname.toLowerCase();
        if (
          host === 'youtube.com' ||
          host === 'www.youtube.com' ||
          host === 'm.youtube.com' ||
          host === 'music.youtube.com' ||
          host === 'youtu.be'
        ) {
          return trimmed.slice(0, 1024);
        }
      } catch {
        return null;
      }
      return null;
    }
    return /^(?:yt_)?[A-Za-z0-9_-]{6,32}$/.test(trimmed) ? trimmed : null;
  }
  // Local track path (only safe non-flag printable path)
  return trimmed.slice(0, 1024);
}

/**
 * Strictly validates an untrusted track_embed JSONB object from DB/Realtime.
 * Returns null if required fields are missing or non-primitive (prevents React render crashes).
 */
export function sanitizeTrackEmbed(raw: unknown): Track | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const obj = raw as Record<string, unknown>;
  if (typeof obj.title !== 'string' || !obj.title.trim()) {
    return null;
  }

  const rawSource = typeof obj.source === 'string' ? (obj.source as Track['source']) : 'youtube';
  const source: Track['source'] = ALLOWED_TRACK_SOURCES.has(rawSource) ? rawSource : 'youtube';
  const safePathOrUrl = sanitizeTrackPathOrUrl(obj.path_or_url, source);
  if (!safePathOrUrl) {
    return null;
  }

  const durationSecs =
    typeof obj.duration_secs === 'number' && Number.isFinite(obj.duration_secs) && obj.duration_secs >= 0
      ? Math.min(obj.duration_secs, 86400 * 7)
      : 0;

  return {
    id: coerceCleanString(obj.id, 160, `tr_${Date.now()}`),
    title: obj.title.slice(0, 200),
    artist: typeof obj.artist === 'string' && obj.artist.trim() ? obj.artist.slice(0, 140) : 'Unknown Artist',
    album: coerceCleanString(obj.album, 140, ''),
    duration_secs: durationSecs,
    path_or_url: safePathOrUrl,
    cover_art: sanitizeSafeMediaUrl(obj.cover_art, false),
    source,
    is_downloaded: Boolean(obj.is_downloaded),
  };
}

/**
 * Strictly validates an untrusted file_attachment JSONB payload.
 */
export function sanitizeFileAttachment(raw: unknown): CommunityFileAttachment | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const obj = raw as Record<string, unknown>;
  if (
    typeof obj.name !== 'string' ||
    !obj.name.trim() ||
    typeof obj.mime_type !== 'string' ||
    typeof obj.storage_path !== 'string' ||
    !obj.storage_path.trim()
  ) {
    return null;
  }
  if (
    typeof obj.size !== 'number' ||
    !Number.isFinite(obj.size) ||
    obj.size < 0 ||
    obj.size > MAX_CHAT_FILE_SIZE_LIMIT
  ) {
    return null;
  }

  const safeUrl = sanitizeSafeMediaUrl(obj.url, false);
  const safePublicUrl = sanitizeSafeMediaUrl(obj.public_url, false);
  return {
    name: obj.name.slice(0, 255),
    mime_type: obj.mime_type.slice(0, 128),
    size: obj.size,
    storage_path: obj.storage_path.slice(0, 512),
    ...(safeUrl ? { url: safeUrl } : {}),
    ...(safePublicUrl ? { public_url: safePublicUrl } : {}),
  };
}

/**
 * Sanitizes an untrusted CloudDirectMessageRow from Supabase or Realtime.
 */
export function sanitizeCloudMessageRow(row: any): any {
  if (!row || typeof row !== 'object') {
    return {
      id: `invalid_${Date.now()}`,
      room_id: '',
      sender_id: '',
      receiver_id: '',
      sender_username: 'operative',
      sender_display_name: 'Operative',
      sender_avatar: null,
      content: '',
      track_embed: null,
      image_url: null,
      file_attachment: null,
      created_at: '',
    };
  }

  const rawContent = typeof row.content === 'string' ? row.content.slice(0, MAX_MESSAGE_CONTENT_LEN * 2) : '';
  const safeDbFile = sanitizeFileAttachment(row.file_attachment);
  const decoded = decodeMessageEnvelope(rawContent, safeDbFile);

  return {
    ...row,
    id: coerceCleanString(row.id, 160, `msg_${Date.now()}`),
    room_id: coerceCleanString(row.room_id, 180, ''),
    sender_id: coerceCleanString(row.sender_id, 160, ''),
    receiver_id: coerceCleanString(row.receiver_id, 160, ''),
    sender_username: coerceCleanString(row.sender_username, 80, 'operative') || 'operative',
    sender_display_name:
      coerceCleanString(row.sender_display_name, 100, '') ||
      coerceCleanString(row.sender_username, 80, 'Operative'),
    sender_avatar: sanitizeSafeMediaUrl(row.sender_avatar, true),
    content: decoded.content.slice(0, MAX_MESSAGE_CONTENT_LEN),
    track_embed: sanitizeTrackEmbed(row.track_embed),
    image_url: sanitizeSafeMediaUrl(row.image_url, true),
    file_attachment: sanitizeFileAttachment(decoded.file_attachment),
    reply_to: decoded.reply_to,
    reactions: decoded.reactions,
    album_embed: decoded.album_embed,
    pinned: Boolean(decoded.pinned),
    pinned_by: decoded.pinned_by,
    pinned_at: decoded.pinned_at,
    edited: Boolean(decoded.edit_history && decoded.edit_history.length > 0),
    edit_history: decoded.edit_history,
    created_at: coerceCleanString(row.created_at, 64, ''),
    sent_at: typeof row.sent_at === 'string' ? row.sent_at.slice(0, 64) : undefined,
  };
}

/**
 * Sanitizes an incoming Realtime CommunityMessage broadcast payload before adding to UI state.
 */
export function sanitizeRealtimeCommunityMessage(raw: unknown): CommunityMessage | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const obj = raw as Record<string, unknown>;
  if (typeof obj.id !== 'string' || !obj.id.trim()) {
    return null;
  }

  const rawContent = typeof obj.content === 'string' ? obj.content.slice(0, MAX_MESSAGE_CONTENT_LEN * 2) : '';
  const safeFile = sanitizeFileAttachment(obj.file_attachment);
  const decoded = decodeMessageEnvelope(rawContent, safeFile);

  return {
    ...(obj as unknown as CommunityMessage),
    id: obj.id.slice(0, 160),
    server_id: typeof obj.server_id === 'string' ? obj.server_id.slice(0, 160) : '',
    channel_id: typeof obj.channel_id === 'string' ? obj.channel_id.slice(0, 160) : '',
    user_id: coerceCleanString(obj.user_id, 160, ''),
    username: coerceCleanString(obj.username, 80, 'operative') || 'operative',
    display_name:
      coerceCleanString(obj.display_name, 100, '') ||
      coerceCleanString(obj.username, 80, 'Operative'),
    avatar: sanitizeSafeMediaUrl(obj.avatar, true),
    content: decoded.content.slice(0, MAX_MESSAGE_CONTENT_LEN),
    image_url: sanitizeSafeMediaUrl(obj.image_url, true) || undefined,
    track_embed: sanitizeTrackEmbed(obj.track_embed),
    file_attachment: sanitizeFileAttachment(decoded.file_attachment),
    reply_to: decoded.reply_to || sanitizeReplyRef(obj.reply_to as any),
    reactions: decoded.reactions || sanitizeReactions(obj.reactions as any),
    album_embed: decoded.album_embed,
    pinned: Boolean(decoded.pinned || obj.pinned),
    pinned_by:
      decoded.pinned_by ||
      (Boolean(decoded.pinned || obj.pinned) && typeof obj.pinned_by === 'string'
        ? obj.pinned_by.slice(0, 160)
        : null),
    pinned_at:
      decoded.pinned_at ||
      (Boolean(decoded.pinned || obj.pinned) && typeof obj.pinned_at === 'string'
        ? obj.pinned_at.slice(0, 64)
        : null),
    edited: Boolean(
      (decoded.edit_history && decoded.edit_history.length > 0) ||
        obj.edited
    ),
    edit_history: decoded.edit_history,
    created_at: coerceCleanString(obj.created_at, 64, ''),
  };
}

/**
 * Sanitizes an untrusted CommunityServer record from DB/Realtime to avoid render crashes.
 */
export function sanitizeCloudServer(raw: unknown): any | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const obj = raw as Record<string, unknown>;
  if (typeof obj.id !== 'string' || !obj.id.trim()) {
    return null;
  }
  if (obj.deleted === true) {
    return { id: obj.id.slice(0, 160), deleted: true };
  }
  if (typeof obj.name !== 'string' || !obj.name.trim()) {
    return null;
  }

  const sanitizeIdArray = (arr: unknown): string[] => {
    if (!Array.isArray(arr)) return [];
    return Array.from(
      new Set(
        arr
          .filter((id): id is string => typeof id === 'string' && id.trim().length > 0)
          .map((id) => id.trim().slice(0, 160))
      )
    ).slice(0, 500);
  };

  const rawChannels = Array.isArray(obj.channels) ? obj.channels : [];
  const safeChannels = rawChannels
    .filter((ch): ch is Record<string, unknown> => Boolean(ch && typeof ch === 'object' && !Array.isArray(ch)))
    .filter((ch) => typeof ch.id === 'string' && typeof ch.name === 'string')
    .slice(0, 100)
    .map((ch) => ({
      ...ch,
      id: (ch.id as string).slice(0, 160),
      name: (ch.name as string).slice(0, 80),
      type: ch.type === 'voice' || ch.type === 'stage' ? ch.type : 'text',
    }));

  const rawBots = Array.isArray(obj.bots) ? obj.bots : undefined;
  const safeBots = rawBots
    ? rawBots
        .filter((b): b is Record<string, unknown> => Boolean(b && typeof b === 'object' && !Array.isArray(b)))
        .filter((b) => typeof b.id === 'string' && typeof b.name === 'string')
        .slice(0, 20)
        .map((b) => ({
          ...b,
          id: (b.id as string).slice(0, 120),
          name: (b.name as string).slice(0, 80),
          avatar: sanitizeSafeMediaUrl(b.avatar, true) || undefined,
        }))
    : undefined;

  const rawIcon = typeof obj.icon === 'string' ? obj.icon.slice(0, 400_000) : '🎧';
  const safeIcon =
    rawIcon.startsWith('http://') || rawIcon.startsWith('https://') || rawIcon.startsWith('data:image/')
      ? sanitizeSafeMediaUrl(rawIcon, true) || '🎧'
      : rawIcon.slice(0, 24);

  return {
    ...obj,
    id: obj.id.trim().slice(0, 160),
    name: obj.name.trim().slice(0, 100),
    owner_id: coerceCleanString(obj.owner_id, 160, ''),
    icon: safeIcon,
    banner: sanitizeSafeMediaUrl(obj.banner, true) || undefined,
    member_ids: sanitizeIdArray(obj.member_ids),
    moderator_ids: sanitizeIdArray(obj.moderator_ids),
    kicked_ids: sanitizeIdArray(obj.kicked_ids),
    channels: safeChannels,
    ...(safeBots !== undefined ? { bots: safeBots } : {}),
  };
}
/**
 * Rust-backed cloud-server sanitizer (identical rules to `sanitizeCloudServer`).
 * Falls back to the JS implementation on the web build or on invoke failures.
 */
export async function sanitizeCloudServerNative(raw: unknown): Promise<any | null> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return sanitizeCloudServer(raw);
  try {
    return await invoke<any | null>('sanitize_cloud_server', { raw });
  } catch {
    return sanitizeCloudServer(raw);
  }
}
/**
 * Rust-backed `sanitizeCloudMessageRow` (envelope decode + attachment/embed rules).
 * Async so cloud fetch paths can use it; falls back to the JS implementation.
 */
export async function sanitizeCloudMessageRowNative(row: any): Promise<any> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return sanitizeCloudMessageRow(row);
  try {
    return await invoke<any>('sanitize_cloud_message_row_native', { row });
  } catch {
    return sanitizeCloudMessageRow(row);
  }
}
/**
 * Rust-backed `sanitizeRealtimeCommunityMessage` for realtime broadcast
 * payloads. Async; falls back to the JS version on the web build / failures.
 */
export async function sanitizeRealtimeCommunityMessageNative(
  raw: unknown
): Promise<CommunityMessage | null> {
  const fallback = () => sanitizeRealtimeCommunityMessage(raw);
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return fallback();
  try {
    return await invoke<CommunityMessage | null>('sanitize_realtime_community_message', { raw });
  } catch {
    return fallback();
  }
}
