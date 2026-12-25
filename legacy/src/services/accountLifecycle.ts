import { invoke } from '@tauri-apps/api/core';
import { User } from '../types';
import { getSupabaseClient, isSupabaseConfigured } from './supabase';
import { forgetQuickLoginPassword, removeQuickLoginProfile } from './quickLoginVault';

export const ACCOUNT_STATUS_ROOM_ID = '__spytify_account_status__';
export const SAVED_ACCOUNTS_KEY = 'spytify_saved_accounts';

export function getAccountStatusRowId(userId: string): string {
  return `acct_status_${userId}`;
}

export function getLocalPausedKey(userId: string): string {
  return `spytify_account_paused_${userId}`;
}

/**
 * Strips any stored quick-login password for `userId` so pausing an account requires re-authentication next time.
 */
export function stripSavedPasswordForUser(savedRaw: string | null, userId: string): string {
  if (!savedRaw) return '[]';
  try {
    const parsed = JSON.parse(savedRaw);
    if (!Array.isArray(parsed)) return '[]';
    const next = parsed.map((entry: any) => {
      if (entry && entry.id === userId) {
        const { savedPassword: _removed, ...rest } = entry;
        return rest;
      }
      return entry;
    });
    return JSON.stringify(next);
  } catch {
    return '[]';
  }
}

/**
 * Removes an account entry completely from `spytify_saved_accounts`.
 */
export function removeSavedAccountEntry(savedRaw: string | null, userId: string): string {
  if (!savedRaw) return '[]';
  try {
    const parsed = JSON.parse(savedRaw);
    if (!Array.isArray(parsed)) return '[]';
    return JSON.stringify(parsed.filter((entry: any) => entry && entry.id !== userId));
  } catch {
    return '[]';
  }
}

/**
 * Case-insensitively matches delete confirmation against the account's username (ignoring leading `@`).
 */
export function matchesDeleteConfirmation(input: string, username: string): boolean {
  const cleanUser = (username || '').trim().replace(/^@+/, '').toLowerCase();
  if (!cleanUser) return false;
  const cleanInput = (input || '').trim().replace(/^@+/, '').toLowerCase();
  return cleanInput === cleanUser;
}

/**
 * Clears per-user localStorage state after permanent account deletion.
 */
export function clearLocalAccountStorage(userId: string, username?: string): void {
  if (typeof localStorage === 'undefined' || !userId) return;
  void removeQuickLoginProfile(userId);
  try {
    const nextSaved = removeSavedAccountEntry(localStorage.getItem(SAVED_ACCOUNTS_KEY), userId);
    localStorage.setItem(SAVED_ACCOUNTS_KEY, nextSaved);
  } catch {}

  const keysToRemove = [
    'spytify_active_user_id',
    'soundify_active_user_id',
    `spytify_albums_${userId}`,
    `spytify_deleted_album_ids_${userId}`,
    `spytify_synced_album_ids_${userId}`,
    `spytify_user_avatar_${userId}`,
    `spytify_user_banner_${userId}`,
    `spytify_user_banner_color_${userId}`,
    `spytify_user_bio_${userId}`,
    `spytify_user_thought_${userId}`,
    `spytify_user_display_name_${userId}`,
    `spytify_user_accent_${userId}`,
    `spytify_terms_accepted_${userId}`,
    `spytify_official_community_opted_out_${userId}`,
    getLocalPausedKey(userId),
  ];

  const cleanUsername = (username || '').trim().toLowerCase();
  if (cleanUsername) {
    keysToRemove.push(`spytify_user_avatar_${cleanUsername}`);
  }

  for (const key of keysToRemove) {
    try {
      localStorage.removeItem(key);
    } catch {}
  }
}

/**
 * Checks whether an account currently has a paused flag in Supabase (or local fallback).
 */
export async function cloudGetAccountPauseStatus(
  userId: string
): Promise<{ paused: boolean; pausedAt: string | null }> {
  let localPausedAt: string | null = null;
  try {
    if (typeof localStorage !== 'undefined') {
      localPausedAt = localStorage.getItem(getLocalPausedKey(userId));
    }
  } catch {}

  const client = getSupabaseClient();
  if (!client || !userId) {
    return { paused: Boolean(localPausedAt), pausedAt: localPausedAt };
  }

  try {
    const { data, error } = await client
      .from('spytify_direct_messages')
      .select('content, sent_at')
      .eq('id', getAccountStatusRowId(userId))
      .maybeSingle();

    if (!error && data) {
      let parsedAt: string | null = data.sent_at || null;
      try {
        const parsed = JSON.parse(data.content || '{}');
        if (parsed.status === 'paused') {
          parsedAt = parsed.pausedAt || parsedAt;
          return { paused: true, pausedAt: parsedAt };
        }
      } catch {}
      return { paused: true, pausedAt: parsedAt };
    }
    if (!error && !data) {
      return { paused: false, pausedAt: null };
    }
  } catch {}

  return { paused: Boolean(localPausedAt), pausedAt: localPausedAt };
}

/**
 * Marks or clears the account paused state in Supabase Cloud & localStorage.
 */
export async function cloudSetAccountPaused(
  user: Pick<User, 'id' | 'username' | 'display_name'>,
  paused: boolean
): Promise<void> {
  const pausedKey = getLocalPausedKey(user.id);
  const pausedAt = new Date().toISOString();

  try {
    if (typeof localStorage !== 'undefined') {
      if (paused) localStorage.setItem(pausedKey, pausedAt);
      else localStorage.removeItem(pausedKey);
    }
  } catch {}

  const client = getSupabaseClient();
  if (!client || !user.id) return;

  if (paused) {
    const { error } = await client.from('spytify_direct_messages').upsert(
      {
        id: getAccountStatusRowId(user.id),
        room_id: ACCOUNT_STATUS_ROOM_ID,
        sender_id: user.id,
        receiver_id: user.id,
        sender_username: user.username,
        sender_display_name: user.display_name || user.username,
        content: JSON.stringify({ status: 'paused', pausedAt }),
        sent_at: pausedAt,
      },
      { onConflict: 'id' }
    );
    if (error) {
      throw new Error(error.message || 'Không thể tạm dừng tài khoản trên máy chủ.');
    }
  } else {
    await client.from('spytify_direct_messages').delete().eq('id', getAccountStatusRowId(user.id));
  }
}

/**
 * Pauses the account while preserving cloud/local library data and requiring re-login on next access.
 */
export async function pauseAccountLifecycle(user: User): Promise<void> {
  await cloudSetAccountPaused(user, true);
  try {
    if (typeof localStorage !== 'undefined') {
      const nextSaved = stripSavedPasswordForUser(localStorage.getItem(SAVED_ACCOUNTS_KEY), user.id);
      localStorage.setItem(SAVED_ACCOUNTS_KEY, nextSaved);
    }
  } catch {}
  await forgetQuickLoginPassword(user.id);
}

/**
 * Permanently deletes user data from Supabase Cloud, SQLite / Web Shim, and localStorage.
 */
export async function deleteAccountLifecycle(user: User): Promise<void> {
  const client = getSupabaseClient();
  if (client && isSupabaseConfigured() && user.id) {
    // Best-effort cleanup across user-owned tables before deleting the primary profile record
    await Promise.allSettled([
      client.from('spytify_albums').delete().eq('user_id', user.id),
      client.from('spytify_favorites').delete().eq('user_id', user.id),
      client.from('spytify_history').delete().eq('user_id', user.id),
      client.from('spytify_direct_messages').delete().eq('id', getAccountStatusRowId(user.id)),
      client.from('spytify_community_servers').update({ deleted: true }).eq('owner_id', user.id),
    ]);

    const { error: profileErr } = await client.from('spytify_profiles').delete().eq('id', user.id);
    if (profileErr) {
      throw new Error(profileErr.message || 'Không thể xóa hồ sơ trên Supabase Cloud.');
    }
  }

  await invoke('auth_delete_user', { userId: user.id });
  clearLocalAccountStorage(user.id, user.username);
  await client?.auth.signOut().catch(() => {});
}
