import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/src/rust/models.dart';

class AppleMusicChartsService {
  static final Map<String, List<TrackItem>> _cache = {};

  static String? _endpointForMood(String mood) {
    return switch (mood) {
      'US-UK' =>
        'https://rss.applemarketingtools.com/api/v2/us/music/most-played/25/songs.json',
      'V-Pop' =>
        'https://rss.applemarketingtools.com/api/v2/vn/music/most-played/25/songs.json',
      'UK Top 40' =>
        'https://rss.applemarketingtools.com/api/v2/gb/music/most-played/25/songs.json',
      'K-Pop' =>
        'https://rss.applemarketingtools.com/api/v2/kr/music/most-played/25/songs.json',
      'J-Pop' =>
        'https://rss.applemarketingtools.com/api/v2/jp/music/most-played/25/songs.json',
      'Pop Hits' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=14/json',
      'Rap / Hip-Hop' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=18/json',
      'R&B / Soul' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=15/json',
      'EDM' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=17/json',
      'Rock / Indie' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=20/json',
      'Ballad' =>
        'https://itunes.apple.com/vn/rss/topsongs/limit=25/genre=14/json',
      'Latin' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=12/json',
      'Acoustic' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=10/json',
      'Lo-fi Chill' =>
        'https://itunes.apple.com/us/rss/topsongs/limit=25/genre=7/json',
      _ => null,
    };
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
    final endpoint = _endpointForMood(mood);
    if (endpoint == null) return const [];

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(endpoint));
      req.headers.set('Accept', 'application/json');
      req.headers.set('User-Agent', 'SpytifyFerrum/0.1');
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return const [];
      final feed = decoded['feed'];
      if (feed is! Map) return const [];

      final parsed = <TrackItem>[];

      // 1) Apple Music Marketing Tools RSS v2 (feed.results)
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

      // 2) iTunes Genre Top Songs RSS (feed.entry)
      final entries = feed['entry'];
      if (parsed.isEmpty && entries is List) {
        for (final entry in entries) {
          if (entry is! Map) continue;
          final nameMap = entry['im:name'];
          final artistMap = entry['im:artist'];
          final title =
              (nameMap is Map ? nameMap['label'] as String? : null)?.trim() ??
              '';
          final artist =
              (artistMap is Map ? artistMap['label'] as String? : null)
                  ?.trim() ??
              '';
          if (title.isEmpty || artist.isEmpty) continue;

          String songId = '';
          final idObj = entry['id'];
          if (idObj is Map) {
            final attrs = idObj['attributes'];
            if (attrs is Map && attrs['im:id'] is String) {
              songId = (attrs['im:id'] as String).trim();
            }
          }

          String? artwork;
          final imgs = entry['im:image'];
          if (imgs is List && imgs.isNotEmpty) {
            final last = imgs.last;
            if (last is Map) {
              artwork = _upgradeArtwork(last['label'] as String?);
            }
          }

          parsed.add(
            TrackItem(
              id: 'am_${songId.isNotEmpty ? songId : '${title}_$artist'.hashCode}',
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
