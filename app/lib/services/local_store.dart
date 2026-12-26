import 'dart:convert';

import 'package:spytify_ferrum/src/rust/api.dart' as rust;

/// Dữ liệu JSON nhỏ của app. Lõi Rust giữ trong SQLite, xem
/// `core/src/local_store.rs`.
class LocalStore {
  LocalStore({required this.load, required this.save});

  LocalStore.rust()
    : this(
        load: (name) => rust.localDataLoad(name: name),
        save: (name, json) => rust.localDataSave(name: name, json: json),
      );

  /// Chỉ giữ trong bộ nhớ, dùng khi không có lõi Rust.
  LocalStore.memory() : this(load: (_) => null, save: (_, _) async {});

  final String? Function(String name) load;
  final Future<void> Function(String name, String json) save;

  /// Bản mới nhất của những mục đã ghi, kể cả khi lượt ghi chưa xong.
  final Map<String, String> _latest = {};

  /// Mục đang có dữ liệu mà không đọc được, ghi vào là mất dữ liệu đó.
  final Set<String> _unreadable = {};
  Future<void> _writes = Future.value();

  Object? read(String name) {
    final String? json;
    try {
      json = _latest[name] ?? load(name);
      _unreadable.remove(name);
    } catch (_) {
      _unreadable.add(name);
      return null;
    }
    if (json == null) return null;
    try {
      return jsonDecode(json);
    } on FormatException {
      return null;
    }
  }

  /// Các lượt ghi chạy lần lượt nên bản mới luôn nằm sau bản cũ.
  Future<void> write(String name, Object value) {
    if (_unreadable.contains(name)) return Future.value();
    final json = _latest[name] = jsonEncode(value);
    return _writes = _writes.then((_) => save(name, json)).catchError((_) {});
  }
}
