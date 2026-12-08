import { getSupabaseClient } from './supabase';
import { Track, UserAlbum } from '../types';

export interface ConnectPlaybackState {
  currentTrack: Track | null;
  isPlaying: boolean;
  currentTime: number;
  duration: number;
  volume: number;
  repeatMode?: 'off' | 'all' | 'one';
  isShuffle?: boolean;
  queue?: Track[];
  activeDeviceId?: string;
  activeDeviceName?: string;
  lanStreamBaseUrl?: string | null;
  timestamp: number;
}

export type ConnectCommand =
  | { type: 'PLAY' }
  | { type: 'PAUSE' }
  | { type: 'TOGGLE_PLAY' }
  | { type: 'NEXT' }
  | { type: 'PREV' }
  | { type: 'SEEK'; time: number }
  | { type: 'SET_VOLUME'; volume: number }
  | { type: 'PLAY_TRACK'; track: Track; queue?: Track[]; contextTitle?: string }
  | { type: 'ADD_TO_QUEUE'; track: Track }
  | { type: 'REORDER_QUEUE'; fromIndex: number; toIndex: number }
  | { type: 'REMOVE_FROM_QUEUE'; trackId: string }
  | { type: 'PLAY_QUEUE_INDEX'; index: number }
  | { type: 'TRANSFER_PLAYBACK'; target: 'desktop' | 'mobile'; currentTime?: number }
  | { type: 'SYNC_ALBUMS'; albums: UserAlbum[]; deletedAlbumId?: string }
  | { type: 'REQUEST_STATE' };

export type StateCallback = (state: ConnectPlaybackState) => void;
export type CommandCallback = (cmd: ConnectCommand) => void;
export type StatusCallback = (active: boolean) => void;

class SpytifyConnectService {
  private realtimeChannel: any = null;
  private hubChannel: any = null;
  private activeUserId: string | null = null;
  private discoveredHostId: string | null = null;
  private discoveredHostName: string = 'Spytify Desktop';

  private isHostRunning = false;
  private isClientConnected = false;
  private isHostOnline = false;
  private clientChannelSubscribed = false;
  private hostChannelSubscribed = false;
  private lastHostBroadcastAt = 0;
  private lastClientActivityAt = 0;

  private hostCommandHandler: CommandCallback | null = null;
  private pendingClientCommands: ConnectCommand[] = [];
  private retryStateTimers: ReturnType<typeof setTimeout>[] = [];
  private clientId = 'web_' + Math.random().toString(36).slice(2, 10);
  private connectPromise: Promise<boolean> | null = null;

  private onStateCallbacks: Set<StateCallback> = new Set();
  private onCommandCallbacks: Set<CommandCallback> = new Set();
  private onHostStatusCallbacks: Set<StatusCallback> = new Set();
  private onClientStatusCallbacks: Set<StatusCallback> = new Set();

  private lastState: ConnectPlaybackState | null = null;
  private lastBroadcastTime = 0;

  private clearRetryTimers(): void {
    while (this.retryStateTimers.length > 0) {
      const t = this.retryStateTimers.pop();
      if (t) clearTimeout(t);
    }
  }

  private syncHostFromPresence(channel: any, userId: string): boolean {
    if (!channel) return false;
    try {
      const state = channel.presenceState?.() || {};
      let hasHost = false;
      let foundName = 'Spytify Desktop';
      for (const presences of Object.values(state)) {
        if (Array.isArray(presences)) {
          const h = presences.find(
            (p: any) =>
              p &&
              p.role === 'host' &&
              (p.userId === userId || p.hostId === userId || !p.userId)
          ) as any;
          if (h) {
            hasHost = true;
            if (h.name) foundName = h.name;
            break;
          }
        }
      }
      if (hasHost) {
        this.isHostOnline = true;
        this.discoveredHostId = userId;
        this.discoveredHostName = foundName;
        this.notifyHostStatus(true);
      } else if (Date.now() - this.lastHostBroadcastAt > 10000) {
        this.isHostOnline = false;
        this.notifyHostStatus(false);
      }
      return hasHost;
    } catch {
      return false;
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  // DESKTOP HOST METHODS (Direction 1 & 3: Master Broadcaster & Sync Engine)
  // ──────────────────────────────────────────────────────────────────────────

  /**
   * Starts the Desktop Host on Supabase Realtime channel.
   * Enables instant remote control from iPhone with sub-50ms latency.
   */
  public async startHost(
    userId: string,
    onCommand?: CommandCallback,
    hostDeviceName = 'Spytify Desktop'
  ): Promise<boolean> {
    if (onCommand) {
      this.hostCommandHandler = onCommand;
    }
    if (this.isHostRunning && this.activeUserId === userId && this.realtimeChannel && this.hostChannelSubscribed) {
      return true;
    }

    await this.stopHost();
    this.activeUserId = userId;
    this.discoveredHostName = hostDeviceName;

    const client = getSupabaseClient();
    if (!client) {
      console.warn('[Spytify Connect] Supabase client is not available');
      return false;
    }

    try {
      const channelName = `spytify_remote_${userId}`;
      const existingRemote = client.getChannels().find((c: any) => c.topic === `realtime:${channelName}`);
      if (existingRemote) {
        try { client.removeChannel(existingRemote); } catch {}
      }

      const ch = client.channel(channelName, {
        config: { broadcast: { self: false }, presence: { key: `desktop_${userId}` } },
      });
      this.realtimeChannel = ch;
      this.hostChannelSubscribed = false;

      ch
        .on('broadcast', { event: 'remote_cmd' }, ({ payload }: { payload: ConnectCommand }) => {
          if (!payload) return;
          this.lastClientActivityAt = Date.now();
          console.log(`[Spytify Connect] Host (${userId}) received command:`, payload);
          if (payload.type === 'REQUEST_STATE') {
            ch.send({
              type: 'broadcast',
              event: 'host_online',
              payload: { hostId: userId, name: hostDeviceName, timestamp: Date.now() },
            }).catch(() => {});
            if (this.hostCommandHandler) {
              this.hostCommandHandler(payload);
            } else if (this.lastState) {
              this.broadcastPlaybackState(this.lastState, true);
            }
            this.onCommandCallbacks.forEach(cb => cb(payload));
            return;
          }
          this.hostCommandHandler?.(payload);
          this.onCommandCallbacks.forEach(cb => cb(payload));
        })
        .on('presence', { event: 'join' }, ({ newPresences }: { newPresences?: any[] }) => {
          const hasClient = Array.isArray(newPresences) && newPresences.some((p: any) => p?.role === 'client');
          if (!hasClient || !this.hostChannelSubscribed) return;
          this.lastClientActivityAt = Date.now();
          ch.send({
            type: 'broadcast',
            event: 'host_online',
            payload: { hostId: userId, name: hostDeviceName, timestamp: Date.now() },
          }).catch(() => {});
          if (this.hostCommandHandler) {
            this.hostCommandHandler({ type: 'REQUEST_STATE' });
          } else if (this.lastState) {
            this.broadcastPlaybackState(this.lastState, true);
          }
        });

      const subscribed = await new Promise<boolean>((resolve) => {
        let settled = false;
        const finish = (ok: boolean) => {
          if (settled) return;
          settled = true;
          clearTimeout(timeoutId);
          resolve(ok);
        };
        const timeoutId = setTimeout(() => finish(false), 6000);

        ch.subscribe(async (status: string) => {
          if (status === 'SUBSCRIBED') {
            this.hostChannelSubscribed = true;
            try {
              await ch.track({
                role: 'host',
                userId,
                name: hostDeviceName,
                onlineAt: Date.now(),
              });
            } catch {}
            ch.send({
              type: 'broadcast',
              event: 'host_online',
              payload: { hostId: userId, name: hostDeviceName, timestamp: Date.now() },
            }).catch(() => {});
            if (this.lastState) {
              this.broadcastPlaybackState(this.lastState, true);
            }
            finish(true);
          } else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') {
            this.hostChannelSubscribed = false;
            finish(false);
          }
        });
      });

      this.isHostRunning = true;
      this.notifyHostStatus(true);
      return subscribed || Boolean(this.realtimeChannel);
    } catch (err) {
      console.error('[Spytify Connect] Failed to start Host:', err);
      await this.stopHost();
      return false;
    }
  }

  public async stopHost(): Promise<void> {
    this.isHostRunning = false;
    this.hostChannelSubscribed = false;
    this.notifyHostStatus(false);

    const client = getSupabaseClient();
    if (client) {
      if (this.realtimeChannel) {
        try { client.removeChannel(this.realtimeChannel); } catch {}
        this.realtimeChannel = null;
      }
      if (this.hubChannel) {
        try { client.removeChannel(this.hubChannel); } catch {}
        this.hubChannel = null;
      }
    }
  }

  /**
   * Broadcasts the current playback state from Desktop to Mobile clients of this account.
   * Throttles regular time ticks to reduce network traffic, but sends state changes immediately.
   */
  public broadcastPlaybackState(state: ConnectPlaybackState, force = false): void {
    this.lastState = state;
    if (!this.isHostRunning || !this.hostChannelSubscribed || !this.realtimeChannel) return;

    const now = Date.now();
    if (!force) {
      // Skip continuous timer ticks when no Remote client was recently active (saves Supabase Realtime egress)
      if (this.lastClientActivityAt === 0 || now - this.lastClientActivityAt > 120_000) {
        return;
      }
      if (now - this.lastBroadcastTime < 5000) {
        return;
      }
    }
    this.lastBroadcastTime = now;

    this.realtimeChannel.send({
      type: 'broadcast',
      event: 'state_update',
      payload: state,
    }).catch(() => {});
  }

  // ──────────────────────────────────────────────────────────────────────────
  // MOBILE / IPHONE CLIENT METHODS (Remote Control & Playback Handover)
  // ──────────────────────────────────────────────────────────────────────────

  /**
   * Connects as Mobile Client:
   * Unified channel for host presence monitoring, state sync, and remote commands.
   */
  public async connectAsClient(
    userId: string,
    onState?: StateCallback,
    forceReconnect = false
  ): Promise<boolean> {
    if (onState) {
      this.onStateCallbacks.add(onState);
      if (this.lastState && this.activeUserId === userId) {
        try { onState(this.lastState); } catch {}
      }
    }

    const client = getSupabaseClient();
    if (!client) {
      console.warn('[Spytify Connect] Supabase client is not available');
      return false;
    }

    if (
      !forceReconnect &&
      this.isClientConnected &&
      this.activeUserId === userId &&
      this.realtimeChannel &&
      this.clientChannelSubscribed
    ) {
      this.syncHostFromPresence(this.realtimeChannel, userId);
      this.sendRemoteCommand({ type: 'REQUEST_STATE' });
      return true;
    }

    if (!forceReconnect && this.connectPromise && this.activeUserId === userId) {
      return this.connectPromise;
    }

    const prevUserId = this.activeUserId;
    let promise: Promise<boolean> | null = null;
    promise = (async (): Promise<boolean> => {
      try {
        await this.disconnectClient();
        if (prevUserId && prevUserId !== userId) {
          this.isHostOnline = false;
          this.lastState = null;
          this.lastHostBroadcastAt = 0;
          this.discoveredHostId = null;
          this.notifyHostStatus(false);
        }
        this.activeUserId = userId;

        const channelName = `spytify_remote_${userId}`;
        const existing = client.getChannels().find((c: any) => c.topic === `realtime:${channelName}`);
        if (existing) {
          try { client.removeChannel(existing); } catch {}
        }

        const ch = client.channel(channelName, {
          config: { broadcast: { self: false }, presence: { key: this.clientId } },
        });
        this.realtimeChannel = ch;
        this.clientChannelSubscribed = false;

        ch
          .on('broadcast', { event: 'state_update' }, ({ payload }: { payload: ConnectPlaybackState }) => {
            if (!payload) return;
            this.lastState = payload;
            this.lastHostBroadcastAt = Date.now();
            this.isHostOnline = true;
            this.discoveredHostId = userId;
            if (payload.activeDeviceName) this.discoveredHostName = payload.activeDeviceName;
            this.notifyHostStatus(true);
            this.onStateCallbacks.forEach(cb => cb(payload));
          })
          .on('broadcast', { event: 'host_online' }, ({ payload }: { payload: { hostId?: string; name?: string } }) => {
            if (!payload?.hostId || payload.hostId === userId) {
              this.lastHostBroadcastAt = Date.now();
              this.discoveredHostId = payload?.hostId || userId;
              if (payload?.name) this.discoveredHostName = payload.name;
              this.isHostOnline = true;
              this.notifyHostStatus(true);
              this.sendRemoteCommand({ type: 'REQUEST_STATE' });
            }
          })
          .on('presence', { event: 'sync' }, () => {
            this.syncHostFromPresence(ch, userId);
          })
          .on('presence', { event: 'join' }, () => {
            const hasHost = this.syncHostFromPresence(ch, userId);
            if (hasHost || this.isHostOnline) {
              this.sendRemoteCommand({ type: 'REQUEST_STATE' });
            }
          })
          .on('presence', { event: 'leave' }, () => {
            this.syncHostFromPresence(ch, userId);
          });

        const ok = await new Promise<boolean>((resolve) => {
          let settled = false;
          const finish = (res: boolean) => {
            if (settled) return;
            settled = true;
            clearTimeout(timeoutId);
            resolve(res);
          };
          const timeoutId = setTimeout(() => finish(false), 6000);

          ch.subscribe(async (status: string) => {
            if (status === 'SUBSCRIBED') {
              this.clientChannelSubscribed = true;
              this.isClientConnected = true;
              this.notifyClientStatus(true);

              try {
                await ch.track({
                  role: 'client',
                  userId,
                  clientId: this.clientId,
                  onlineAt: Date.now(),
                });
              } catch {}

              this.syncHostFromPresence(ch, userId);

              // Flush queued commands & request playback state
              const queued = [...this.pendingClientCommands];
              this.pendingClientCommands = [];
              for (const queuedCmd of queued) {
                this.sendRemoteCommand(queuedCmd);
              }
              this.sendRemoteCommand({ type: 'REQUEST_STATE' });

              this.clearRetryTimers();
              this.retryStateTimers.push(
                setTimeout(() => {
                  if (this.clientChannelSubscribed && (!this.lastState || !this.isHostOnline)) {
                    this.syncHostFromPresence(ch, userId);
                    this.sendRemoteCommand({ type: 'REQUEST_STATE' });
                  }
                }, 1000),
                setTimeout(() => {
                  if (this.clientChannelSubscribed && (!this.lastState || !this.isHostOnline)) {
                    this.syncHostFromPresence(ch, userId);
                    this.sendRemoteCommand({ type: 'REQUEST_STATE' });
                  }
                }, 2800)
              );

              finish(true);
            } else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') {
              this.clientChannelSubscribed = false;
              finish(false);
            }
          });
        });

        if (!ok) {
          this.isClientConnected = Boolean(this.realtimeChannel && this.clientChannelSubscribed);
          this.notifyClientStatus(this.isClientConnected);
        }
        return ok;
      } catch (err) {
        console.error('[Spytify Connect] Failed to connect as client:', err);
        await this.disconnectClient();
        return false;
      } finally {
        if (this.connectPromise === promise) {
          this.connectPromise = null;
        }
      }
    })();

    this.connectPromise = promise;
    return promise;
  }

  public async connectClient(userId: string, onState?: StateCallback): Promise<boolean> {
    return this.connectAsClient(userId, onState);
  }

  public async disconnectClient(): Promise<void> {
    this.clearRetryTimers();
    this.clientChannelSubscribed = false;
    this.isClientConnected = false;
    this.pendingClientCommands = [];
    this.notifyClientStatus(false);

    const client = getSupabaseClient();
    if (client && this.realtimeChannel) {
      try { client.removeChannel(this.realtimeChannel); } catch {}
      this.realtimeChannel = null;
    }
  }

  /**
   * Sends a remote control command from Mobile to Desktop Host (Play, Pause, Next, Prev, Seek, Volume).
   */
  public sendRemoteCommand(cmd: ConnectCommand): void {
    const client = getSupabaseClient();
    if (!client) return;

    if (!this.realtimeChannel || !this.clientChannelSubscribed) {
      if (cmd.type === 'REQUEST_STATE' && this.pendingClientCommands.some(c => c.type === 'REQUEST_STATE')) {
        return;
      }
      if (this.pendingClientCommands.length >= 10) {
        this.pendingClientCommands.shift();
      }
      this.pendingClientCommands.push(cmd);
      return;
    }

    this.realtimeChannel.send({
      type: 'broadcast',
      event: 'remote_cmd',
      payload: cmd,
    }).catch((err: any) => {
      console.warn('[Spytify Connect] Send remote command failed on user channel:', err);
    });
  }

  public sendCommand(cmd: ConnectCommand): void {
    this.sendRemoteCommand(cmd);
  }

  public resumeAudio(): void {
    // Kept for backward compatibility
  }

  /**
   * Subscribes to host presence & state on the unified account channel.
   */
  public monitorHostOnline(userId: string, onHostStatus: StatusCallback): () => void {
    this.onHostStatusCallbacks.add(onHostStatus);

    // If this current instance is already hosting on Desktop, it's definitely online
    if (this.isHostRunning) {
      this.isHostOnline = true;
      this.discoveredHostId = userId;
      onHostStatus(true);
      return () => {
        this.onHostStatusCallbacks.delete(onHostStatus);
      };
    }

    onHostStatus(this.isHostOnline);
    void this.connectAsClient(userId);

    return () => {
      this.onHostStatusCallbacks.delete(onHostStatus);
    };
  }

  // ──────────────────────────────────────────────────────────────────────────
  // GETTERS & LISTENERS
  // ──────────────────────────────────────────────────────────────────────────

  public getIsHostRunning(): boolean {
    return this.isHostRunning;
  }

  public getIsClientConnected(): boolean {
    return this.isClientConnected;
  }

  public getIsHostOnline(): boolean {
    return this.isHostOnline;
  }

  public getHostName(): string {
    return this.discoveredHostName || 'Spytify Desktop';
  }

  public getLastState(): ConnectPlaybackState | null {
    return this.lastState;
  }

  public addStateListener(cb: StateCallback): () => void {
    this.onStateCallbacks.add(cb);
    if (this.lastState) cb(this.lastState);
    return () => this.onStateCallbacks.delete(cb);
  }

  public addCommandListener(cb: CommandCallback): () => void {
    this.onCommandCallbacks.add(cb);
    return () => this.onCommandCallbacks.delete(cb);
  }

  public addHostStatusListener(cb: StatusCallback): () => void {
    this.onHostStatusCallbacks.add(cb);
    cb(this.isHostRunning || this.isHostOnline);
    return () => this.onHostStatusCallbacks.delete(cb);
  }

  public addClientStatusListener(cb: StatusCallback): () => void {
    this.onClientStatusCallbacks.add(cb);
    cb(this.isClientConnected);
    return () => this.onClientStatusCallbacks.delete(cb);
  }

  private notifyHostStatus(active: boolean) {
    this.onHostStatusCallbacks.forEach(cb => cb(active));
  }

  private notifyClientStatus(active: boolean) {
    this.onClientStatusCallbacks.forEach(cb => cb(active));
  }
}

export const spytifyConnect = new SpytifyConnectService();
