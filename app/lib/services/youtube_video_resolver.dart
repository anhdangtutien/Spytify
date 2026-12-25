import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef YoutubeVideoStreams = ({String? mp4Url, String? hlsUrl});

class YoutubeVideoResolver {
  YoutubeVideoResolver._();

  static const String userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  static final Map<String, ({YoutubeVideoStreams streams, DateTime expiresAt})>
  _cache = {};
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

  static Future<String?> resolveVideoUrl(String rawIdOrUrl) async {
    final streams = await resolveVideoStreams(rawIdOrUrl);
    return streams?.mp4Url ?? streams?.hlsUrl;
  }

  static Future<String?> resolveMp4DownloadUrl(
    String rawIdOrUrl, {
    int maxHeight = 720,
  }) async {
    final videoId = extractVideoId(rawIdOrUrl);
    if (videoId == null) return null;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final uri = Uri.parse(
        'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
      );
      final req = await client.postUrl(uri);
      req.headers.set('Content-Type', 'application/json');
      req.headers.set('User-Agent', userAgent);
      req.headers.set('X-Youtube-Client-Name', '101');
      req.headers.set('X-Youtube-Client-Version', '1.02');
      req.headers.set('Origin', 'https://www.youtube.com');

      final body = jsonEncode({
        'context': {
          'client': {
            'clientName': 'VISIONOS',
            'clientVersion': '1.02',
            'deviceMake': 'Apple',
            'deviceModel': 'RealityDevice17,1',
            'userAgent': userAgent,
            'osName': 'visionOS',
            'osVersion': '26.5.23O471',
            'hl': 'en',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
          },
        },
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
      });
      req.add(utf8.encode(body));

      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final text = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return null;
      final streaming = decoded['streamingData'];
      if (streaming is! Map<String, dynamic>) return null;

      String? bestMuxed;
      var bestMuxedH = 0;
      final formats = streaming['formats'];
      if (formats is List) {
        for (final entry in formats) {
          if (entry is! Map<String, dynamic>) continue;
          final url = entry['url']?.toString() ?? '';
          final mime = entry['mimeType']?.toString() ?? '';
          final h = (entry['height'] as num?)?.toInt() ?? 0;
          if (url.isNotEmpty &&
              mime.contains('mp4') &&
              h <= maxHeight &&
              h >= bestMuxedH) {
            bestMuxed = url;
            bestMuxedH = h;
          }
        }
      }
      if (bestMuxed != null && bestMuxedH >= 360) return bestMuxed;

      String? bestAdaptive;
      var bestAdaptiveH = 0;
      String? fallbackMp4;
      final adaptive = streaming['adaptiveFormats'];
      if (adaptive is List) {
        for (final entry in adaptive) {
          if (entry is! Map<String, dynamic>) continue;
          final url = entry['url']?.toString() ?? '';
          final mime = entry['mimeType']?.toString() ?? '';
          final h = (entry['height'] as num?)?.toInt() ?? 0;
          if (url.isEmpty || !mime.startsWith('video/mp4')) continue;
          if (mime.contains('avc1') && h <= maxHeight && h >= bestAdaptiveH) {
            bestAdaptive = url;
            bestAdaptiveH = h;
          }
          fallbackMp4 ??= url;
        }
      }
      return bestAdaptive ?? bestMuxed ?? fallbackMp4;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<YoutubeVideoStreams?> resolveVideoStreams(
    String rawIdOrUrl,
  ) async {
    final videoId = extractVideoId(rawIdOrUrl);
    if (videoId == null) return null;

    final now = DateTime.now();
    final cached = _cache[videoId];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.streams;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final uri = Uri.parse(
        'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
      );
      final req = await client.postUrl(uri);
      req.headers.set('Content-Type', 'application/json');
      req.headers.set('User-Agent', userAgent);
      req.headers.set('X-Youtube-Client-Name', '101');
      req.headers.set('X-Youtube-Client-Version', '1.02');
      req.headers.set('Origin', 'https://www.youtube.com');

      final body = jsonEncode({
        'context': {
          'client': {
            'clientName': 'VISIONOS',
            'clientVersion': '1.02',
            'deviceMake': 'Apple',
            'deviceModel': 'RealityDevice17,1',
            'userAgent': userAgent,
            'osName': 'visionOS',
            'osVersion': '26.5.23O471',
            'hl': 'en',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
          },
        },
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
      });
      req.add(utf8.encode(body));

      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final text = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return null;

      final playability = decoded['playabilityStatus'];
      if (playability is Map<String, dynamic> &&
          playability['status'] != 'OK') {
        return null;
      }

      final streaming = decoded['streamingData'];
      if (streaming is! Map<String, dynamic>) return null;

      final streams = _pickStreams(streaming);
      if ((streams.mp4Url != null && streams.mp4Url!.isNotEmpty) ||
          (streams.hlsUrl != null && streams.hlsUrl!.isNotEmpty)) {
        _cache[videoId] = (
          streams: streams,
          expiresAt: now.add(const Duration(minutes: 30)),
        );
        return streams;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static YoutubeVideoStreams _pickStreams(Map<String, dynamic> streaming) {
    String? mp4Url;
    final adaptive = streaming['adaptiveFormats'];
    if (adaptive is List) {
      String? bestAvc;
      var bestAvcHeight = 0;
      String? fallbackMp4;

      for (final entry in adaptive) {
        if (entry is! Map<String, dynamic>) continue;
        final url = entry['url']?.toString() ?? '';
        if (url.isEmpty) continue;
        final mime = entry['mimeType']?.toString() ?? '';
        if (!mime.startsWith('video/mp4')) continue;
        final height = (entry['height'] as num?)?.toInt() ?? 0;

        if (mime.contains('avc1') && height <= 720 && height >= bestAvcHeight) {
          bestAvc = url;
          bestAvcHeight = height;
        }
        fallbackMp4 ??= url;
      }
      mp4Url = bestAvc ?? fallbackMp4;
    }

    if (mp4Url == null) {
      final formats = streaming['formats'];
      if (formats is List) {
        for (final entry in formats) {
          if (entry is! Map<String, dynamic>) continue;
          final url = entry['url']?.toString() ?? '';
          if (url.isEmpty) continue;
          final mime = entry['mimeType']?.toString() ?? '';
          if (mime.contains('mp4')) {
            mp4Url = url;
            break;
          }
        }
      }
    }

    final rawHls = streaming['hlsManifestUrl']?.toString();
    final hlsUrl = (rawHls != null && rawHls.isNotEmpty) ? rawHls : null;
    return (mp4Url: mp4Url, hlsUrl: hlsUrl);
  }
}
