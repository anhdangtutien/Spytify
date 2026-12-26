import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';

/// Bản sao của [message] với vài phần được thay.
SpyJamMessageDto copySpyMessage(
  SpyJamMessageDto message, {
  String? id,
  String? body,
  String? createdAt,
  String? editedAt,
  ValueGetter<String?>? pinnedAt,
}) => SpyJamMessageDto(
  id: id ?? message.id,
  channelId: message.channelId,
  senderName: message.senderName,
  body: body ?? message.body,
  replyToId: message.replyToId,
  replyPreview: message.replyPreview,
  reactions: message.reactions,
  sharedAlbumTitle: message.sharedAlbumTitle,
  sharedAlbumCount: message.sharedAlbumCount,
  imageUrl: message.imageUrl,
  createdAt: createdAt ?? message.createdAt,
  senderId: message.senderId,
  pinnedAt: pinnedAt == null ? message.pinnedAt : pinnedAt(),
  editedAt: editedAt ?? message.editedAt,
);

bool _sameMessage(SpyJamMessageDto a, SpyJamMessageDto b) =>
    a.id == b.id &&
    a.body == b.body &&
    a.senderName == b.senderName &&
    a.pinnedAt == b.pinnedAt &&
    a.editedAt == b.editedAt &&
    a.imageUrl == b.imageUrl &&
    listEquals(a.reactions, b.reactions);

/// Tin nhắn của các kênh Spy Jam đã mở.
///
/// Danh sách trên máy chủ được tải lại vài giây một lần, nên phần này lo việc
/// một lượt tải cũ không xóa mất tin vừa gửi hoặc trả lại nội dung trước khi
/// sửa, và giữ những tin chỉ có trên máy này như câu trả lời của bot.
class SpyChatStore {
  SpyChatStore({required this.fetch, required this.onChanged});

  final Future<List<SpyJamMessageDto>> Function(String key) fetch;

  /// Gọi khi tin của một kênh đổi sau một lượt tải.
  final void Function(String key) onChanged;

  static const _maxLocal = 50;

  final Map<String, List<SpyJamMessageDto>> _messages = {};

  /// Tin không có trên máy chủ, cùng id của tin đứng ngay trước nó.
  final Map<String, List<({SpyJamMessageDto message, String? after})>> _local =
      {};
  final Map<String, int> _writing = {};
  final Map<String, int> _version = {};
  int _session = 0;

  bool contains(String key) => _messages.containsKey(key);

  List<SpyJamMessageDto> operator [](String key) => _messages[key] ?? const [];

  void operator []=(String key, List<SpyJamMessageDto> messages) =>
      _messages[key] = messages;

  void remove(String key) {
    _messages.remove(key);
    _local.remove(key);
  }

  void clear() {
    _session++;
    _messages.clear();
    _local.clear();
    _writing.clear();
    _version.clear();
  }

  void add(String key, SpyJamMessageDto message) =>
      _messages[key] = [...this[key], message];

  /// Thêm một tin chỉ hiện trên máy này.
  void addLocal(String key, SpyJamMessageDto message) {
    add(key, message);
    keepLocal(key, message.id);
  }

  /// Giữ tin [id] đang hiện dù máy chủ không có, ví dụ khi gửi không được.
  void keepLocal(String key, String id) {
    final list = this[key];
    final at = list.indexWhere((m) => m.id == id);
    if (at < 0) return;
    final local = _local.putIfAbsent(key, () => [])
      ..add((message: list[at], after: at == 0 ? null : list[at - 1].id));
    if (local.length > _maxLocal) local.removeAt(0);
  }

  void replace(String key, String id, SpyJamMessageDto next) {
    _messages[key] = [for (final m in this[key]) m.id == id ? next : m];
    final local = _local[key];
    if (local == null || next.id == id) return;
    _local[key] = [
      for (final item in local)
        item.after == id ? (message: item.message, after: next.id) : item,
    ];
  }

  void removeMessage(String key, String id) {
    final list = this[key];
    final at = list.indexWhere((m) => m.id == id);
    if (at < 0) return;
    final before = at == 0 ? null : list[at - 1].id;
    _messages[key] = [...list]..removeAt(at);
    _local[key] = [
      for (final item in _local[key] ?? const [])
        if (item.message.id != id)
          item.after == id ? (message: item.message, after: before) : item,
    ];
  }

  /// Chạy một thao tác ghi lên máy chủ. Lượt tải nào chồng lên nó đều bị bỏ,
  /// và khi ghi xong thì tải lại một lần.
  Future<T> write<T>(String key, Future<T> Function() action) async {
    final session = _session;
    _bump(key);
    _writing.update(key, (n) => n + 1, ifAbsent: () => 1);
    try {
      return await action();
    } finally {
      if (session == _session) {
        _bump(key);
        _writing.update(key, (n) => n - 1);
        refresh(key).ignore();
      }
    }
  }

  void _bump(String key) =>
      _version.update(key, (n) => n + 1, ifAbsent: () => 1);

  Future<void> refresh(String key) async {
    if ((_writing[key] ?? 0) > 0) return;
    final session = _session;
    final version = _version[key];
    final fetched = await fetch(key);
    if (session != _session || version != _version[key]) return;
    final next = _withLocal(key, fetched);
    final current = _messages[key];
    if (current != null &&
        current.length == next.length &&
        Iterable<int>.generate(next.length)
            .every((i) => _sameMessage(current[i], next[i]))) {
      return;
    }
    _messages[key] = next;
    onChanged(key);
  }

  List<SpyJamMessageDto> _withLocal(
    String key,
    List<SpyJamMessageDto> fetched,
  ) {
    final result = [...fetched];
    for (final (:message, :after)
        in _local[key] ??
            const <({SpyJamMessageDto message, String? after})>[]) {
      final at = result.indexWhere((m) => m.id == after);
      result.insert(at < 0 ? result.length : at + 1, message);
    }
    return result;
  }
}
