import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/src/rust/models.dart';

/// Bot theo yêu cầu đang phát trong phòng, dạng gửi cho người cùng phòng.
///
/// Gửi số giây đã phát thay vì giờ bắt đầu, vì đồng hồ mỗi máy một khác.
@immutable
class RoomBotPlayback {
  const RoomBotPlayback({
    required this.botId,
    required this.serverId,
    required this.name,
    required this.avatarUrl,
    required this.title,
    required this.videoId,
    required this.position,
    required this.paused,
    required this.queue,
    required this.queueIndex,
  });

  static const _maxQueue = 300;

  final String botId;
  final String? serverId;
  final String name;
  final String? avatarUrl;
  final String title;
  final String videoId;

  /// Null khi máy gọi bot còn đang tải bài, mọi người chờ để bắt đầu cùng lúc.
  final Duration? position;
  final bool paused;
  final List<TrackItem> queue;
  final int queueIndex;

  String get url => _watchUrl(videoId);

  static String _watchUrl(String videoId) =>
      'https://www.youtube.com/watch?v=$videoId';

  Map<String, dynamic> toJson() {
    final first = math.max(0, queueIndex - 20);
    return {
      'id': botId,
      'server': serverId,
      'name': name,
      'avatar': avatarUrl,
      'title': title,
      'video': videoId,
      'ms': position?.inMilliseconds,
      'paused': paused,
      'index': queueIndex - first,
      // Đường dẫn tệp trên máy không gửi đi, người nhận tìm lại theo tên.
      'queue': [
        for (final track in queue.skip(first).take(_maxQueue))
          {
            'title': track.title,
            'artist': track.artist,
            'video':
                YoutubeVideoResolver.extractVideoId(track.pathOrUrl) ??
                YoutubeVideoResolver.extractVideoId(track.id),
            'cover': _webUrl(track.coverArt),
          },
      ],
    };
  }

  /// Null khi dữ liệu người khác gửi không dùng được.
  static RoomBotPlayback? fromJson(Object? json) {
    if (json is! Map) return null;
    final videoId = _videoId(json['video']);
    final botId = _text(json['id'], 80);
    if (videoId == null || botId.isEmpty) return null;
    final server = _text(json['server'], 120);
    final ms = json['ms'];
    final queue = [
      if (json['queue'] case final List raw)
        for (final item in raw.whereType<Map>().take(_maxQueue)) _track(item),
    ];
    final index = json['index'];
    return RoomBotPlayback(
      botId: botId,
      serverId: server.isEmpty ? null : server,
      name: _text(json['name'], 64),
      avatarUrl: _webUrl(json['avatar']),
      title: _text(json['title'], 300),
      videoId: videoId,
      position: ms is num
          ? Duration(milliseconds: ms.clamp(0, 86400000).toInt())
          : null,
      paused: json['paused'] == true,
      queue: queue,
      queueIndex: index is num && queue.isNotEmpty
          ? index.clamp(0, queue.length - 1).toInt()
          : 0,
    );
  }

  static TrackItem _track(Map raw) {
    final videoId = _videoId(raw['video']);
    return TrackItem(
      id: videoId == null ? '' : 'yt_$videoId',
      title: _text(raw['title'], 300),
      artist: _text(raw['artist'], 300),
      album: '',
      durationSecs: BigInt.zero,
      pathOrUrl: videoId == null ? '' : _watchUrl(videoId),
      coverArt: _webUrl(raw['cover']),
      source: TrackSource.youTube,
    );
  }

  static String? _videoId(Object? raw) =>
      raw is String ? YoutubeVideoResolver.extractVideoId(raw) : null;

  static String? _webUrl(Object? raw) =>
      raw is String && raw.startsWith('https://') && raw.length < 2000
      ? raw
      : null;

  static String _text(Object? raw, int most) {
    final text = raw is String ? raw.trim() : '';
    return text.length > most ? text.substring(0, most) : text;
  }
}

/// Thứ tự các lần đổi bot trong một phòng, để mọi máy dừng ở cùng trạng thái
/// dù hai người bấm gần như cùng lúc.
class RoomBotClock {
  RoomBotClock() : _self = math.Random.secure().nextInt(1 << 32);

  static const _maxRevision = 1 << 40;

  final int _self;
  int _revision = 0;
  int _author = 0;

  /// Đã có ai đổi bot trong phòng này chưa.
  bool get started => _revision > 0;

  Object get mark => (_revision, _author);

  Map<String, dynamic> toJson() => {'rev': _revision, 'by': _author};

  void advance() {
    _revision++;
    _author = _self;
  }

  void reset() {
    _revision = 0;
    _author = 0;
  }

  /// Nhận thay đổi của người khác. False khi máy này đã có bản mới hơn.
  bool accept(Object? revision, Object? author) {
    if (revision is! int || author is! int) return false;
    if (revision < 1 || revision > _maxRevision) return false;
    if (revision < _revision) return false;
    if (revision == _revision && author <= _author) return false;
    _revision = revision;
    _author = author;
    return true;
  }
}
