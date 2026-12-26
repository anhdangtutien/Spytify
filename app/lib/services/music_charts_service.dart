import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/src/rust/models.dart';

class MusicChartsService {
  static final Map<String, List<TrackItem>> _cache = {};

  /// Quốc gia của các mục lấy theo bảng xếp hạng từng nước.
  static String? _countryForMood(String mood) => switch (mood) {
    'US-UK' => 'us',
    'UK Top 40' => 'gb',
    'V-Pop' => 'vn',
    _ => null,
  };

  /// Danh sách theo thể loại của Deezer.
  static String? _deezerForMood(String mood) {
    String chart(int genre) => 'chart/$genre/tracks?limit=25';
    String playlist(int id) => 'playlist/$id/tracks?limit=50';
    final path = switch (mood) {
      'Pop Hits' => chart(132),
      'Rap / Hip-Hop' => chart(116),
      'R&B / Soul' => chart(165),
      'EDM' => chart(113),
      'Rock / Indie' => chart(152),
      // Deezer không có bảng cho các loại này, hoặc bảng lẫn thể loại khác,
      // nên dùng danh sách do biên tập viên Deezer chọn.
      'K-Pop' => playlist(4096400722),
      'J-Pop' => playlist(6049895724),
      'Latin' => playlist(178699142),
      'Acoustic' => playlist(9346933942),
      'Lo-fi Chill' => playlist(3338949242),
      'Ballad' => playlist(8963847442),
      _ => null,
    };
    return path == null ? null : 'https://api.deezer.com/$path';
  }

  /// Chữ chỉ tiếng Việt mới có. Bỏ qua á, ê, õ... vì tiếng Pháp, Bồ cũng dùng.
  static final _vietnameseLetters = RegExp(
    '[ăđĩũơưẠ-ỹ]',
    caseSensitive: false,
    unicode: true,
  );

  /// Bảng của Việt Nam lẫn cả K-Pop và nhạc Âu Mỹ. Giữ bài có tên hoặc ca sĩ
  /// viết bằng tiếng Việt, và bài khác của chính những ca sĩ đó.
  static List<TrackItem> keepVietnamese(List<TrackItem> tracks) {
    bool written(TrackItem t) =>
        _vietnameseLetters.hasMatch('${t.title} ${t.artist}');
    final artists = {
      for (final t in tracks)
        if (written(t)) t.artist.toLowerCase(),
    };
    return [
      for (final t in tracks)
        if (artists.contains(t.artist.toLowerCase())) t,
    ];
  }

  /// Đọc danh sách bài của Deezer, bài được nghe nhiều đứng trước.
  static List<TrackItem> parseDeezer(Object? decoded, String mood) {
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return const [];
    final entries = data.whereType<Map>().toList();
    if (mood == 'Ballad') {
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

  static TrackItem _appleTrack(
    String mood, {
    required String id,
    required String title,
    required String artist,
    String? artwork,
  }) => TrackItem(
    id: 'am_${id.isNotEmpty ? id : '${title}_$artist'.hashCode}',
    title: title,
    artist: artist,
    album: mood,
    durationSecs: BigInt.from(210),
    pathOrUrl: 'am_resolve:$title $artist',
    coverArt: _upgradeArtwork(artwork),
    source: TrackSource.youTube,
  );

  /// Bảng nghe nhiều của Apple Music.
  static List<TrackItem> parseAppleMusic(Object? decoded, String mood) {
    final feed = decoded is Map ? decoded['feed'] : null;
    final results = feed is Map ? feed['results'] : null;
    if (results is! List) return const [];
    return [
      for (final entry in results)
        if (entry case {
          'name': final String title,
          'artistName': final String artist,
        })
          _appleTrack(
            mood,
            id: '${entry['id'] ?? ''}',
            title: title.trim(),
            artist: artist.trim(),
            artwork: entry['artworkUrl100'] as String?,
          ),
    ];
  }

  /// Bảng bán chạy của iTunes, dùng khi không lấy được bảng Apple Music.
  static List<TrackItem> parseItunes(Object? decoded, String mood) {
    final feed = decoded is Map ? decoded['feed'] : null;
    final entries = feed is Map ? feed['entry'] : null;
    if (entries is! List) return const [];
    return [
      for (final entry in entries)
        if (entry case {
          'im:name': {'label': final String title},
          'im:artist': {'label': final String artist},
        })
          _appleTrack(
            mood,
            id: switch (entry['id']) {
              {'attributes': {'im:id': final String id}} => id,
              _ => '',
            },
            title: title.trim(),
            artist: artist.trim(),
            artwork: switch (entry['im:image']) {
              [..., {'label': final String url}] => url,
              _ => null,
            },
          ),
    ];
  }

  static Future<Object?> _getJson(HttpClient client, String url) async {
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('Accept', 'application/json');
      req.headers.set('User-Agent', 'Spytify');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      return jsonDecode(
        await resp
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 12)),
      );
    } catch (_) {
      return null;
    }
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
    final country = _countryForMood(mood);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      var tracks = const <TrackItem>[];
      if (deezer != null) {
        tracks = parseDeezer(await _getJson(client, deezer), mood);
      } else if (country != null) {
        List<TrackItem> clean(List<TrackItem> all) =>
            mood == 'V-Pop' ? keepVietnamese(all) : all;
        tracks = clean(
          parseAppleMusic(
            await _getJson(
              client,
              'https://rss.applemarketingtools.com/api/v2/$country/music/most-played/100/songs.json',
            ),
            mood,
          ),
        );
        if (tracks.length < 10) {
          final itunes = clean(
            parseItunes(
              await _getJson(
                client,
                'https://itunes.apple.com/$country/rss/topsongs/limit=100/json',
              ),
              mood,
            ),
          );
          if (itunes.length > tracks.length) tracks = itunes;
        }
      }
      if (tracks.isNotEmpty) _cache[mood] = tracks;
      return tracks;
    } finally {
      client.close(force: true);
    }
  }
}
