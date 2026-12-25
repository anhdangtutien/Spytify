import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

/// Resolves real artist portrait URLs from Deezer and Apple Music/iTunes Search
/// APIs with in-memory caching and inflight deduplication.
class ArtistAvatarService {
  ArtistAvatarService._();

  static final Map<String, String?> _cache = {};
  static final Map<String, Future<String?>> _inflight = {};

  static String _cleanArtistName(String raw) {
    var name = raw.trim();
    name = name.replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ');
    name = name.replaceAll(RegExp(r'\s*\[[^\]]*\]\s*'), ' ');
    name = name.replaceAll(
      RegExp(
        r'\s*[-–|•]\s*(Topic|Official|VEVO|Music|Channel).*$',
        caseSensitive: false,
      ),
      '',
    );
    name = name.replaceAll(
      RegExp(
        r'\b(Official\s+YouTube|Official|VEVO|Topic)\b',
        caseSensitive: false,
      ),
      '',
    );
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    return name;
  }

  static String? cached(String artistName) {
    final key = _cleanArtistName(artistName).toLowerCase();
    return _cache[key];
  }

  static Future<String?> fetch(String artistName) {
    if (kIsWeb) return Future<String?>.value(null);
    final clean = _cleanArtistName(artistName);
    if (clean.length < 2) return Future<String?>.value(null);
    final key = clean.toLowerCase();
    if (_cache.containsKey(key)) return Future<String?>.value(_cache[key]);
    final existing = _inflight[key];
    if (existing != null) return existing;

    final future = _fetchUncached(clean)
        .then((url) {
          _cache[key] = url;
          _inflight.remove(key);
          return url;
        })
        .catchError((Object _) {
          _cache[key] = null;
          _inflight.remove(key);
          return null;
        });
    _inflight[key] = future;
    return future;
  }

  static Future<String?> _fetchUncached(String query) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final deezer = await _queryDeezer(client, query);
      if (deezer != null) return deezer;
      return await _queryItunes(client, query);
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> _queryDeezer(HttpClient client, String query) async {
    try {
      final uri = Uri.https('api.deezer.com', '/search/artist', {
        'q': query,
        'limit': '1',
      });
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final data = decoded['data'];
      if (data is! List || data.isEmpty) return null;
      final first = data.first;
      if (first is! Map) return null;
      for (final field in ['picture_xl', 'picture_big', 'picture_medium']) {
        final raw = first[field];
        if (raw is String && raw.startsWith('http')) {
          return raw;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> _queryItunes(HttpClient client, String query) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'entity': 'song',
        'limit': '1',
      });
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final results = decoded['results'];
      if (results is! List || results.isEmpty) return null;
      final first = results.first;
      if (first is! Map) return null;
      final art = first['artworkUrl100'];
      if (art is String && art.startsWith('http')) {
        return art.replaceAll('100x100bb', '600x600bb');
      }
    } catch (_) {}
    return null;
  }
}
