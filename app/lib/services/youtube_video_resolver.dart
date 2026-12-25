import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/sources/youtube_video.dart';

class YoutubeVideoResolver {
  YoutubeVideoResolver._();

  static const String userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  static final RegExp _idRe = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static String? extractVideoId(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('yt_')) {
      trimmed = trimmed.substring(3);
    }
    if (_idRe.hasMatch(trimmed)) return trimmed;

    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      final host = uri.host.toLowerCase();
      final isYtHost =
          host.contains('youtube.com') ||
          host.contains('youtu.be') ||
          host.contains('ytimg.com') ||
          host.contains('youtube-nocookie.com');
      if (isYtHost) {
        final v = uri.queryParameters['v'];
        if (v != null && _idRe.hasMatch(v)) return v;
        final segs = uri.pathSegments;
        for (var i = 0; i < segs.length; i++) {
          if ((segs[i] == 'vi' || segs[i] == 'vi_webp') &&
              i + 1 < segs.length &&
              _idRe.hasMatch(segs[i + 1])) {
            return segs[i + 1];
          }
          if (_idRe.hasMatch(segs[i])) return segs[i];
        }
      }
    }
    return null;
  }

  /// Lõi Rust hỏi YouTube, phần này chỉ đổi lỗi thành `null` cho màn video.
  static Future<String?> resolveMp4DownloadUrl(
    String rawIdOrUrl, {
    int maxHeight = 720,
  }) async {
    final videoId = extractVideoId(rawIdOrUrl);
    if (videoId == null) return null;
    try {
      return await rust.youtubeMp4Url(videoId: videoId, maxHeight: maxHeight);
    } catch (_) {
      return null;
    }
  }

  static Future<YoutubeVideoStreamsDto?> resolveVideoStreams(
    String rawIdOrUrl,
  ) async {
    final videoId = extractVideoId(rawIdOrUrl);
    if (videoId == null) return null;
    try {
      return await rust.youtubeVideoStreams(videoId: videoId);
    } catch (_) {
      return null;
    }
  }
}
