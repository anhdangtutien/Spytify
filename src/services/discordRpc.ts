import { invoke } from '@tauri-apps/api/core';
import { Track } from '../types';

const DISCORD_RPC_ENABLED_KEY = 'spytify_discord_rpc_enabled';
const DISCORD_RPC_CLIENT_ID_KEY = 'spytify_discord_rpc_client_id';

// Standard Discord Application Client ID for Spytify RPC (overrideable in Settings)
export const DEFAULT_DISCORD_RPC_CLIENT_ID = '1324567890123456789';

function isDesktopTauriRuntime(): boolean {
  return (
    typeof window !== 'undefined' &&
    ('__TAURI__' in window || '__TAURI_INTERNALS__' in window) &&
    !Boolean((window as any).__TAURI_WEB_SHIM__)
  );
}

export function isDiscordRpcEnabled(): boolean {
  try {
    return localStorage.getItem(DISCORD_RPC_ENABLED_KEY) === 'true';
  } catch {
    return false;
  }
}

export function setDiscordRpcEnabled(enabled: boolean): void {
  try {
    localStorage.setItem(DISCORD_RPC_ENABLED_KEY, enabled ? 'true' : 'false');
  } catch {}
}

export function getDiscordRpcClientId(): string {
  try {
    const saved = localStorage.getItem(DISCORD_RPC_CLIENT_ID_KEY)?.trim();
    if (saved && /^\d{15,22}$/.test(saved)) return saved;
  } catch {}
  return DEFAULT_DISCORD_RPC_CLIENT_ID;
}

export function setDiscordRpcClientId(clientId: string): void {
  try {
    const clean = clientId.trim();
    if (!clean) {
      localStorage.removeItem(DISCORD_RPC_CLIENT_ID_KEY);
    } else {
      localStorage.setItem(DISCORD_RPC_CLIENT_ID_KEY, clean);
    }
  } catch {}
}

export async function clearDiscordRpcPresence(): Promise<void> {
  if (!isDesktopTauriRuntime()) return;
  try {
    await invoke('discord_rpc_clear');
  } catch {}
}

export async function syncDiscordRpcPresence(
  track: Track | null,
  isPlaying: boolean,
  currentTimeSecs = 0
): Promise<void> {
  if (!isDesktopTauriRuntime()) return;
  if (!isDiscordRpcEnabled() || !track) {
    await clearDiscordRpcPresence();
    return;
  }

  const remaining =
    track.duration_secs && track.duration_secs > 0
      ? Math.max(0, Math.round(track.duration_secs - currentTimeSecs))
      : null;

  try {
    await invoke('discord_rpc_update', {
      clientId: getDiscordRpcClientId(),
      details: track.title || 'Spytify',
      state: track.artist ? `by ${track.artist}` : 'Spytify Music',
      largeText: track.album || 'Spytify v1.3.10',
      isPlaying,
      remainingSecs: remaining,
    });
  } catch {}
}
