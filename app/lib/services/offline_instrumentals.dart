import 'dart:io';

import 'package:spytify_ferrum/src/rust/lyrics.dart';
import 'package:spytify_ferrum/src/rust/models.dart';

/// Kết quả tải bản không lời của một bài.
enum InstrumentalDownload { saved, alreadySaved, notFound, failed }

/// Bản không lời đã tải về máy, kèm lời để hát được khi không có mạng.
class OfflineInstrumental {
  OfflineInstrumental({
    required this.original,
    required this.path,
    required this.songKey,
    this.sourceUrl,
    this.lyrics,
  });

  /// Bài có lời. Độ dài ở đây là độ dài thật, bản không lời dài gần bằng.
  final TrackItem original;
  final String path;

  /// Tên bài đã bỏ phần thừa, để nhận ra cùng bài từ nguồn khác.
  final String songKey;
  final String? sourceUrl;
  LyricsDataDto? lyrics;

  Map<String, dynamic> toJson(Map<String, dynamic> Function(TrackItem) track) {
    final words = lyrics;
    return {
      'original': track(original),
      'path': path,
      'songKey': songKey,
      'sourceUrl': sourceUrl,
      if (words != null)
        'lyrics': {
          'synced': words.synced,
          'plainText': words.plainText,
          'source': words.source,
          'lines': [
            for (final line in words.lines) [line.timeSecs, line.text],
          ],
        },
    };
  }

  static OfflineInstrumental? fromJson(
    Object? raw,
    TrackItem? Function(Object?) track,
  ) {
    if (raw is! Map) return null;
    final original = track(raw['original']);
    final path = raw['path'];
    if (original == null || path is! String || path.isEmpty) return null;
    return OfflineInstrumental(
      original: original,
      path: path,
      songKey: raw['songKey'] as String? ?? '',
      sourceUrl: raw['sourceUrl'] as String?,
      lyrics: switch (raw['lyrics']) {
        {
          'synced': final bool synced,
          'plainText': final String plainText,
          'source': final String source,
          'lines': final List lines,
        } =>
          LyricsDataDto(
            synced: synced,
            plainText: plainText,
            source: source,
            lines: [
              for (final line in lines)
                if (line case [final num at, final String text])
                  LyricLineDto(timeSecs: at.toDouble(), text: text),
            ],
          ),
        _ => null,
      },
    );
  }
}

class OfflineInstrumentals {
  final List<OfflineInstrumental> _items = [];

  List<OfflineInstrumental> get items => List.unmodifiable(_items);

  void add(OfflineInstrumental item) {
    _items
      ..removeWhere((old) => old.original.id == item.original.id)
      ..add(item);
  }

  /// Windows trả đường dẫn lúc `/` lúc `\` và không phân biệt hoa thường.
  static String pathKey(String path) =>
      path.replaceAll('\\', '/').toLowerCase();

  /// Bản không lời nằm ở đúng file này.
  OfflineInstrumental? at(String path) {
    if (path.isEmpty) return null;
    final key = pathKey(path);
    return _items.where((item) => pathKey(item.path) == key).lastOrNull;
  }

  /// Bản không lời của [track] mà file vẫn còn trên máy.
  OfflineInstrumental? find(
    TrackItem track, {
    required String songKey,
    String? sourceUrl,
  }) {
    bool same(OfflineInstrumental item) {
      final original = item.original;
      if (original.id == track.id) return true;
      if (sourceUrl != null && sourceUrl == item.sourceUrl) return true;
      if (songKey.isEmpty || songKey != item.songKey) return false;
      final secs = track.durationSecs.toInt();
      // Chưa biết độ dài thì không chắc là cùng bản thu, lời có thể lệch.
      if (secs <= 0 || (secs - original.durationSecs.toInt()).abs() > 3) {
        return false;
      }
      // Nhạc trong máy có khi chỉ có tên ca sĩ nằm trong tên file.
      final credits = '${track.title} ${track.artist}'.toLowerCase();
      final artist = original.artist.toLowerCase().trim();
      final other = track.artist.toLowerCase().trim();
      return credits.contains(artist) ||
          (other.isNotEmpty && artist.contains(other));
    }

    final direct = at(track.pathOrUrl);
    final match = direct ?? _items.where(same).lastOrNull;
    return match != null && File(match.path).existsSync() ? match : null;
  }
}
