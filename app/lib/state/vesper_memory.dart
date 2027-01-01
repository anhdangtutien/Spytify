import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:spytify_ferrum/services/local_store.dart';

/// Điều Vesper vừa biết thêm từ một tin nhắn.
typedef VesperLearned = ({
  String? name,
  List<String> likes,
  List<String> dislikes,
  List<String> forgotten,
});

/// Sổ nhớ của Vesper về người dùng. Chỉ nằm trên máy này, mỗi tài khoản một sổ.
class VesperMemory extends ChangeNotifier {
  VesperMemory({required this.store, required this.account});

  final LocalStore store;
  final String Function() account;

  /// Nhiều hơn thì bỏ mục cũ nhất, để mỗi tin không tốn thêm nhiều token.
  static const maxItems = 12;
  static const maxChars = 40;
  static const _maxShared = 500;

  String? _loadedFor;
  String _name = '';
  List<String> _likes = [];
  List<String> _dislikes = [];
  bool _remember = true;
  bool? _taste;
  bool? _share;
  List<String> _shared = [];

  void _load() {
    final who = account();
    if (_loadedFor == who) return;
    _loadedFor = who;
    final raw = store.read('vesper_memory_$who');
    final data = raw is Map ? raw : const {};
    List<String> list(String key) => [
      if (data[key] case final List items) ...items.whereType<String>(),
    ];
    _name = data['name'] is String ? data['name'] as String : '';
    _likes = list('likes');
    _dislikes = list('dislikes');
    _remember = data['remember'] != false;
    _taste = data['taste'] is bool ? data['taste'] as bool : null;
    _share = data['share'] is bool ? data['share'] as bool : null;
    _shared = list('shared');
  }

  void _save() {
    store.write('vesper_memory_$_loadedFor', {
      'name': _name,
      'likes': _likes,
      'dislikes': _dislikes,
      'remember': _remember,
      'taste': ?_taste,
      'share': ?_share,
      'shared': _shared,
    });
    notifyListeners();
  }

  void _edit(void Function() change) {
    _load();
    change();
    _save();
  }

  String get name {
    _load();
    return _name;
  }

  set name(String value) => _edit(() => _name = _clean(value));

  List<String> get likes {
    _load();
    return List.unmodifiable(_likes);
  }

  List<String> get dislikes {
    _load();
    return List.unmodifiable(_dislikes);
  }

  /// Tắt thì Vesper không ghi thêm và cũng không dùng sổ.
  bool get remember {
    _load();
    return _remember;
  }

  set remember(bool value) => _edit(() => _remember = value);

  /// Cho Vesper biết nghệ sĩ hay nghe và các album. Null khi chưa hỏi.
  bool? get taste {
    _load();
    return _taste;
  }

  set taste(bool? value) => _edit(() => _taste = value);

  /// Chia sẻ đoạn chat khi chấm câu trả lời. Null khi chưa hỏi.
  bool? get share {
    _load();
    return _share;
  }

  set share(bool? value) => _edit(() => _share = value);

  /// Mã các đoạn chat đã chia sẻ, để xóa lại được.
  List<String> get shared {
    _load();
    return List.unmodifiable(_shared);
  }

  void addShared(String id) => _edit(() {
    if (_shared.contains(id)) return;
    _shared.add(id);
    if (_shared.length > _maxShared) _shared.removeAt(0);
  });

  void dropShared(Iterable<String> ids) =>
      _edit(() => ids.toList().forEach(_shared.remove));

  bool get isEmpty => name.isEmpty && likes.isEmpty && dislikes.isEmpty;

  static String _clean(String raw) => raw
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .characters
      .take(maxChars)
      .toString();

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  /// Ghi một mục vào danh sách thích hoặc không thích, bỏ nó khỏi danh sách kia.
  /// Trả về false khi đã có sẵn hoặc trống.
  bool _put(String raw, {required bool liked}) {
    final item = _clean(raw);
    final (to, from) = liked ? (_likes, _dislikes) : (_dislikes, _likes);
    if (item.isEmpty || to.any((i) => _same(i, item))) return false;
    from.removeWhere((i) => _same(i, item));
    to.add(item);
    if (to.length > maxItems) to.removeAt(0);
    return true;
  }

  void add(String item, {required bool liked}) =>
      _edit(() => _put(item, liked: liked));

  /// Sửa chữ của một mục, giữ nguyên chỗ trong danh sách.
  void rename(String item, String to, {required bool liked}) => _edit(() {
    final next = _clean(to);
    final list = liked ? _likes : _dislikes;
    final at = list.indexWhere((i) => _same(i, item));
    if (next.isEmpty || at < 0) return;
    list[at] = next;
    for (final other in [_likes, _dislikes]) {
      var index = 0;
      other.removeWhere((i) {
        final kept = identical(other, list) && index++ == at;
        return !kept && _same(i, next);
      });
    }
  });

  void remove(String item) => _edit(() {
    _likes.removeWhere((i) => _same(i, item));
    _dislikes.removeWhere((i) => _same(i, item));
  });

  /// Xóa những gì Vesper nhớ, giữ các lựa chọn bật tắt.
  void erase() => _edit(() {
    _name = '';
    _likes = [];
    _dislikes = [];
  });

  /// Ghi điều máy chủ báo lại. Trả về phần thật sự mới, null khi không có gì mới.
  VesperLearned? learn(Object? raw) {
    if (raw is! Map || !remember) return null;
    Iterable<String> list(String key) =>
        raw[key] is List ? (raw[key] as List).whereType<String>() : const [];
    final before = (_name, [..._likes], [..._dislikes]);
    final forgotten = <String>[];
    for (final item in list('forget')) {
      final gone = _clean(item);
      final had = [_name, ..._likes, ..._dislikes].any((i) => _same(i, gone));
      if (gone.isEmpty || !had) continue;
      forgotten.add(gone);
      if (_same(_name, gone)) _name = '';
      _likes.removeWhere((i) => _same(i, gone));
      _dislikes.removeWhere((i) => _same(i, gone));
    }
    final name = raw['name'] is String ? _clean(raw['name'] as String) : '';
    final newName = name.isNotEmpty && name != _name;
    if (newName) _name = name;
    final liked = [
      for (final i in list('likes'))
        if (_put(i, liked: true)) _clean(i),
    ];
    final disliked = [
      for (final i in list('dislikes'))
        if (_put(i, liked: false)) _clean(i),
    ];
    final changed =
        before.$1 != _name ||
        !listEquals(before.$2, _likes) ||
        !listEquals(before.$3, _dislikes);
    if (changed) _save();
    if (!newName && liked.isEmpty && disliked.isEmpty && forgotten.isEmpty) {
      return null;
    }
    return (
      name: newName ? name : null,
      likes: liked,
      dislikes: disliked,
      forgotten: forgotten,
    );
  }

  /// Phần gửi kèm tin nhắn.
  Map<String, dynamic> toRequest() => !remember
      ? const {}
      : {
          'remember': true,
          'known': {'name': name, 'likes': likes, 'dislikes': dislikes},
        };
}
