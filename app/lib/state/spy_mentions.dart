import 'package:spytify_ferrum/state/ferrum_controller.dart' show SpyJamMember;

/// Một chỗ nhắc tên trong tin nhắn. [member] trống nghĩa là `@everyone`.
typedef SpyMention = ({int start, int end, SpyJamMember? member});

const _everyone = 'everyone';

final _token = RegExp(
  r'(?<![\p{L}\p{N}_.@])@([\p{L}\p{N}_.\-]+)',
  unicode: true,
);
final _trailingMark = RegExp(r'[._\-]$');

/// Các chỗ nhắc tên trong [text], chỉ tính người có trong [members].
List<SpyMention> findSpyMentions(
  String text,
  Iterable<SpyJamMember> members, {
  bool everyone = false,
}) {
  if (!text.contains('@')) return const [];
  final byHandle = {for (final m in members) m.username.toLowerCase(): m};
  final found = <SpyMention>[];
  for (final match in _token.allMatches(text)) {
    var handle = match.group(1)!.toLowerCase();
    // "@an." ở cuối câu vẫn là nhắc an.
    while (!byHandle.containsKey(handle) &&
        handle != _everyone &&
        _trailingMark.hasMatch(handle)) {
      handle = handle.substring(0, handle.length - 1);
    }
    final isEveryone = handle == _everyone;
    if (isEveryone ? !everyone : !byHandle.containsKey(handle)) continue;
    found.add((
      start: match.start,
      end: match.start + 1 + handle.length,
      member: isEveryone ? null : byHandle[handle],
    ));
  }
  return found;
}

/// Phần `@...` đang gõ ngay trước con trỏ.
({int start, String query})? spyMentionBeingTyped(String text, int caret) {
  if (caret < 0 || caret > text.length) return null;
  final match = RegExp(r'(?:^|[\s(])@([^\s@]*)$')
      .firstMatch(text.substring(0, caret));
  if (match == null) return null;
  final query = match.group(1)!;
  return (start: caret - query.length - 1, query: query);
}

/// Người hợp với [query], tên bắt đầu bằng chữ đã gõ đứng trước, rồi tới người
/// đang trực tuyến.
List<SpyJamMember> spyMentionMatches(
  String query,
  Iterable<SpyJamMember> members, {
  int limit = 30,
}) {
  final typed = _plain(query);
  int? rank(SpyJamMember m) {
    final names = [_plain(m.username), _plain(m.displayName)];
    if (names.any((n) => n.startsWith(typed))) return m.isOnline ? 0 : 1;
    if (names.any((n) => n.contains(typed))) return m.isOnline ? 2 : 3;
    return null;
  }

  final ranked = <List<SpyJamMember>>[[], [], [], []];
  for (final m in members) {
    if (m.username.isEmpty) continue;
    if (rank(m) case final at?) ranked[at].add(m);
  }
  return ranked.expand((m) => m).take(limit).toList();
}

bool spyMentionMatchesEveryone(String query) =>
    _everyone.startsWith(query.toLowerCase());

const _accents = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậ',
  'd': 'đ',
  'e': 'èéẻẽẹêềếểễệ',
  'i': 'ìíỉĩị',
  'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự',
  'y': 'ỳýỷỹỵ',
};
final _plainLetters = {
  for (final MapEntry(:key, :value) in _accents.entries)
    for (final letter in value.split('')) letter: key,
};

/// Bỏ dấu để gõ "cao" vẫn ra "Cáo".
String _plain(String text) =>
    text.toLowerCase().split('').map((ch) => _plainLetters[ch] ?? ch).join();
