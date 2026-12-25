import { invoke } from '@tauri-apps/api/core';
import {
  CommunityFileAttachment,
  MessageEditHistoryEntry,
  MessageReplyRef,
  SharedAlbumEmbed,
  Track,
} from '../types';

export const FILE_ATTACHMENT_CONTENT_PREFIX = '\u001fspytify-file-v1:';
export const MESSAGE_ENVELOPE_V2_PREFIX = '\u001fspytify-msg-v2:';

export const MAX_CHAT_FILE_SIZE_LIMIT = 10 * 1024 * 1024;
export const MAX_SHARED_ALBUM_TRACKS = 50;
export const MAX_REACTION_EMOJIS = 12;
export const MAX_REACTORS_PER_EMOJI = 200;
export const MAX_EDIT_HISTORY_ENTRIES = 20;

export interface MessageEnvelopePayload {
  content: string;
  file_attachment?: CommunityFileAttachment | null;
  reply_to?: MessageReplyRef | null;
  reactions?: Record<string, string[]> | null;
  album_embed?: SharedAlbumEmbed | null;
  pinned?: boolean | null;
  pinned_by?: string | null;
  pinned_at?: string | null;
  edit_history?: MessageEditHistoryEntry[] | null;
}

export function sanitizeEditHistory(raw?: unknown): MessageEditHistoryEntry[] | undefined {
  if (!Array.isArray(raw) || raw.length === 0) return undefined;
  const cleaned: MessageEditHistoryEntry[] = [];
  for (const item of raw) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) continue;
    const entry = item as Record<string, unknown>;
    if (typeof entry.content !== 'string' || typeof entry.edited_at !== 'string') continue;
    const editedAt = entry.edited_at.trim().slice(0, 64);
    if (!editedAt) continue;
    cleaned.push({
      content: entry.content.slice(0, 2000),
      edited_at: editedAt,
    });
  }
  if (cleaned.length === 0) return undefined;
  return cleaned.slice(-MAX_EDIT_HISTORY_ENTRIES);
}

export function sanitizeReactions(
  raw?: Record<string, string[]> | null
): Record<string, string[]> | undefined {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return undefined;
  const result: Record<string, string[]> = {};
  let emojiCount = 0;
  for (const [emoji, users] of Object.entries(raw)) {
    if (emojiCount >= MAX_REACTION_EMOJIS) break;
    if (typeof emoji !== 'string' || !emoji.trim() || emoji.length > 16) continue;
    if (!Array.isArray(users) || users.length === 0) continue;
    const deduped = Array.from(
      new Set(users.filter((u): u is string => typeof u === 'string' && u.trim().length > 0))
    ).slice(0, MAX_REACTORS_PER_EMOJI);
    if (deduped.length > 0) {
      result[emoji] = deduped;
      emojiCount += 1;
    }
  }
  return Object.keys(result).length > 0 ? result : undefined;
}

export function sanitizeReplyRef(raw?: MessageReplyRef | null): MessageReplyRef | undefined {
  if (!raw || typeof raw !== 'object' || typeof raw.id !== 'string' || !raw.id) return undefined;
  return {
    id: raw.id.slice(0, 128),
    display_name: typeof raw.display_name === 'string' ? raw.display_name.slice(0, 80) : 'User',
    ...(typeof raw.username === 'string' && raw.username ? { username: raw.username.slice(0, 64) } : {}),
    content_preview: typeof raw.content_preview === 'string' ? raw.content_preview.slice(0, 160) : '',
    ...(raw.has_image ? { has_image: true } : {}),
    ...(raw.has_file ? { has_file: true } : {}),
    ...(raw.has_album ? { has_album: true } : {}),
  };
}

function isSafeSharedTrackPathOrUrl(rawPath: unknown, source: Track['source']): string | null {
  if (typeof rawPath !== 'string') return null;
  const trimmed = rawPath.trim();
  if (!trimmed || trimmed.startsWith('-') || /[\u0000-\u001f\u007f]/.test(trimmed)) {
    return null;
  }
  if (source === 'soundcloud' || source === 'audius') {
    if (/\s/.test(trimmed) || !/^https:\/\//i.test(trimmed)) return null;
    return trimmed.slice(0, 1024);
  }
  if (source === 'youtube') {
    if (/^https:\/\//i.test(trimmed)) {
      return /\s/.test(trimmed) ? null : trimmed.slice(0, 1024);
    }
    return /^(?:yt_)?[A-Za-z0-9_-]{6,32}$/.test(trimmed) ? trimmed : null;
  }
  return trimmed.slice(0, 1024);
}

function sanitizeSharedAlbum(raw?: SharedAlbumEmbed | null): SharedAlbumEmbed | undefined {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw) || typeof raw.name !== 'string' || !Array.isArray(raw.tracks)) {
    return undefined;
  }
  const safeTracks: Track[] = raw.tracks
    .filter((t): t is Track => Boolean(t && typeof t === 'object' && !Array.isArray(t)))
    .slice(0, MAX_SHARED_ALBUM_TRACKS)
    .flatMap(t => {
      const source: Track['source'] =
        t.source === 'local' || t.source === 'soundcloud' || t.source === 'audius' ? t.source : 'youtube';
      const safePath = isSafeSharedTrackPathOrUrl(t.path_or_url, source);
      if (!safePath) return [];
      return [
        {
          id: typeof t.id === 'string' ? t.id.slice(0, 160) : '',
          title: typeof t.title === 'string' && t.title.trim() ? t.title.slice(0, 160) : 'Unknown Track',
          artist: typeof t.artist === 'string' && t.artist.trim() ? t.artist.slice(0, 120) : 'Unknown Artist',
          album: typeof t.album === 'string' ? t.album.slice(0, 120) : '',
          duration_secs: typeof t.duration_secs === 'number' && Number.isFinite(t.duration_secs) ? t.duration_secs : 0,
          path_or_url: safePath,
          source,
          cover_art:
            typeof t.cover_art === 'string' && !t.cover_art.startsWith('data:')
              ? t.cover_art.slice(0, 512)
              : null,
        },
      ];
    });

  const safeCover =
    typeof raw.cover_image === 'string' &&
    (!raw.cover_image.startsWith('data:') || raw.cover_image.length <= 120_000)
      ? raw.cover_image
      : null;

  return {
    id: String(raw.id || `alb_${Date.now()}`).slice(0, 120),
    name: raw.name.slice(0, 100),
    ...(typeof raw.description === 'string' && raw.description
      ? { description: raw.description.slice(0, 200) }
      : {}),
    ...(safeCover ? { cover_image: safeCover } : {}),
    ...(typeof raw.creator_name === 'string' && raw.creator_name
      ? { creator_name: raw.creator_name.slice(0, 80) }
      : {}),
    tracks: safeTracks,
  };
}

function isValidFileAttachment(att: unknown): att is CommunityFileAttachment {
  if (!att || typeof att !== 'object') return false;
  const a = att as CommunityFileAttachment;
  return (
    typeof a.name === 'string' &&
    typeof a.mime_type === 'string' &&
    typeof a.storage_path === 'string' &&
    typeof a.size === 'number' &&
    a.size >= 0 &&
    a.size <= MAX_CHAT_FILE_SIZE_LIMIT
  );
}

export function encodeMessageEnvelope(input: MessageEnvelopePayload): string {
  const safeContent = typeof input.content === 'string' ? input.content : '';
  const safeFile = isValidFileAttachment(input.file_attachment) ? input.file_attachment : undefined;
  const safeReply = sanitizeReplyRef(input.reply_to);
  const safeReactions = sanitizeReactions(input.reactions);
  const safeAlbum = sanitizeSharedAlbum(input.album_embed);
  const safePinned = Boolean(input.pinned);
  const safePinnedBy =
    safePinned && typeof input.pinned_by === 'string' && input.pinned_by.trim()
      ? input.pinned_by.trim().slice(0, 160)
      : undefined;
  const safePinnedAt =
    safePinned && typeof input.pinned_at === 'string' && input.pinned_at.trim()
      ? input.pinned_at.trim().slice(0, 64)
      : undefined;
  const safeEditHistory = sanitizeEditHistory(input.edit_history);

  if (!safeFile && !safeReply && !safeReactions && !safeAlbum && !safePinned && !safeEditHistory) {
    return safeContent;
  }

  // Backward-compatible v1 format when only a file attachment is present
  if (safeFile && !safeReply && !safeReactions && !safeAlbum && !safePinned && !safeEditHistory) {
    return `${FILE_ATTACHMENT_CONTENT_PREFIX}${JSON.stringify({
      content: safeContent,
      file_attachment: safeFile,
    })}`;
  }

  const envelope: Record<string, unknown> = {
    content: safeContent,
  };
  if (safeFile) envelope.file_attachment = safeFile;
  if (safeReply) envelope.reply_to = safeReply;
  if (safeReactions) envelope.reactions = safeReactions;
  if (safeAlbum) envelope.album_embed = safeAlbum;
  if (safePinned) {
    envelope.pinned = true;
    if (safePinnedBy) envelope.pinned_by = safePinnedBy;
    if (safePinnedAt) envelope.pinned_at = safePinnedAt;
  }
  if (safeEditHistory) {
    envelope.edit_history = safeEditHistory;
  }

  return `${MESSAGE_ENVELOPE_V2_PREFIX}${JSON.stringify(envelope)}`;
}

export function decodeMessageEnvelope(
  rawContent: string,
  existingFile?: CommunityFileAttachment | null
): {
  content: string;
  file_attachment: CommunityFileAttachment | null;
  reply_to: MessageReplyRef | null;
  reactions: Record<string, string[]> | undefined;
  album_embed: SharedAlbumEmbed | null;
  pinned: boolean;
  pinned_by: string | null;
  pinned_at: string | null;
  edit_history: MessageEditHistoryEntry[] | undefined;
} {
  const text = typeof rawContent === 'string' ? rawContent : '';
  const safeExistingFile = isValidFileAttachment(existingFile) ? existingFile : null;

  if (text.startsWith(MESSAGE_ENVELOPE_V2_PREFIX)) {
    try {
      const payload = JSON.parse(text.slice(MESSAGE_ENVELOPE_V2_PREFIX.length));
      if (payload && typeof payload.content === 'string') {
        const pinned = Boolean(payload.pinned);
        return {
          content: payload.content,
          file_attachment: isValidFileAttachment(payload.file_attachment)
            ? payload.file_attachment
            : safeExistingFile,
          reply_to: sanitizeReplyRef(payload.reply_to) || null,
          reactions: sanitizeReactions(payload.reactions),
          album_embed: sanitizeSharedAlbum(payload.album_embed) || null,
          pinned,
          pinned_by: pinned && typeof payload.pinned_by === 'string' ? payload.pinned_by.slice(0, 160) : null,
          pinned_at: pinned && typeof payload.pinned_at === 'string' ? payload.pinned_at.slice(0, 64) : null,
          edit_history: sanitizeEditHistory(payload.edit_history),
        };
      }
    } catch {
      return {
        content: text,
        file_attachment: safeExistingFile,
        reply_to: null,
        reactions: undefined,
        album_embed: null,
        pinned: false,
        pinned_by: null,
        pinned_at: null,
        edit_history: undefined,
      };
    }
  }

  if (text.startsWith(FILE_ATTACHMENT_CONTENT_PREFIX)) {
    try {
      const payload = JSON.parse(text.slice(FILE_ATTACHMENT_CONTENT_PREFIX.length));
      if (payload && typeof payload.content === 'string' && isValidFileAttachment(payload.file_attachment)) {
        return {
          content: payload.content,
          file_attachment: payload.file_attachment,
          reply_to: null,
          reactions: undefined,
          album_embed: null,
          pinned: false,
          pinned_by: null,
          pinned_at: null,
          edit_history: undefined,
        };
      }
    } catch {}
  }

  return {
    content: text,
    file_attachment: safeExistingFile,
    reply_to: null,
    reactions: undefined,
    album_embed: null,
    pinned: false,
    pinned_by: null,
    pinned_at: null,
    edit_history: undefined,
  };
}

export function toggleReactionMap(
  current: Record<string, string[]> | undefined,
  emoji: string,
  userId: string
): Record<string, string[]> {
  if (!emoji || !userId) return current ? { ...current } : {};
  const next: Record<string, string[]> = {};
  if (current) {
    for (const [k, v] of Object.entries(current)) {
      if (Array.isArray(v) && v.length > 0) {
        next[k] = [...v];
      }
    }
  }
  const existingUsers = next[emoji] || [];
  if (existingUsers.includes(userId)) {
    const filtered = existingUsers.filter(id => id !== userId);
    if (filtered.length > 0) {
      next[emoji] = filtered;
    } else {
      delete next[emoji];
    }
  } else {
    next[emoji] = [...existingUsers, userId].slice(0, MAX_REACTORS_PER_EMOJI);
  }
  return next;
}
/**
 * Rust-backed envelope decoding (identical to `decodeMessageEnvelope`).
 * Async so callers on async paths (cloud fetch / realtime) can use the native
 * implementation; everything else keeps the sync JS version.
 */
export async function decodeMessageEnvelopeNative(
  rawContent: string,
  existingFile?: CommunityFileAttachment | null
): Promise<ReturnType<typeof decodeMessageEnvelope>> {
  const fallback = () => decodeMessageEnvelope(rawContent, existingFile);
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return fallback();
  try {
    return await invoke<ReturnType<typeof decodeMessageEnvelope>>('decode_message_envelope', {
      rawContent,
      existingFile: existingFile ?? null,
    });
  } catch {
    return fallback();
  }
}
