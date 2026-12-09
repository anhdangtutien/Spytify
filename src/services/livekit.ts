import {
  Room,
  RoomEvent,
  Track,
  RemoteTrack,
  RemoteAudioTrack,
  RemoteVideoTrack,
  RemoteParticipant,
  LocalParticipant,
  Participant,
  TrackPublication,
  VideoPresets,
} from 'livekit-client';
import { AccessToken } from 'livekit-server-sdk';
import { toPerceptualVolume } from '../utils/trackUtils';

export const LIVEKIT_VIDEO_BITRATE_CAPS = {
  camera: { maxBitrate: 900_000, maxFramerate: 24 },
  screen30: { maxBitrate: 1_500_000, maxFramerate: 30 },
  screen60: { maxBitrate: 2_400_000, maxFramerate: 60 },
} as const;

export interface LiveKitConfig {
  url: string;
  apiKey: string;
  apiSecret: string;
}

// Support primary & backup LiveKit pools for seamless rotation
export let LIVEKIT_CONFIGS: LiveKitConfig[] = [
  {
    url: (import.meta.env.VITE_LIVEKIT_URL || 'wss://spytify-1auca4vy.livekit.cloud').trim(),
    apiKey: (import.meta.env.VITE_LIVEKIT_API_KEY || 'API4wdQsC4LxYnT').trim(),
    apiSecret: (import.meta.env.VITE_LIVEKIT_API_SECRET || 'JdDETGRD4Z35tCZ21UtPeCLaTzgLjkyn8u02ole8M9w').trim(),
  },
  ...(import.meta.env.VITE_LIVEKIT_BACKUP_URL
    ? [
        {
          url: import.meta.env.VITE_LIVEKIT_BACKUP_URL.trim(),
          apiKey: (import.meta.env.VITE_LIVEKIT_BACKUP_API_KEY || '').trim(),
          apiSecret: (import.meta.env.VITE_LIVEKIT_BACKUP_API_SECRET || '').trim(),
        },
      ]
    : [
        {
          url: 'wss://spytify-back-up-g0351wg5.livekit.cloud',
          apiKey: 'APIwJ7pnT3CnHHr',
          apiSecret: 'Ch8AZB63snYS9P23rvG97VNnBq8ZmuLwaaIm9vWrcOI',
        },
      ]),
];

export function updateDynamicLiveKitConfigs(newConfigs: LiveKitConfig[]) {
  if (Array.isArray(newConfigs) && newConfigs.length > 0) {
    LIVEKIT_CONFIGS = [...newConfigs];
    console.log('[LiveKit] Updated active SFU pool from Remote Config:', LIVEKIT_CONFIGS.length, 'nodes');
  }
}

/**
 * Deterministic UTC weekly rotation across configured LiveKit nodes.
 * Keeps both primary (50 GB) and backup (50 GB) pools active each month while
 * ensuring all members of the same room connect to the exact same SFU node.
 */
export function getWeeklyLiveKitOrder(): number[] {
  const count = LIVEKIT_CONFIGS.length;
  if (count <= 1) return [0];
  const MS_PER_WEEK = 7 * 24 * 60 * 60 * 1000;
  const startIndex = Math.floor(Date.now() / MS_PER_WEEK) % count;
  return Array.from({ length: count }, (_, offset) => (startIndex + offset) % count);
}

export async function createLiveKitToken(
  roomName: string,
  participantId: string,
  participantName?: string,
  configIndex: number = 0
): Promise<{ token: string; serverUrl: string }> {
  const config = LIVEKIT_CONFIGS[configIndex] || LIVEKIT_CONFIGS[0];
  if (!config.apiKey || !config.apiSecret) {
    throw new Error('LiveKit API key or secret missing');
  }

  const at = new AccessToken(config.apiKey, config.apiSecret, {
    identity: participantId,
    name: participantName || participantId,
  });

  at.addGrant({
    room: roomName,
    roomJoin: true,
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
  });

  const token = await at.toJwt();
  return { token, serverUrl: config.url };
}

export type SpeakerChangeCallback = (speakingUserIds: string[]) => void;
export type RemoteTrackCallback = (track: RemoteTrack, participant: RemoteParticipant) => void;
export type RemoteVideoListener = (
  participantId: string,
  source: 'camera' | 'screen',
  track: MediaStreamTrack | null
) => void;

export type LiveKitDataEventType =
  | 'voice_speaking'
  | 'voice_mute'
  | 'voice_heartbeat'
  | 'voice_presence'
  | 'voice_kick'
  | 'request_bot_sync'
  | 'bot_playback_tick'
  | 'stage_sync'
  | 'watch_party_sync'
  | 'watch_party_tick';

export interface LiveKitDataPacket<T = any> {
  event: LiveKitDataEventType;
  payload: T;
  ts?: number;
}

export type LiveKitDataListener = (
  packet: LiveKitDataPacket,
  senderIdentity?: string
) => void;

export class LiveKitVoiceEngine {
  private room: Room | null = null;
  private currentRoomName: string | null = null;
  private isJoining: boolean = false;
  private textEncoder = new TextEncoder();
  private textDecoder = new TextDecoder();
  private remoteAudioTracks: Map<string, Set<RemoteAudioTrack>> = new Map();
  private remoteAudioElements: Map<string, Set<HTMLAudioElement>> = new Map();
  private speakerVolume: number = 1.0;
  private userVolumes: Record<string, number> = {};
  private isDeafened: boolean = false;
  private isLocallyMuted: Record<string, boolean> = {};
  // Track video cục bộ (camera / màn hình) đã được app mở sẵn -> publish thẳng lên SFU,
  // KHÔNG mở camera / hộp chọn màn hình lần thứ hai.
  private localCameraTrack: MediaStreamTrack | null = null;
  private localScreenTrack: MediaStreamTrack | null = null;
  private publishedOriginals: Map<Track.Source, MediaStreamTrack> = new Map();
  private activeClones: Map<Track.Source, MediaStreamTrack> = new Map();
  private videoSyncEpoch: number = 0;
  private remoteVideoReceivingEnabled: boolean = true;
  private preferredScreenFps: 30 | 60 = 30;
  private remoteVideoListener?: RemoteVideoListener;
  private remoteAudioPresenceListener?: (participantId: string, hasAudio: boolean) => void;
  private dataListener?: LiveKitDataListener;
  private activeSpeakersListener?: SpeakerChangeCallback;
  private participantConnectedListener?: (participant: RemoteParticipant) => void;
  private participantDisconnectedListener?: (participant: RemoteParticipant) => void;

  private onActiveSpeakersChanged?: SpeakerChangeCallback;
  private onTrackSubscribed?: RemoteTrackCallback;
  private onTrackUnsubscribed?: (track: RemoteTrack, participant: RemoteParticipant) => void;
  private onParticipantDisconnected?: (participant: RemoteParticipant) => void;

  constructor(callbacks?: {
    onActiveSpeakersChanged?: SpeakerChangeCallback;
    onTrackSubscribed?: RemoteTrackCallback;
    onTrackUnsubscribed?: (track: RemoteTrack, participant: RemoteParticipant) => void;
    onParticipantDisconnected?: (participant: RemoteParticipant) => void;
  }) {
    if (callbacks) {
      this.onActiveSpeakersChanged = callbacks.onActiveSpeakersChanged;
      this.onTrackSubscribed = callbacks.onTrackSubscribed;
      this.onTrackUnsubscribed = callbacks.onTrackUnsubscribed;
      this.onParticipantDisconnected = callbacks.onParticipantDisconnected;
    }
  }

  /**
   * Connect to room with automatic server pool rotation (Primary -> Backup)
   */
  async joinRoom(
    roomName: string,
    participantId: string,
    participantName?: string,
    options?: {
      micEnabled?: boolean;
      cameraEnabled?: boolean;
    }
  ): Promise<boolean> {
    await this.leaveRoom();
    this.isJoining = true;

    try {
      const order = getWeeklyLiveKitOrder();
      for (const i of order) {
        try {
          const { token, serverUrl } = await createLiveKitToken(roomName, participantId, participantName, i);
          console.log(`[LiveKit SFU] Connecting to ${serverUrl} (Weekly Pool #${i + 1})...`);

          const room = new Room({
            adaptiveStream: true,
            dynacast: true,
            audioCaptureDefaults: {
              autoGainControl: true,
              echoCancellation: true,
              noiseSuppression: true,
            },
            videoCaptureDefaults: {
              resolution: VideoPresets.h720.resolution,
            },
          });

          this.setupRoomListeners(room);

          await room.connect(serverUrl, token);
          this.room = room;
          this.currentRoomName = roomName;

          if (options?.micEnabled ?? true) {
            await room.localParticipant.setMicrophoneEnabled(true).catch(err => {
              console.warn('[LiveKit SFU] Local mic init warning:', err);
            });
          }

          await this.syncLocalVideo();

          console.log(`[LiveKit SFU] Successfully joined room: ${roomName} via Pool #${i + 1}`);
          return true;
        } catch (err) {
          console.warn(`[LiveKit SFU] Failed connecting to Pool #${i + 1}:`, err);
          if (this.room) {
            await this.detachLocalVideo(this.room);
            await this.room.disconnect().catch(() => {});
            this.room = null;
          }
        }
      }

      console.error('[LiveKit SFU] All LiveKit server pools failed.');
      return false;
    } finally {
      this.isJoining = false;
    }
  }

  private setupRoomListeners(room: Room) {
    room.on(RoomEvent.TrackSubscribed, (track: RemoteTrack, publication, participant: RemoteParticipant) => {
      console.log(`[LiveKit SFU] Remote track subscribed: ${track.kind} from ${participant.identity}`);

      if (track.kind === Track.Kind.Audio) {
        const audioTrack = track as RemoteAudioTrack;
        let trackSet = this.remoteAudioTracks.get(participant.identity);
        if (!trackSet) {
          trackSet = new Set();
          this.remoteAudioTracks.set(participant.identity, trackSet);
        }
        trackSet.add(audioTrack);

        const audioElement = audioTrack.attach();
        audioElement.autoplay = true;
        (audioElement as any).playsInline = true;
        audioElement.style.display = 'none';
        if (typeof document !== 'undefined' && document.body && !audioElement.parentNode) {
          document.body.appendChild(audioElement);
        }

        let elSet = this.remoteAudioElements.get(participant.identity);
        if (!elSet) {
          elSet = new Set();
          this.remoteAudioElements.set(participant.identity, elSet);
        }
        elSet.add(audioElement);

        this.applyParticipantAudioState(participant.identity);
        this.remoteAudioPresenceListener?.(participant.identity, true);
      } else if (track.kind === Track.Kind.Video) {
        if (!this.remoteVideoReceivingEnabled) {
          try {
            (publication as any)?.setEnabled?.(false);
          } catch {}
        }
        const source = publication?.source === Track.Source.ScreenShare ? 'screen' : 'camera';
        this.remoteVideoListener?.(participant.identity, source, track.mediaStreamTrack);
      }

      this.onTrackSubscribed?.(track, participant);
    });

    room.on(RoomEvent.TrackUnsubscribed, (track: RemoteTrack, publication, participant: RemoteParticipant) => {
      console.log(`[LiveKit SFU] Remote track unsubscribed: ${track.kind} from ${participant.identity}`);
      const detached = track.detach();

      if (track.kind === Track.Kind.Audio) {
        const trackSet = this.remoteAudioTracks.get(participant.identity);
        if (trackSet) {
          trackSet.delete(track as RemoteAudioTrack);
          if (trackSet.size === 0) this.remoteAudioTracks.delete(participant.identity);
        }
        const elSet = this.remoteAudioElements.get(participant.identity);
        detached.forEach(el => {
          try {
            (el as HTMLMediaElement).pause();
            (el as HTMLMediaElement).srcObject = null;
          } catch {}
          el.remove();
          elSet?.delete(el as HTMLAudioElement);
        });
        if (elSet && elSet.size === 0) this.remoteAudioElements.delete(participant.identity);
        this.remoteAudioPresenceListener?.(participant.identity, this.hasRemoteAudio(participant.identity));
      } else if (track.kind === Track.Kind.Video) {
        const source = publication?.source === Track.Source.ScreenShare ? 'screen' : 'camera';
        this.remoteVideoListener?.(participant.identity, source, null);
      }

      this.onTrackUnsubscribed?.(track, participant);
    });

    room.on(RoomEvent.ActiveSpeakersChanged, (speakers: Participant[]) => {
      const activeIds = speakers.map(s => s.identity);
      this.onActiveSpeakersChanged?.(activeIds);
      this.activeSpeakersListener?.(activeIds);
    });

    room.on(RoomEvent.DataReceived, (payload: Uint8Array, participant?: RemoteParticipant) => {
      try {
        const decoded = this.textDecoder.decode(payload);
        const parsed = JSON.parse(decoded) as LiveKitDataPacket;
        if (parsed && parsed.event) {
          this.dataListener?.(parsed, participant?.identity);
        }
      } catch {}
    });

    room.on(RoomEvent.ParticipantConnected, (participant: RemoteParticipant) => {
      this.participantConnectedListener?.(participant);
    });

    room.on(RoomEvent.TrackMuted, (publication: TrackPublication, participant: Participant) => {
      if (
        publication.source === Track.Source.Microphone &&
        (participant instanceof RemoteParticipant || participant.identity !== room.localParticipant.identity)
      ) {
        this.dataListener?.(
          { event: 'voice_mute', payload: { userId: participant.identity, isMuted: true }, ts: Date.now() },
          participant.identity
        );
      }
    });

    room.on(RoomEvent.TrackUnmuted, (publication: TrackPublication, participant: Participant) => {
      if (
        publication.source === Track.Source.Microphone &&
        (participant instanceof RemoteParticipant || participant.identity !== room.localParticipant.identity)
      ) {
        this.dataListener?.(
          { event: 'voice_mute', payload: { userId: participant.identity, isMuted: false }, ts: Date.now() },
          participant.identity
        );
      }
    });

    room.on(RoomEvent.ParticipantDisconnected, (participant: RemoteParticipant) => {
      const elSet = this.remoteAudioElements.get(participant.identity);
      elSet?.forEach(el => {
        el.pause();
        el.srcObject = null;
        el.remove();
      });
      this.remoteAudioElements.delete(participant.identity);
      this.remoteAudioTracks.delete(participant.identity);
      this.remoteAudioPresenceListener?.(participant.identity, false);
      this.remoteVideoListener?.(participant.identity, 'camera', null);
      this.remoteVideoListener?.(participant.identity, 'screen', null);
      this.participantDisconnectedListener?.(participant);
      this.onParticipantDisconnected?.(participant);
    });

    room.on(RoomEvent.Disconnected, () => {
      console.log('[LiveKit SFU] Room disconnected');
      room.remoteParticipants.forEach(p => {
        this.remoteVideoListener?.(p.identity, 'camera', null);
        this.remoteVideoListener?.(p.identity, 'screen', null);
      });
      this.cleanUpAudioElements();
      this.activeClones.forEach(clone => {
        try { clone.stop(); } catch {}
      });
      this.activeClones.clear();
      if (this.room === room) {
        this.room = null;
        this.currentRoomName = null;
        this.isJoining = false;
        this.publishedOriginals.clear();
      }
    });
  }

  setDataListener(listener: LiveKitDataListener | undefined) {
    this.dataListener = listener;
  }

  setActiveSpeakersListener(listener: SpeakerChangeCallback | undefined) {
    this.activeSpeakersListener = listener;
  }

  setParticipantConnectedListener(listener: ((participant: RemoteParticipant) => void) | undefined) {
    this.participantConnectedListener = listener;
  }

  setParticipantDisconnectedListener(listener: ((participant: RemoteParticipant) => void) | undefined) {
    this.participantDisconnectedListener = listener;
  }

  publishData(
    event: LiveKitDataEventType,
    payload: any,
    options?: { reliable?: boolean; destinationIdentities?: string[] }
  ): boolean {
    if (!this.room || this.room.state !== 'connected') return false;
    try {
      const bytes = this.textEncoder.encode(
        JSON.stringify({
          event,
          payload,
          ts: Date.now(),
        })
      );
      this.room.localParticipant
        .publishData(bytes, {
          reliable: options?.reliable ?? true,
          destinationIdentities: options?.destinationIdentities,
        })
        .catch(() => {});
      return true;
    } catch {
      return false;
    }
  }

  setRemoteVideoListener(listener: RemoteVideoListener | undefined) {
    this.remoteVideoListener = listener;
  }

  setRemoteAudioPresenceListener(listener: ((participantId: string, hasAudio: boolean) => void) | undefined) {
    this.remoteAudioPresenceListener = listener;
  }

  hasRemoteAudio(userId: string): boolean {
    const trks = this.remoteAudioTracks.get(userId);
    const els = this.remoteAudioElements.get(userId);
    return Boolean((trks && trks.size > 0) || (els && els.size > 0));
  }

  private stopAndReleaseSource(source: Track.Source, room?: Room | null) {
    const prevClone = this.activeClones.get(source);
    if (prevClone) {
      try { prevClone.stop(); } catch {}
      this.activeClones.delete(source);
    }
    this.publishedOriginals.delete(source);

    if (room) {
      const pub = room.localParticipant.getTrackPublication(source);
      if (pub?.track) {
        const raw = pub.track.mediaStreamTrack;
        room.localParticipant.unpublishTrack(pub.track, true).catch(() => {});
        try { pub.track.stop(); } catch {}
        try { raw?.stop(); } catch {}
      }
      room.localParticipant.videoTrackPublications.forEach(vpub => {
        if (vpub.source === source && vpub.track) {
          const raw = vpub.track.mediaStreamTrack;
          room.localParticipant.unpublishTrack(vpub.track, true).catch(() => {});
          try { vpub.track.stop(); } catch {}
          try { raw?.stop(); } catch {}
        }
      });
    }
  }

  private async unpublishSourceAsync(source: Track.Source, room: Room) {
    const prevClone = this.activeClones.get(source);
    if (prevClone) {
      try { prevClone.stop(); } catch {}
      this.activeClones.delete(source);
    }
    const pub = room.localParticipant.getTrackPublication(source);
    if (pub?.track) {
      const raw = pub.track.mediaStreamTrack;
      await room.localParticipant.unpublishTrack(pub.track, true).catch(() => {});
      try { pub.track.stop(); } catch {}
      try { raw?.stop(); } catch {}
    }
    this.publishedOriginals.delete(source);
  }

  /** Publish / gỡ track camera đã mở sẵn (null = tắt). */
  setLocalCameraTrack(track: MediaStreamTrack | null): Promise<void> {
    this.localCameraTrack = track;
    if (!track) {
      this.videoSyncEpoch += 1;
      this.stopAndReleaseSource(Track.Source.Camera, this.room);
    }
    return this.syncLocalVideo();
  }

  /** Publish / gỡ track chia sẻ màn hình đã mở sẵn (null = dừng). */
  setLocalScreenTrack(track: MediaStreamTrack | null): Promise<void> {
    this.localScreenTrack = track;
    if (!track) {
      this.videoSyncEpoch += 1;
      this.stopAndReleaseSource(Track.Source.ScreenShare, this.room);
    }
    return this.syncLocalVideo();
  }

  setPreferredScreenFps(fps: 30 | 60) {
    this.preferredScreenFps = fps;
  }

  /** Tạm dừng nhận video khi cửa sổ ẩn/thu gọn xuống tray để tiết kiệm băng thông SFU */
  setRemoteVideoReceivingEnabled(enabled: boolean) {
    this.remoteVideoReceivingEnabled = enabled;
    if (!this.room) return;
    this.room.remoteParticipants.forEach(participant => {
      participant.videoTrackPublications.forEach(pub => {
        try {
          (pub as any)?.setEnabled?.(enabled);
        } catch {}
      });
    });
  }

  private async syncLocalVideo(): Promise<void> {
    const room = this.room;
    if (!room) return;
    const myEpoch = ++this.videoSyncEpoch;
    const sync = async (source: Track.Source, desired: MediaStreamTrack | null, name: string) => {
      const wanted = desired && desired.readyState === 'live' ? desired : null;
      const publishedOriginal = this.publishedOriginals.get(source) || null;
      const pub = room.localParticipant.getTrackPublication(source);
      if (publishedOriginal === wanted && (wanted ? Boolean(pub?.track) : !pub?.track)) return;

      await this.unpublishSourceAsync(source, room);

      const latestDesired = source === Track.Source.Camera ? this.localCameraTrack : this.localScreenTrack;
      if (myEpoch !== this.videoSyncEpoch || latestDesired !== desired || this.room !== room) return;

      if (wanted) {
        const clone = wanted.clone();
        this.activeClones.set(source, clone);
        try {
          const trackSettingsFps =
            typeof wanted.getSettings === 'function' ? wanted.getSettings()?.frameRate : undefined;
          const isHighFpsScreen =
            source === Track.Source.ScreenShare &&
            ((typeof trackSettingsFps === 'number' && trackSettingsFps >= 45) ||
              this.preferredScreenFps >= 60);
          const videoEncoding =
            source === Track.Source.ScreenShare
              ? isHighFpsScreen
                ? LIVEKIT_VIDEO_BITRATE_CAPS.screen60
                : LIVEKIT_VIDEO_BITRATE_CAPS.screen30
              : LIVEKIT_VIDEO_BITRATE_CAPS.camera;

          await room.localParticipant.publishTrack(clone, {
            source,
            name,
            simulcast: true,
            videoCodec: 'vp8',
            videoEncoding: {
              maxBitrate: videoEncoding.maxBitrate,
              maxFramerate: videoEncoding.maxFramerate,
            },
          });
          const currentDesiredAfter = source === Track.Source.Camera ? this.localCameraTrack : this.localScreenTrack;
          if (myEpoch !== this.videoSyncEpoch || currentDesiredAfter !== desired || this.room !== room) {
            await this.unpublishSourceAsync(source, room);
            try { clone.stop(); } catch {}
            return;
          }
          this.publishedOriginals.set(source, wanted);
        } catch (err) {
          this.activeClones.delete(source);
          try { clone.stop(); } catch {}
          console.warn(`[LiveKit SFU] Cannot publish ${name}:`, err);
        }
      }
    };
    await sync(Track.Source.Camera, this.localCameraTrack, 'camera');
    await sync(Track.Source.ScreenShare, this.localScreenTrack, 'screen');
  }

  setMicrophoneEnabled(enabled: boolean): Promise<void> {
    if (!this.room) return Promise.resolve();
    return this.room.localParticipant.setMicrophoneEnabled(enabled).then(() => {});
  }

  setCameraEnabled(enabled: boolean): Promise<void> {
    if (!this.room) return Promise.resolve();
    return this.room.localParticipant.setCameraEnabled(enabled).then(() => {});
  }

  setScreenShareEnabled(enabled: boolean): Promise<void> {
    if (!this.room) return Promise.resolve();
    return this.room.localParticipant.setScreenShareEnabled(enabled).then(() => {});
  }

  syncAudioMixState(params: {
    speakerVolume: number;
    userVolumes: Record<string, number>;
    locallyMutedUsers: Record<string, boolean>;
    isDeafened: boolean;
  }) {
    this.speakerVolume = Math.max(0, Math.min(2, params.speakerVolume));
    this.userVolumes = { ...params.userVolumes };
    this.isLocallyMuted = { ...params.locallyMutedUsers };
    this.isDeafened = params.isDeafened;

    const allIds = new Set<string>([
      ...this.remoteAudioTracks.keys(),
      ...this.remoteAudioElements.keys(),
    ]);
    allIds.forEach(uid => this.applyParticipantAudioState(uid));
  }

  setUserVolume(userId: string, volumeScale: number) {
    this.userVolumes[userId] = Math.max(0, Math.min(2, volumeScale));
    this.applyParticipantAudioState(userId);
  }

  setDeafened(deafened: boolean) {
    this.isDeafened = deafened;
    const allIds = new Set<string>([
      ...this.remoteAudioTracks.keys(),
      ...this.remoteAudioElements.keys(),
    ]);
    allIds.forEach(uid => this.applyParticipantAudioState(uid));
  }

  setLocallyMuted(userId: string, muted: boolean) {
    this.isLocallyMuted[userId] = muted;
    this.applyParticipantAudioState(userId);
  }

  private applyParticipantAudioState(userId: string) {
    const isMuted = Boolean(this.isDeafened || this.isLocallyMuted[userId]);
    const raw = this.speakerVolume * (this.userVolumes[userId] ?? 1.0);
    const clampedRaw = Math.max(0, Math.min(1, raw));
    const gain = isMuted || clampedRaw <= 0 ? 0 : toPerceptualVolume(clampedRaw);

    this.remoteAudioTracks.get(userId)?.forEach(trk => {
      try {
        trk.setVolume(gain);
      } catch {}
    });

    this.remoteAudioElements.get(userId)?.forEach(el => {
      el.muted = isMuted || gain === 0;
      el.volume = gain;
    });
  }

  private cleanUpAudioElements() {
    this.remoteAudioElements.forEach((elSet, uid) => {
      elSet.forEach(el => {
        el.pause();
        el.srcObject = null;
        el.remove();
      });
      this.remoteAudioPresenceListener?.(uid, false);
    });
    this.remoteAudioElements.clear();
    this.remoteAudioTracks.clear();
  }

  async leaveRoom() {
    this.isJoining = false;
    if (this.room) {
      const room = this.room;
      await this.detachLocalVideo(room);
      try {
        await room.disconnect();
      } catch {}
      this.cleanUpAudioElements();
      this.room = null;
      this.currentRoomName = null;
    }
  }

  /** Gỡ camera / màn hình khỏi SFU và giải phóng toàn bộ track clone. */
  private async detachLocalVideo(room: Room) {
    await this.unpublishSourceAsync(Track.Source.Camera, room);
    await this.unpublishSourceAsync(Track.Source.ScreenShare, room);
  }

  isConnected(): boolean {
    return this.room !== null && this.room.state === 'connected';
  }

  isConnectingOrConnected(): boolean {
    return this.isJoining || this.isConnected();
  }

  getConnectedParticipantIds(): string[] {
    return this.room ? Array.from(this.room.remoteParticipants.keys()) : [];
  }

  getRoomName(): string | null {
    return this.currentRoomName;
  }
}

// Global singleton instance for easy cross-component access
export const livekitVoice = new LiveKitVoiceEngine();
