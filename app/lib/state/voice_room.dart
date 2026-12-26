import 'package:flutter/foundation.dart';

/// Một người khác đang ở trong phòng thoại.
@immutable
class VoicePerson {
  const VoicePerson({
    required this.id,
    required this.name,
    required this.micOn,
    required this.speaking,
  });

  final String id;
  final String name;
  final bool micOn;
  final bool speaking;
}

/// Một người đang ở trong phòng nghe, để hiện ảnh đại diện cạnh tên phòng.
@immutable
class RoomListener {
  const RoomListener({required this.id, required this.name, this.avatarUrl});

  final String id;
  final String name;
  final String? avatarUrl;
}

/// Những gì trang thoại báo về. Tách khỏi controller chính vì người nói đổi
/// liên tục, chỉ phòng nghe cần vẽ lại.
@immutable
class VoiceRoomState {
  const VoiceRoomState({
    this.connected = false,
    this.selfSpeaking = false,
    this.videoCount = 0,
    this.people = const [],
  });

  factory VoiceRoomState.fromJson(Map<String, dynamic> json) => VoiceRoomState(
    connected: json['connected'] == true,
    selfSpeaking: json['selfSpeaking'] == true,
    videoCount: (json['videos'] as num?)?.toInt() ?? 0,
    people: [
      for (final raw in (json['people'] as List? ?? const []).whereType<Map>())
        VoicePerson(
          id: '${raw['id']}',
          name: '${raw['name']}',
          micOn: raw['mic'] == true,
          speaking: raw['speaking'] == true,
        ),
    ],
  );

  final bool connected;
  final bool selfSpeaking;

  /// Số hình đang có trong phòng, kể cả camera và màn hình của chính mình.
  final int videoCount;
  final List<VoicePerson> people;
}
