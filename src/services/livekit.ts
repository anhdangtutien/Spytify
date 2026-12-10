import type {
  Room,
  Track as LiveKitTrack,
  RemoteTrack,
  RemoteAudioTrack,
  RemoteVideoTrack,
  RemoteParticipant,
  LocalParticipant,
  Participant,
  TrackPublication,
} from 'livekit-client';
import { toPerceptualVolume } from '../utils/trackUtils';
import { DEFAULT_API_ORIGIN, getApiAuthToken, getClientAttestationHeaders, resolveApiEndpoint } from './apiAuth';

export const LIVEKIT_VIDEO_BITRATE_CAPS = {
  camera: { maxBitrate: 900_000, maxFramerate: 24 },
  screen30: { maxBitrate: 1_500_000, maxFramerate: 30 },
  screen60: { maxBitrate: 2_400_000, maxFramerate: 60 },
} as const;

export interface LiveKitConfig {
  url: string;
  apiKey?: string;
  apiSecret?: string;
}

const DEFAULT_LIVEKIT_TOKEN_ENDPOINT = `${DEFAULT_API_ORIGIN}/api/livekit-token`;

// URL metadata only; LiveKit API keys & secrets stay strictly on serverless backend (/api/livekit-token)
export let LIVEKIT_CONFIGS: LiveKitConfig[] = [];

export function updateDynamicLiveKitConfigs(newConfigs: LiveKitConfig[]) {
  if (Array.isArray(newConfigs) && newConfigs.length > 0) {
    LIVEKIT_CONFIGS = newConfigs
      .map((cfg) => ({ url: String(cfg?.url || '').trim() }))
      .filter((cfg) => Boolean(cfg.url));
    console.log('[LiveKit] Updated active SFU node URLs from Remote Config:', LIVEKIT_CONFIGS.length, 'nodes');
  }
}

/**
 * Deterministic UTC weekly rotation helper kept for server/client parity.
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
  poolOffset: number = 0,
  serverId?: string
): Promise<{ token: string; serverUrl: string; poolCount: number; poolIndex: number }> {
  const authToken = await getApiAuthToken().catch(() => null);
  if (!authToken) {
    const authErr = new Error('Authentication required for LiveKit voice token');
    (authErr as any).status = 401;
    throw authErr;
  }

  const endpoint = resolveApiEndpoint(
    import.meta.env?.VITE_LIVEKIT_TOKEN_URL,
    '/api/livekit-token',
    DEFAULT_LIVEKIT_TOKEN_ENDPOINT
  );

  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller ? setTimeout(() => controller.abort(), 10_000) : null;

  try {
    const attestHeaders = await getClientAttestationHeaders('POST', '/api/livekit-token');
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${authToken}`,
        ...attestHeaders,
      },
      body: JSON.stringify({
        roomName,
        participantId,
        participantName: participantName || participantId,
        poolOffset,
        ...(serverId ? { serverId } : {}),
      }),
      signal: controller?.signal,
    });

    const json = await res.json().catch(() => null);
    if (!res.ok || !json?.token || !json?.serverUrl) {
      const err = new Error(json?.error || `Failed to obtain LiveKit token (${res.status})`);
      (err as any).status = res.status;
      throw err;
    }

    return {
      token: String(json.token),
      serverUrl: String(json.serverUrl),
      poolCount: Math.max(1, Number(json.poolCount) || 1),
      poolIndex: Math.max(0, Number(json.poolIndex) || 0),
    };
  } finally {
    if (timeoutId !== null) clearTimeout(timeoutId);
  }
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
  | 'dm_escalate_livekit'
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
  private lk: typeof import('livekit-client') | null = null;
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
  private audioOutputDeviceId: string = '';
  private audioUnlockCleanup: (() => void) | null = null;
  // Track video cục bộ (camera / màn hình) & audio mic (đã qua Gain + Noise Gate) mở sẵn -> publish thẳng lên SFU,
  // KHÔNG mở camera / micro / hộp chọn màn hình lần thứ hai.
  private localMicTrack: MediaStreamTrack | null = null;
  private localCameraTrack: MediaStreamTrack | null = null;
  private localScreenTrack: MediaStreamTrack | null = null;
  private localScreenAudioTrack: MediaStreamTrack | null = null;
  private publishedOriginals: Map<LiveKitTrack.Source, MediaStreamTrack> = new Map();
  private activeClones: Map<LiveKitTrack.Source, MediaStreamTrack> = new Map();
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

  private async loadLiveKitSdk(): Promise<typeof import('livekit-client')> {
    if (!this.lk) {
      this.lk = await import('livekit-client');
    }
    return this.lk;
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
      audioDeviceId?: string;
      noiseSuppression?: boolean;
      echoCancellation?: boolean;
      micTrack?: MediaStreamTrack | null;
      serverId?: string;
    }
  ): Promise<boolean> {
    await this.leaveRoom();
    this.isJoining = true;
    if (options?.micTrack !== undefined) {
      this.localMicTrack = options.micTrack;
    }

    try {
      let maxAttempts = 1;
      for (let attempt = 0; attempt < maxAttempts; attempt++) {
        try {
          const { token, serverUrl, poolCount, poolIndex } = await createLiveKitToken(
            roomName,
            participantId,
            participantName,
            attempt,
            options?.serverId
          );
          maxAttempts = Math.max(1, Math.min(3, poolCount));
          console.log(`[LiveKit SFU] Connecting to ${serverUrl} (Weekly Pool #${poolIndex + 1})...`);

          const { Room, Track, VideoPresets } = await this.loadLiveKitSdk();
          const room = new Room({
            adaptiveStream: false,
            dynacast: false,
            audioCaptureDefaults: {
              autoGainControl: true,
              echoCancellation: options?.echoCancellation ?? true,
              noiseSuppression: options?.noiseSuppression ?? true,
            },
            videoCaptureDefaults: {
              resolution: VideoPresets.h720.resolution,
            },
          });

          this.setupRoomListeners(room);

          await room.connect(serverUrl, token);
          this.room = room;
          this.currentRoomName = roomName;

          room.startAudio().catch(() => {
            this.installAudioUnlockHandler(room);
          });

          room.remoteParticipants.forEach(remoteParticipant => {
            remoteParticipant.audioTrackPublications.forEach(pub => {
              if (pub.isSubscribed && pub.track && pub.track.kind === Track.Kind.Audio) {
                this.attachRemoteAudioTrack(remoteParticipant.identity, pub.track as RemoteAudioTrack);
              }
            });
            remoteParticipant.videoTrackPublications.forEach(pub => {
              if (pub.isSubscribed && pub.track && pub.track.kind === Track.Kind.Video) {
                try {
                  (pub as any)?.setEnabled?.(this.remoteVideoReceivingEnabled);
                } catch {}
                const source = pub.source === Track.Source.ScreenShare ? 'screen' : 'camera';
                this.remoteVideoListener?.(remoteParticipant.identity, source, pub.track.mediaStreamTrack);
              }
            });
          });

          const wantsMicEnabled = options?.micEnabled ?? true;
          if (this.localMicTrack && this.localMicTrack.readyState === 'live') {
            try {
              const pub = await room.localParticipant.publishTrack(this.localMicTrack, {
                source: Track.Source.Microphone,
                name: 'microphone',
                dtx: true,
              });
              this.publishedOriginals.set(Track.Source.Microphone, this.localMicTrack);
              if (!wantsMicEnabled) {
                await pub.mute().catch(() => {});
              }
            } catch (err) {
              console.warn('[LiveKit SFU] Local external mic publish warning:', err);
            }
          } else if (wantsMicEnabled) {
            const audioCapOpts = {
              ...(options?.audioDeviceId ? { deviceId: options.audioDeviceId } : {}),
              noiseSuppression: options?.noiseSuppression ?? true,
              echoCancellation: options?.echoCancellation ?? true,
              autoGainControl: true,
            };
            try {
              await room.localParticipant.setMicrophoneEnabled(true, audioCapOpts);
            } catch (err) {
              if (options?.audioDeviceId) {
                await room.localParticipant.setMicrophoneEnabled(true, {
                  noiseSuppression: options?.noiseSuppression ?? true,
                  echoCancellation: options?.echoCancellation ?? true,
                  autoGainControl: true,
                }).catch(fallbackErr => {
                  console.warn('[LiveKit SFU] Local mic fallback warning:', fallbackErr);
                });
              } else {
                console.warn('[LiveKit SFU] Local mic init warning:', err);
              }
            }
          }

          await this.syncLocalVideo();

          console.log(`[LiveKit SFU] Successfully joined room: ${roomName} via Pool #${poolIndex + 1}`);
          return true;
        } catch (err: any) {
          console.warn(`[LiveKit SFU] Failed connecting on pool attempt #${attempt + 1}:`, err);
          if (this.room) {
            await this.detachLocalVideo(this.room);
            await this.room.disconnect().catch(() => {});
            this.room = null;
          }
          const status = Number(err?.status);
          if (status === 401 || status === 403 || status === 503) {
            break;
          }
        }
      }

      console.error('[LiveKit SFU] All LiveKit server pools failed.');
      return false;
    } finally {
      this.isJoining = false;
    }
  }

  private installAudioUnlockHandler(room: Room) {
    if (typeof window === 'undefined' || this.audioUnlockCleanup) return;
    const unlock = () => {
      if (this.room !== room) {
        this.clearAudioUnlockHandler();
        return;
      }
      room.startAudio().catch(() => {});
      this.remoteAudioElements.forEach(elSet => {
        elSet.forEach(el => {
          if (!el.muted && el.volume > 0 && el.paused) {
            el.play().catch(() => {});
          }
        });
      });
      if (room.canPlaybackAudio) {
        this.clearAudioUnlockHandler();
      }
    };
    window.addEventListener('pointerdown', unlock, { passive: true });
    window.addEventListener('keydown', unlock, { passive: true });
    this.audioUnlockCleanup = () => {
      window.removeEventListener('pointerdown', unlock);
      window.removeEventListener('keydown', unlock);
    };
  }

  private clearAudioUnlockHandler() {
    if (this.audioUnlockCleanup) {
      this.audioUnlockCleanup();
      this.audioUnlockCleanup = null;
    }
  }

  private attachRemoteAudioTrack(participantId: string, audioTrack: RemoteAudioTrack) {
    let trackSet = this.remoteAudioTracks.get(participantId);
    if (!trackSet) {
      trackSet = new Set();
      this.remoteAudioTracks.set(participantId, trackSet);
    }
    if (trackSet.has(audioTrack)) return;
    trackSet.add(audioTrack);

    const audioElement = audioTrack.attach();
    audioElement.autoplay = true;
    (audioElement as any).playsInline = true;
    audioElement.style.display = 'none';
    if (
      this.audioOutputDeviceId &&
      'setSinkId' in audioElement &&
      typeof (audioElement as any).setSinkId === 'function'
    ) {
      (audioElement as any).setSinkId(this.audioOutputDeviceId).catch(() => {});
    }
    if (typeof document !== 'undefined' && document.body && !audioElement.parentNode) {
      document.body.appendChild(audioElement);
    }

    let elSet = this.remoteAudioElements.get(participantId);
    if (!elSet) {
      elSet = new Set();
      this.remoteAudioElements.set(participantId, elSet);
    }
    elSet.add(audioElement);

    this.applyParticipantAudioState(participantId);
    audioElement.play().catch(() => {
      if (this.room) {
        this.room.startAudio().catch(() => this.installAudioUnlockHandler(this.room!));
      }
    });
    this.remoteAudioPresenceListener?.(participantId, true);
  }

  setAudioOutputDevice(deviceId: string) {
    this.audioOutputDeviceId = (deviceId || '').trim();
    const targetSink = this.audioOutputDeviceId || '';
    this.remoteAudioElements.forEach(elSet => {
      elSet.forEach(el => {
        if ('setSinkId' in el && typeof (el as any).setSinkId === 'function') {
          (el as any).setSinkId(targetSink).catch(() => {});
        }
      });
    });
  }

  private setupRoomListeners(room: Room) {
    const lk = this.lk;
    if (!lk) return;
    const { RoomEvent, Track } = lk;
    room.on(RoomEvent.TrackSubscribed, (track: RemoteTrack, publication, participant: RemoteParticipant) => {
      console.log(`[LiveKit SFU] Remote track subscribed: ${track.kind} from ${participant.identity}`);

      if (track.kind === Track.Kind.Audio) {
        this.attachRemoteAudioTrack(participant.identity, track as RemoteAudioTrack);
      } else if (track.kind === Track.Kind.Video) {
        try {
          (publication as any)?.setEnabled?.(this.remoteVideoReceivingEnabled);
        } catch {}
        const source = publication?.source === Track.Source.ScreenShare ? 'screen' : 'camera';
        this.remoteVideoListener?.(participant.identity, source, track.mediaStreamTrack);
      }

      this.onTrackSubscribed?.(track, participant);
    });

    room.on(RoomEvent.TrackPublished, (publication) => {
      if (!publication.isSubscribed) {
        try {
          (publication as any)?.setSubscribed?.(true);
        } catch {}
      }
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
        (participant instanceof lk.RemoteParticipant || participant.identity !== room.localParticipant.identity)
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
        (participant instanceof lk.RemoteParticipant || participant.identity !== room.localParticipant.identity)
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

    room.on(RoomEvent.AudioPlaybackStatusChanged, () => {
      if (!room.canPlaybackAudio) {
        this.installAudioUnlockHandler(room);
        room.startAudio().catch(() => {});
      } else {
        this.clearAudioUnlockHandler();
      }
    });

    room.on(RoomEvent.Disconnected, () => {
      console.log('[LiveKit SFU] Room disconnected');
      this.clearAudioUnlockHandler();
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

  private stopAndReleaseSource(source: LiveKitTrack.Source, room?: Room | null) {
    this.activeClones.delete(source);
    this.publishedOriginals.delete(source);

    if (room) {
      const pub = room.localParticipant.getTrackPublication(source);
      if (pub?.track) {
        room.localParticipant.unpublishTrack(pub.track, false).catch(() => {});
      }
      room.localParticipant.videoTrackPublications.forEach(vpub => {
        if (vpub.source === source && vpub.track) {
          room.localParticipant.unpublishTrack(vpub.track, false).catch(() => {});
        }
      });
    }
  }

  private async unpublishSourceAsync(source: LiveKitTrack.Source, room: Room) {
    this.activeClones.delete(source);
    const pub = room.localParticipant.getTrackPublication(source);
    if (pub?.track) {
      await room.localParticipant.unpublishTrack(pub.track, false).catch(() => {});
    }
    this.publishedOriginals.delete(source);
  }

  /** Publish / gỡ track camera đã mở sẵn (null = tắt). */
  setLocalCameraTrack(track: MediaStreamTrack | null): Promise<void> {
    this.localCameraTrack = track;
    if (!track) {
      this.videoSyncEpoch += 1;
      if (this.lk) {
        const { Track } = this.lk;
        this.stopAndReleaseSource(Track.Source.Camera, this.room);
      }
    }
    return this.syncLocalVideo();
  }

  /** Publish / gỡ track chia sẻ màn hình (+ âm thanh màn hình nếu có) đã mở sẵn (null = dừng). */
  setLocalScreenTrack(track: MediaStreamTrack | null, audioTrack?: MediaStreamTrack | null): Promise<void> {
    this.localScreenTrack = track;
    this.localScreenAudioTrack = track ? (audioTrack ?? null) : null;
    if (!track) {
      this.videoSyncEpoch += 1;
      if (this.lk) {
        const { Track } = this.lk;
        this.stopAndReleaseSource(Track.Source.ScreenShare, this.room);
        this.stopAndReleaseSource(Track.Source.ScreenShareAudio, this.room);
      }
    } else if (!this.localScreenAudioTrack && this.lk) {
      const { Track } = this.lk;
      this.stopAndReleaseSource(Track.Source.ScreenShareAudio, this.room);
    }
    return this.syncLocalVideo();
  }

  setPreferredScreenFps(fps: 30 | 60) {
    this.preferredScreenFps = fps;
    const room = this.room;
    if (!room || !this.lk) return;
    const { Track } = this.lk;
    const pub = room.localParticipant.getTrackPublication(Track.Source.ScreenShare);
    const sender = (pub?.track as any)?.sender as RTCRtpSender | undefined;
    if (!sender || typeof sender.getParameters !== 'function' || typeof sender.setParameters !== 'function') {
      return;
    }
    try {
      const params = sender.getParameters();
      if (!params.encodings || params.encodings.length === 0) return;
      const cap = fps >= 60 ? LIVEKIT_VIDEO_BITRATE_CAPS.screen60 : LIVEKIT_VIDEO_BITRATE_CAPS.screen30;
      params.encodings[0].maxFramerate = cap.maxFramerate;
      params.encodings[0].maxBitrate = cap.maxBitrate;
      sender.setParameters(params).catch(() => {});
    } catch {}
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
    if (!room || !this.lk) return;
    const { Track } = this.lk;
    const myEpoch = ++this.videoSyncEpoch;
    const sync = async (source: LiveKitTrack.Source, desired: MediaStreamTrack | null, name: string) => {
      const wanted = desired && desired.readyState === 'live' ? desired : null;
      const publishedOriginal = this.publishedOriginals.get(source) || null;
      const pub = room.localParticipant.getTrackPublication(source);
      if (publishedOriginal === wanted && (wanted ? Boolean(pub?.track) : !pub?.track)) return;

      await this.unpublishSourceAsync(source, room);

      const latestDesired =
        source === Track.Source.Camera
          ? this.localCameraTrack
          : source === Track.Source.ScreenShareAudio
          ? this.localScreenAudioTrack
          : this.localScreenTrack;
      if (myEpoch !== this.videoSyncEpoch || latestDesired !== desired || this.room !== room) return;

      if (wanted) {
        try {
          if (source === Track.Source.ScreenShareAudio) {
            await room.localParticipant.publishTrack(wanted, {
              source,
              name,
            });
          } else {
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

            await room.localParticipant.publishTrack(wanted, {
              source,
              name,
              simulcast: source !== Track.Source.ScreenShare,
              videoCodec: 'vp8',
              videoEncoding: {
                maxBitrate: videoEncoding.maxBitrate,
                maxFramerate: videoEncoding.maxFramerate,
              },
            });
          }
          const currentDesiredAfter =
            source === Track.Source.Camera
              ? this.localCameraTrack
              : source === Track.Source.ScreenShareAudio
              ? this.localScreenAudioTrack
              : this.localScreenTrack;
          if (myEpoch !== this.videoSyncEpoch || currentDesiredAfter !== desired || this.room !== room) {
            await this.unpublishSourceAsync(source, room);
            return;
          }
          this.publishedOriginals.set(source, wanted);
        } catch (err) {
          console.warn(`[LiveKit SFU] Cannot publish ${name}:`, err);
        }
      }
    };
    await sync(Track.Source.Camera, this.localCameraTrack, 'camera');
    await sync(Track.Source.ScreenShare, this.localScreenTrack, 'screen');
    await sync(Track.Source.ScreenShareAudio, this.localScreenAudioTrack, 'screen_audio');
  }

  async setLocalMicTrack(track: MediaStreamTrack | null, isMuted: boolean = false): Promise<void> {
    this.localMicTrack = track;
    const room = this.room;
    if (!room || !this.lk) return;
    const { Track } = this.lk;
    if (!track || track.readyState !== 'live') {
      if (this.publishedOriginals.has(Track.Source.Microphone)) {
        await this.unpublishSourceAsync(Track.Source.Microphone, room);
      }
      return;
    }
    const existing = this.publishedOriginals.get(Track.Source.Microphone);
    const existingPub = room.localParticipant.getTrackPublication(Track.Source.Microphone);
    if (existing === track && existingPub?.track) {
      if (isMuted && !existingPub.isMuted) {
        await existingPub.mute().catch(() => {});
      } else if (!isMuted && existingPub.isMuted) {
        await existingPub.unmute().catch(() => {});
      }
      return;
    }
    await this.unpublishSourceAsync(Track.Source.Microphone, room);
    try {
      const pub = await room.localParticipant.publishTrack(track, {
        source: Track.Source.Microphone,
        name: 'microphone',
        dtx: true,
      });
      this.publishedOriginals.set(Track.Source.Microphone, track);
      if (isMuted) {
        await pub.mute().catch(() => {});
      }
    } catch (err) {
      console.warn('[LiveKit SFU] Cannot publish local mic track:', err);
    }
  }

  async setAudioInputConstraints(opts: {
    deviceId?: string;
    noiseSuppression: boolean;
    echoCancellation: boolean;
  }): Promise<void> {
    const room = this.room;
    if (!room || !this.lk) return;
    const { Track } = this.lk;
    const trimmedDevice = (opts.deviceId || '').trim();
    if (trimmedDevice && typeof room.switchActiveDevice === 'function') {
      await room.switchActiveDevice('audioinput', trimmedDevice, true).catch(() => {});
    }
    const pub = room.localParticipant.getTrackPublication(Track.Source.Microphone);
    const mediaTrack = pub?.track?.mediaStreamTrack;
    if (mediaTrack && typeof mediaTrack.applyConstraints === 'function') {
      await mediaTrack
        .applyConstraints({
          noiseSuppression: opts.noiseSuppression,
          echoCancellation: opts.echoCancellation,
          autoGainControl: true,
        })
        .catch(() => {});
    }
  }

  setMicrophoneEnabled(enabled: boolean): Promise<void> {
    if (!this.room || !this.lk) return Promise.resolve();
    const { Track } = this.lk;
    if (enabled) {
      this.room.startAudio().catch(() => {});
    }
    if (this.localMicTrack && this.localMicTrack.readyState === 'live') {
      const pub = this.room.localParticipant.getTrackPublication(Track.Source.Microphone);
      if (enabled) {
        if (pub?.track) {
          return pub.unmute().then(() => {});
        }
        return this.room.localParticipant
          .publishTrack(this.localMicTrack, {
            source: Track.Source.Microphone,
            name: 'microphone',
            dtx: true,
          })
          .then(published => {
            this.publishedOriginals.set(Track.Source.Microphone, this.localMicTrack!);
            void published;
          })
          .catch(() => {});
      } else {
        if (pub?.track) {
          return pub.mute().then(() => {});
        }
        return Promise.resolve();
      }
    }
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
      if (!el.muted && gain > 0 && el.paused) {
        el.play().catch(() => {});
        this.room?.startAudio().catch(() => {});
      }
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
    this.clearAudioUnlockHandler();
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

  /** Gỡ camera / màn hình / mic rời khỏi SFU và giải phóng toàn bộ track clone. */
  private async detachLocalVideo(room: Room) {
    if (!this.lk) return;
    const { Track } = this.lk;
    if (this.publishedOriginals.has(Track.Source.Microphone)) {
      await this.unpublishSourceAsync(Track.Source.Microphone, room);
    }
    await this.unpublishSourceAsync(Track.Source.Camera, room);
    await this.unpublishSourceAsync(Track.Source.ScreenShare, room);
    await this.unpublishSourceAsync(Track.Source.ScreenShareAudio, room);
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
