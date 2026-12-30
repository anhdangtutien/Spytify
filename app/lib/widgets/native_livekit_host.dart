import 'dart:async';
import 'dart:convert';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/voice_room.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

class NativeVideoTile {
  const NativeVideoTile({
    required this.key,
    required this.label,
    required this.track,
    required this.isLocal,
    required this.isScreen,
  });

  final String key;
  final String label;
  final lk.VideoTrack track;
  final bool isLocal;
  final bool isScreen;
}

/// Danh sách khung hình camera / chia sẻ màn hình đang hoạt động trên LiveKit native (iOS & Android).
final ValueNotifier<List<NativeVideoTile>> nativeLiveKitTiles = ValueNotifier(
  const [],
);

/// Quản lý kết nối LiveKit WebRTC native trực tiếp trong app trên iOS và Android
/// (không cần mở Safari/Chrome).
class NativeLiveKitRoomHost extends StatefulWidget {
  const NativeLiveKitRoomHost({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<NativeLiveKitRoomHost> createState() => _NativeLiveKitRoomHostState();
}

class _NativeLiveKitRoomHostState extends State<NativeLiveKitRoomHost> {
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  String? _activeToken;
  bool _connecting = false;
  bool _disposed = false;
  bool? _lastMic;
  bool? _lastCamera;
  bool? _lastDeafened;
  bool? _lastScreen;
  Set<String> _speakingIds = {};

  FerrumController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_sync);
    c.sendToRoom = _sendToRoom;
    _sync();
  }

  @override
  void dispose() {
    _disposed = true;
    c.removeListener(_sync);
    if (c.sendToRoom == _sendToRoom) c.sendToRoom = null;
    unawaited(_disconnectRoom());
    super.dispose();
  }

  Future<void> _disconnectRoom() async {
    final oldListener = _listener;
    final oldRoom = _room;
    _listener = null;
    _room = null;
    _activeToken = null;
    _lastMic = null;
    _lastCamera = null;
    _lastDeafened = null;
    _lastScreen = null;
    _speakingIds = {};
    nativeLiveKitTiles.value = const [];
    try {
      await oldListener?.dispose();
    } catch (_) {}
    try {
      await oldRoom?.disconnect();
      await oldRoom?.dispose();
    } catch (_) {}
  }

  void _sync() {
    if (_disposed || !c.rustReady) return;
    final url = c.livekitServerUrl;
    final token = c.livekitRoomToken;
    if (!c.inVoiceCall || url == null || token == null) {
      if (_room != null) {
        unawaited(_disconnectRoom());
      }
      return;
    }
    if (_activeToken != token && !_connecting) {
      unawaited(_connect(url, token));
      return;
    }
    final room = _room;
    if (room == null || room.connectionState != lk.ConnectionState.connected) {
      return;
    }
    _syncMediaControls(room);
  }

  Future<void> _connect(String url, String token) async {
    _connecting = true;
    await _disconnectRoom();
    if (_disposed || !c.inVoiceCall || c.livekitRoomToken != token) {
      _connecting = false;
      return;
    }
    _activeToken = token;
    final room = lk.Room(
      roomOptions: const lk.RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultAudioCaptureOptions: lk.AudioCaptureOptions(
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
        ),
        defaultCameraCaptureOptions: lk.CameraCaptureOptions(
          cameraPosition: lk.CameraPosition.front,
        ),
      ),
    );
    _room = room;
    final listener = room.createListener();
    _listener = listener;

    listener
      ..on<lk.RoomReconnectingEvent>((_) {
        if (!_disposed) c.onVoiceRoomReconnecting();
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        if (!_disposed) {
          _publishState();
          c.roomBotConnected();
        }
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (!_disposed && _room == room) {
          nativeLiveKitTiles.value = const [];
          c.onVoiceRoomDisconnected();
        }
      })
      ..on<lk.ParticipantConnectedEvent>((_) => _publishState())
      ..on<lk.ParticipantDisconnectedEvent>((_) => _publishState())
      ..on<lk.TrackSubscribedEvent>((_) {
        _applyDeafened(room);
        _publishState();
      })
      ..on<lk.TrackUnsubscribedEvent>((_) => _publishState())
      ..on<lk.TrackMutedEvent>((_) => _publishState())
      ..on<lk.TrackUnmutedEvent>((_) => _publishState())
      ..on<lk.LocalTrackPublishedEvent>((_) => _publishState())
      ..on<lk.LocalTrackUnpublishedEvent>((_) => _publishState())
      ..on<lk.ActiveSpeakersChangedEvent>((event) {
        _speakingIds = {
          for (final p in event.speakers) p.identity,
        };
        _publishState();
      })
      ..on<lk.DataReceivedEvent>((event) {
        if (_disposed) return;
        try {
          final decoded = jsonDecode(utf8.decode(event.data));
          c.handleRoomMessage(event.participant?.identity ?? '', decoded);
        } catch (_) {}
      });

    try {
      await room.connect(url, token);
      if (_disposed || _room != room) return;
      // Kích hoạt loa ngoài trên điện thoại để nghe gọi rõ ràng.
      try {
        final outputs = await lk.Hardware.instance.audioOutputs();
        if (outputs.isNotEmpty) {
          final speaker = outputs.firstWhere(
            (d) => d.label.toLowerCase().contains('speaker'),
            orElse: () => outputs.first,
          );
          await lk.Hardware.instance.selectAudioOutput(speaker);
        }
      } catch (_) {}
      _lastMic = null;
      _lastCamera = null;
      _lastDeafened = null;
      _lastScreen = null;
      _syncMediaControls(room);
      _publishState();
      c.roomBotConnected();
    } catch (e) {
      if (!_disposed && _room == room) {
        c.voiceRoomFailed(
          tr(
            'Chưa vào được phòng thoại: $e',
            "Couldn't join the voice room: $e",
          ),
        );
      }
    } finally {
      _connecting = false;
    }
  }

  void _syncMediaControls(lk.Room room) {
    final local = room.localParticipant;
    if (local == null) return;

    final wantMic = !c.micMuted;
    if (_lastMic != wantMic) {
      _lastMic = wantMic;
      unawaited(
        local.setMicrophoneEnabled(wantMic).catchError((Object e) {
          if (!_disposed && _room == room && wantMic) {
            _lastMic = false;
            c.voiceDeviceFailed('mic', '$e');
          }
          return null;
        }),
      );
    }

    final wantCam = c.cameraEnabled;
    if (_lastCamera != wantCam) {
      _lastCamera = wantCam;
      unawaited(
        local.setCameraEnabled(wantCam).catchError((Object e) {
          if (!_disposed && _room == room && wantCam) {
            _lastCamera = false;
            c.voiceDeviceFailed('camera', '$e');
          }
          return null;
        }),
      );
    }

    final wantScreen = c.screenSharing;
    if (_lastScreen != wantScreen) {
      _lastScreen = wantScreen;
      unawaited(
        local
            .setScreenShareEnabled(
              wantScreen,
              screenShareCaptureOptions: lk.ScreenShareCaptureOptions(
                params: c.screenShareResolution == '720p'
                    ? lk.VideoParametersPresets.screenShareH720FPS15
                    : lk.VideoParametersPresets.screenShareH1080FPS15,
              ),
            )
            .catchError((Object e) {
              if (!_disposed && _room == room && wantScreen) {
                _lastScreen = false;
                c.voiceDeviceFailed('screen', '$e');
              }
              return null;
            }),
      );
    }

    if (_lastDeafened != c.voiceDeafened) {
      _lastDeafened = c.voiceDeafened;
      _applyDeafened(room);
    }
  }

  void _applyDeafened(lk.Room room) {
    final muted = c.voiceDeafened;
    for (final p in room.remoteParticipants.values) {
      final peerMuted = muted || c.isPeerMuted(p.identity);
      for (final pub in p.audioTrackPublications) {
        final track = pub.track;
        if (track is lk.RemoteAudioTrack) {
          try {
            if (peerMuted) {
              track.disable();
            } else {
              track.enable();
            }
          } catch (_) {}
        }
      }
    }
  }

  void _sendToRoom(Map<String, dynamic> message, {String? to}) {
    final local = _room?.localParticipant;
    if (local == null) return;
    try {
      final bytes = utf8.encode(jsonEncode(message));
      unawaited(
        local.publishData(
          bytes,
          reliable: true,
          destinationIdentities: to != null && to.isNotEmpty ? [to] : null,
        ),
      );
    } catch (_) {}
  }

  void _publishState() {
    if (_disposed) return;
    final room = _room;
    if (room == null) return;
    final connected = room.connectionState == lk.ConnectionState.connected;
    final local = room.localParticipant;
    final selfSpeaking =
        local != null &&
        (local.isSpeaking || _speakingIds.contains(local.identity));

    final people = <VoicePerson>[];
    final tiles = <NativeVideoTile>[];

    if (local != null) {
      for (final pub in local.videoTrackPublications) {
        final track = pub.track;
        if (track != null && !pub.muted) {
          final isScreen = pub.source == lk.TrackSource.screenShareVideo;
          tiles.add(
            NativeVideoTile(
              key: '${local.identity}:${pub.source.name}',
              label: isScreen
                  ? '${tr('Bạn', 'You')} ${tr('đang chia sẻ màn hình', 'is sharing the screen')}'
                  : tr('Bạn', 'You'),
              track: track,
              isLocal: true,
              isScreen: isScreen,
            ),
          );
        }
      }
    }

    for (final p in room.remoteParticipants.values) {
      final name = p.name.trim().isNotEmpty ? p.name.trim() : p.identity;
      final speaking = p.isSpeaking || _speakingIds.contains(p.identity);
      people.add(
        VoicePerson(
          id: p.identity,
          name: name,
          micOn: p.isMicrophoneEnabled(),
          speaking: speaking,
        ),
      );
      for (final pub in p.videoTrackPublications) {
        final track = pub.track;
        if (track != null && !pub.muted) {
          final isScreen = pub.source == lk.TrackSource.screenShareVideo;
          tiles.add(
            NativeVideoTile(
              key: '${p.identity}:${pub.source.name}',
              label: isScreen
                  ? '$name ${tr('đang chia sẻ màn hình', 'is sharing the screen')}'
                  : name,
              track: track,
              isLocal: false,
              isScreen: isScreen,
            ),
          );
        }
      }
    }

    nativeLiveKitTiles.value = tiles;
    c.voiceRoom.value = VoiceRoomState(
      connected: connected,
      selfSpeaking: selfSpeaking,
      videoCount: tiles.length,
      people: people,
    );
    c.onVoiceRoomStateChanged();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Hiển thị các khung video camera / chia sẻ màn hình từ LiveKit native trên iOS & Android.
class NativeVoiceVideoGrid extends StatelessWidget {
  const NativeVoiceVideoGrid({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<NativeVideoTile>>(
      valueListenable: nativeLiveKitTiles,
      builder: (context, tiles, _) {
        if (tiles.isEmpty) {
          return const SizedBox.expand();
        }
        if (tiles.length == 1) {
          return _buildTile(tiles.first);
        }
        return GridView.builder(
          padding: const EdgeInsets.all(6),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 4 / 3,
          ),
          itemCount: tiles.length,
          itemBuilder: (_, i) => _buildTile(tiles[i]),
        );
      },
    );
  }

  Widget _buildTile(NativeVideoTile tile) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: const Color(0xFF111116),
            child: lk.VideoTrackRenderer(
              tile.track,
              fit: tile.isScreen
                  ? lk.VideoViewFit.contain
                  : lk.VideoViewFit.cover,
              mirrorMode: tile.isLocal && !tile.isScreen
                  ? lk.VideoViewMirrorMode.mirror
                  : lk.VideoViewMirrorMode.off,
            ),
          ),
          Positioned(
            left: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tile.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
