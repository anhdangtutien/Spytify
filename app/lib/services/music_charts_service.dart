import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/src/rust/models.dart';

class MusicChartsService {
  static final Map<String, List<TrackItem>> _cache = {};

  static String? _endpointForMood(String mood) {
    return switch (mood) {
      'US-UK' => 'https://rss.applemarketingtools.com/api/v2/us/music/most-played/25/songs.json',
      'V-Pop' => 'https://rss.applemarketingtools.com/api/v2/vn/music/most-played/25/songs.json',
      'UK Top 40' => 'https://rss.applemarketingtools.com/api/v2/gb/music/most-played/25/songs.json',
      'K-Pop' => 'https://rss.applemarketingtools.com/api/v2/kr/music/most-played/25/songs.json',
      'J-Pop' => 'https://rss.applemarketingtools.com/api/v2/jp/music/most-played/25/songs.json',
      _ => null,
    };
  }

  /// Bảng xếp hạng theo thể loại của Deezer. Apple chỉ có bảng theo quốc gia.
  static String? _deezerForMood(String mood) {
    String chart(int genre) => 'chart/$genre/tracks?limit=25';
    final path = switch (mood) {
      'Pop Hits' => chart(132),
      'Rap / Hip-Hop' => chart(116),
      'R&B / Soul' => chart(165),
      'EDM' => chart(113),
      'Rock / Indie' => chart(152),
      'Latin' => chart(197),
      'Acoustic' => chart(466),
      // Deezer không có bảng cho hai loại này nên dùng danh sách tuyển chọn.
      'Lo-fi Chill' => 'playlist/691521045/tracks?limit=50',
      'Ballad' => 'playlist/8963847442/tracks?limit=50',
      _ => null,
    };
    return path == null ? null : 'https://api.deezer.com/$path';
  }

  /// Đọc danh sách bài của Deezer, bài được nghe nhiều đứng trước.
  static List<TrackItem> parseDeezer(Object? decoded, String mood) {
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return const [];
    final entries = data.whereType<Map>().toList();
    if (mood == 'Lo-fi Chill' || mood == 'Ballad') {
      int rank(Map entry) => (entry['rank'] as num?)?.toInt() ?? 0;
      entries.sort((a, b) => rank(b).compareTo(rank(a)));
    }
    final seen = <String>{};
    return [
      for (final entry in entries)
        if ((entry['title'], entry['artist'], entry['album'])
            case (final String title, final Map artist, final Object? album)
            when artist['name'] is String &&
                seen.add('$title ${artist['name']}'.toLowerCase()))
          TrackItem(
            id: 'dz_${entry['id']}',
            title: title,
            artist: artist['name'] as String,
            album: mood,
            durationSecs: BigInt.from((entry['duration'] as num?) ?? 210),
            pathOrUrl: 'am_resolve:$title ${artist['name']}',
            coverArt: album is Map ? album['cover_big'] as String? : null,
            source: TrackSource.youTube,
          ),
    ];
  }

  static String? _upgradeArtwork(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return null;
    }
    return trimmed.replaceAll(
      RegExp(r'/\d+x\d+(bb)?\.(jpg|png|webp)'),
      '/600x600bb.jpg',
    );
  }

  static Future<List<TrackItem>> fetchChart(
    String mood, {
    bool force = false,
  }) async {
    if (!force) {
      final cached = _cache[mood];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final deezer = _deezerForMood(mood);
    final endpoint = deezer ?? _endpointForMood(mood);
    if (endpoint == null) return const [];

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(endpoint));
      req.headers.set('Accept', 'application/json');
      req.headers.set('User-Agent', 'Spytify');
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (deezer != null) {
        final tracks = parseDeezer(decoded, mood);
        if (tracks.isNotEmpty) _cache[mood] = tracks;
        return tracks;
      }
      if (decoded is! Map) return const [];
      final feed = decoded['feed'];
      if (feed is! Map) return const [];

      final parsed = <TrackItem>[];

      final results = feed['results'];
      if (results is List) {
        for (final entry in results) {
          if (entry is! Map) continue;
          final id = (entry['id'] as String?)?.trim() ?? '';
          final title = (entry['name'] as String?)?.trim() ?? '';
          final artist = (entry['artistName'] as String?)?.trim() ?? '';
          if (title.isEmpty || artist.isEmpty) continue;
          final artwork = _upgradeArtwork(entry['artworkUrl100'] as String?);
          parsed.add(
            TrackItem(
              id: 'am_${id.isNotEmpty ? id : '${title}_$artist'.hashCode}',
              title: title,
              artist: artist,
              album: mood,
              durationSecs: BigInt.from(210),
              pathOrUrl: 'am_resolve:$title $artist',
              coverArt: artwork,
              source: TrackSource.youTube,
            ),
          );
        }
      }

      if (parsed.isNotEmpty) {
        _cache[mood] = parsed;
      }
      return parsed;
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }
}
