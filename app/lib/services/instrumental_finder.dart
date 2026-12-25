import 'package:spytify_ferrum/src/rust/models.dart';

final _marker = RegExp(
  r'karaoke|instrumental|\bbeat\b|không lời|backing track|off vocal',
);

/// Các bản đổi tông, đổi nhịp hoặc phối lại: hát theo lời gốc sẽ lệch.
final _altered = RegExp(
  r'slowed|sped|nightcore|reverb|remix|mashup|8d|piano|guitar|violin|sax|'
  r'acoustic|cover|live|tour|remake|orchestra|epic|lo-?fi|type beat|solo|'
  r't[oô]ne? n[ữu]|h[ạa] t[oô]n|higher|lower|male|part only|(?<!no )guide melody|'
  r'\b[0-9.]+x\b',
);

final _separators = RegExp(r'\s+[-–—|]\s+');
final _brackets = RegExp(r'[(\[][^)\]]*[)\]]');
final _channelNoise = RegExp(r'\s*(- topic|vevo|official)\s*');
final _artistSplit = RegExp(r'\s*(?:,|&|\bx\b|\bft\.?|\bfeat\.?)\s*');

String _key(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Chọn bản không lời khớp nhất với bài đang phát, hoặc `null` nếu không có.
///
/// Độ dài phải gần bằng bản gốc, vì lời đồng bộ được căn theo bản gốc.
SearchResultItem? findInstrumental(
  List<SearchResultItem> candidates, {
  required String title,
  required String artist,
  required int durationSecs,
}) {
  if (durationSecs <= 0) return null;
  final artists = artist
      .toLowerCase()
      .replaceAll(_channelNoise, ' ')
      .split(_artistSplit)
      .map(_key)
      .where((name) => name.isNotEmpty)
      .toList();
  // Tên trên YouTube thường là "Nghệ sĩ - Tên bài (Official Video)".
  final parts = title
      .replaceAll(_brackets, ' ')
      .split(_separators)
      .map(_key)
      .where((part) => part.isNotEmpty && !artists.contains(part));
  if (artists.isEmpty || parts.isEmpty) return null;
  final wanted = parts.first;
  final lowerTitle = title.toLowerCase();

  SearchResultItem? best;
  var bestScore = 1 << 30;
  for (final item in candidates) {
    final name = item.title.toLowerCase();
    final gap = (item.durationSecs.toInt() - durationSecs).abs();
    if (gap > 3 || !_marker.hasMatch(name)) continue;
    if (_altered
        .allMatches(name)
        .any((match) => !lowerTitle.contains(match[0]!))) {
      continue;
    }
    if (!_key(name).contains(wanted)) continue;
    final credits = _key('$name ${item.artist}');
    if (!artists.any(credits.contains)) continue;

    var score = gap * 10;
    if (!name.contains('instrumental') && !name.contains('beat gốc')) {
      score += 5;
    }
    if (name.contains('vocal') || name.contains('có bè')) score += 3;
    if (score < bestScore) {
      best = item;
      bestScore = score;
    }
  }
  return best;
}
