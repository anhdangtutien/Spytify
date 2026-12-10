import { invoke } from '@tauri-apps/api/core';
import { Track } from '../types';
import {
  DOWNLOAD_SPYTIFY_URL,
  buildDiscordRpcButtons,
  buildListenTogetherUrl,
} from '../utils/listenTogether';

const DISCORD_RPC_ENABLED_KEY = 'spytify_discord_rpc_enabled';
const DISCORD_RPC_CLIENT_ID_KEY = 'spytify_discord_rpc_client_id';
const LEGACY_PLACEHOLDER_CLIENT_ID = '1324567890123456789';
const DEFAULT_SPYTIFY_RPC_IMAGE_URL = 'https://www.spytify.stream/assets/spytify-logo.png';

// Official Spytify Discord Application Client ID (overrideable in Settings)
export const DEFAULT_DISCORD_RPC_CLIENT_ID = '1580652090181685371';

export type DiscordRpcStatusState = 'idle' | 'connected' | 'error' | 'disabled' | 'web';

export interface DiscordRpcStatus {
  state: DiscordRpcStatusState;
  message?: string;
  updatedAt: number;
}

let currentDiscordRpcStatus: DiscordRpcStatus = {
  state: 'idle',
  updatedAt: 0,
};

function publishDiscordRpcStatus(next: DiscordRpcStatus): DiscordRpcStatus {
  currentDiscordRpcStatus = next;
  if (typeof window !== 'undefined') {
    window.dispatchEvent(new CustomEvent('spytify:discord-rpc-status', { detail: next }));
  }
  return next;
}

export function getDiscordRpcStatus(): DiscordRpcStatus {
  return currentDiscordRpcStatus;
}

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
    if (localStorage.getItem(DISCORD_RPC_CLIENT_ID_KEY) !== null) {
      localStorage.removeItem(DISCORD_RPC_CLIENT_ID_KEY);
    }
  } catch {}
  return DEFAULT_DISCORD_RPC_CLIENT_ID;
}

export function setDiscordRpcClientId(_clientId: string): void {
  try {
    localStorage.removeItem(DISCORD_RPC_CLIENT_ID_KEY);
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
  currentTimeSecs = 0,
  options?: { roomId?: string | null; hostName?: string | null }
): Promise<DiscordRpcStatus> {
  const updatedAt = Date.now();
  if (!isDesktopTauriRuntime()) {
    return publishDiscordRpcStatus({ state: 'web', updatedAt });
  }
  if (!isDiscordRpcEnabled()) {
    await clearDiscordRpcPresence();
    return publishDiscordRpcStatus({ state: 'disabled', updatedAt });
  }
  if (!track) {
    await clearDiscordRpcPresence();
    return publishDiscordRpcStatus({ state: 'idle', updatedAt });
  }

  const elapsedSecs = Math.max(0, Math.floor(currentTimeSecs || 0));
  const remaining =
    track.duration_secs && track.duration_secs > 0
      ? Math.max(0, Math.round(track.duration_secs - currentTimeSecs))
      : null;

  const rawCover = (track.cover_art || '').trim();
  const largeImage =
    rawCover &&
    /^https?:\/\//i.test(rawCover) &&
    !/^https?:\/\/(127\.0\.0\.1|localhost)(:|\/|$)/i.test(rawCover)
      ? rawCover
      : DEFAULT_SPYTIFY_RPC_IMAGE_URL;

  const listenUrl = buildListenTogetherUrl({
    roomId: options?.roomId,
    hostName: options?.hostName,
    track,
    currentTimeSecs,
    isPlaying,
  });
  const buttons = buildDiscordRpcButtons(listenUrl);

  try {
    await invoke('discord_rpc_update', {
      clientId: getDiscordRpcClientId(),
      details: track.title || 'Spytify',
      state: track.artist ? `by ${track.artist}` : 'Spytify Music',
      largeText: track.album || 'Spytify v1.4.2',
      largeImage,
      isPlaying,
      elapsedSecs,
      remainingSecs: remaining,
      buttons,
    });
    return publishDiscordRpcStatus({ state: 'connected', updatedAt: Date.now() });
  } catch (err) {
    return publishDiscordRpcStatus({
      state: 'error',
      message: String(err || 'Discord IPC failed'),
      updatedAt: Date.now(),
    });
  }
}

export async function testDiscordRpcConnection(): Promise<DiscordRpcStatus> {
  const updatedAt = Date.now();
  if (!isDesktopTauriRuntime()) {
    return publishDiscordRpcStatus({ state: 'web', updatedAt });
  }
  try {
    await invoke('discord_rpc_update', {
      clientId: getDiscordRpcClientId(),
      details: 'Spytify Music',
      state: 'Ready to listen',
      largeText: 'Spytify v1.4.2',
      largeImage: DEFAULT_SPYTIFY_RPC_IMAGE_URL,
      isPlaying: false,
      elapsedSecs: 0,
      remainingSecs: null,
      buttons: [{ label: 'Tải Spytify', url: DOWNLOAD_SPYTIFY_URL }],
    });
    return publishDiscordRpcStatus({ state: 'connected', updatedAt: Date.now() });
  } catch (err) {
    return publishDiscordRpcStatus({
      state: 'error',
      message: String(err || 'Discord IPC failed'),
      updatedAt: Date.now(),
    });
  }
}
