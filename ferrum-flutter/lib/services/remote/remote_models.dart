import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;

/// Trạng thái phát nhạc gửi từ máy tính sang điện thoại.
@immutable
class RemotePlayback {
  const RemotePlayback({
    this.hasTrack = false,
    this.playing = false,
    this.loading = false,
    this.live = false,
    this.trackId = '',
    this.title = '',
    this.artist = '',
    this.cover,
    this.position = 0,
    this.duration = 0,
    this.volume = 0,
    this.repeat = 'all',
    this.shuffle = false,
    this.queueIndex = 0,
  });

  final bool hasTrack;
  final bool playing;
  final bool loading;
  final bool live;
  final String trackId;
  final String title;
  final String artist;

  /// Chỉ có khi bìa là ảnh trên mạng; đường dẫn file của máy tính không gửi đi.
  final String? cover;
  final double position;
  final int duration;
  final double volume;
  final String repeat;
  final bool shuffle;
  final int queueIndex;

  static String? webCover(String? url) {
    final u = url?.trim() ?? '';
    return u.startsWith('https://') || u.startsWith('http://') ? u : null;
  }

  Map<String, Object?> toJson() => {
    'has': hasTrack,
    'play': playing,
    'load': loading,
    'live': live,
    'id': trackId,
    'title': title,
    'artist': artist,
    'cover': cover,
    'pos': position,
    'dur': duration,
    'vol': volume,
    'rep': repeat,
    'shuf': shuffle,
    'qi': queueIndex,
  };

  factory RemotePlayback.fromJson(Map<String, Object?> j) => RemotePlayback(
    hasTrack: j['has'] == true,
    playing: j['play'] == true,
    loading: j['load'] == true,
    live: j['live'] == true,
    trackId: j['id'] as String? ?? '',
    title: j['title'] as String? ?? '',
    artist: j['artist'] as String? ?? '',
    cover: j['cover'] as String?,
    position: (j['pos'] as num?)?.toDouble() ?? 0,
    duration: (j['dur'] as num?)?.toInt() ?? 0,
    volume: ((j['vol'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0),
    repeat: j['rep'] as String? ?? 'all',
    shuffle: j['shuf'] == true,
    queueIndex: (j['qi'] as num?)?.toInt() ?? 0,
  );

  RemotePlayback copyWith({
    bool? playing,
    double? position,
    double? volume,
    String? repeat,
    bool? shuffle,
    int? queueIndex,
  }) => RemotePlayback(
    hasTrack: hasTrack,
    playing: playing ?? this.playing,
    loading: loading,
    live: live,
    trackId: trackId,
    title: title,
    artist: artist,
    cover: cover,
    position: position ?? this.position,
    duration: duration,
    volume: volume ?? this.volume,
    repeat: repeat ?? this.repeat,
    shuffle: shuffle ?? this.shuffle,
    queueIndex: queueIndex ?? this.queueIndex,
  );

  /// Mọi thứ trừ vị trí phát, vì vị trí luôn đổi khi nhạc đang chạy.
  bool sameExceptPosition(RemotePlayback o) =>
      hasTrack == o.hasTrack &&
      playing == o.playing &&
      loading == o.loading &&
      live == o.live &&
      trackId == o.trackId &&
      title == o.title &&
      artist == o.artist &&
      cover == o.cover &&
      duration == o.duration &&
      volume == o.volume &&
      repeat == o.repeat &&
      shuffle == o.shuffle &&
      queueIndex == o.queueIndex;
}

@immutable
class RemoteTrack {
  const RemoteTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.cover,
    this.duration = 0,
  });

  final String id;
  final String title;
  final String artist;
  final String? cover;
  final int duration;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'cover': cover,
    'dur': duration,
  };

  factory RemoteTrack.fromJson(Map<String, Object?> j) => RemoteTrack(
    id: j['id'] as String? ?? '',
    title: j['title'] as String? ?? '',
    artist: j['artist'] as String? ?? '',
    cover: j['cover'] as String?,
    duration: (j['dur'] as num?)?.toInt() ?? 0,
  );
}

/// Nơi cất khóa ghép đôi. Bản thật dùng kho bảo mật của lõi Rust: DPAPI trên
/// Windows và Keychain trên iPhone.
abstract interface class RemoteStore {
  Future<Map<String, Object?>> load(String key);
  Future<void> save(String key, Map<String, Object?> value);
}

class RustRemoteStore implements RemoteStore {
  const RustRemoteStore();

  @override
  Future<Map<String, Object?>> load(String key) async {
    final raw = await rust.secureStoreGet(key: key);
    if (raw == null || raw.isEmpty) return {};
    try {
      return jsonDecode(raw) as Map<String, Object?>;
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> save(String key, Map<String, Object?> value) =>
      rust.secureStoreSet(key: key, value: jsonEncode(value));
}

class MemoryRemoteStore implements RemoteStore {
  final Map<String, String> _data = {};

  @override
  Future<Map<String, Object?>> load(String key) async =>
      jsonDecode(_data[key] ?? '{}') as Map<String, Object?>;

  @override
  Future<void> save(String key, Map<String, Object?> value) async =>
      _data[key] = jsonEncode(value);
}

/// Tên thiết bị do bên kia gửi: bỏ ký tự điều khiển và giới hạn độ dài.
String cleanRemoteName(Object? raw, String fallback) {
  final text = (raw is String ? raw : '')
      .replaceAll(
        RegExp(r'[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]'),
        '',
      )
      .trim();
  if (text.isEmpty) return fallback;
  return text.length > 40 ? text.substring(0, 40) : text;
}
