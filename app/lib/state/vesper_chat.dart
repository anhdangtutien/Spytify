import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/services/local_store.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/vesper_effort.dart';
import 'package:spytify_ferrum/state/vesper_memory.dart';

/// Một bài Vesper gợi ý, chưa biết nghe được ở đâu.
typedef VesperPick = ({String title, String artist});

/// Người dùng đã đồng ý ghép album Vesper đề nghị chưa.
enum VesperOffer { waiting, accepted, declined }

/// Album Vesper ghép trong lúc trò chuyện.
class VesperAlbum {
  VesperAlbum({
    required this.title,
    required this.picks,
    List<int> sizes = const [],
    this.premiumSongs,
  }) : sizes = normalizeSizes(sizes, picks.length) {
    size = defaultSize(this.sizes, picks.length);
  }

  final String title;
  List<VesperPick> picks;

  /// Các mức số bài người dùng được chọn, trống khi không cần hỏi.
  final List<int> sizes;

  /// Số bài tối đa của gói Premium, chỉ có khi đang ở gói Free.
  final int? premiumSongs;

  /// Mức số bài đang chọn.
  late int size;
  VesperOffer offer = VesperOffer.waiting;

  /// Các bài thuộc mức đang chọn.
  Iterable<VesperPick> get chosen => picks.take(size);

  /// Các bài đã tìm được bản nghe, null khi chưa tìm.
  List<TrackItem>? tracks;
  bool finding = false;

  /// Đã quét tìm bản nghe tới bài thứ mấy.
  int foundProgress = 0;

  static List<int> normalizeSizes(List<int> rawSizes, int available) {
    if (rawSizes.isEmpty || available <= 0) return const [];
    final sorted = rawSizes.where((s) => s > 0).toSet().toList()..sort();
    if (sorted.isEmpty) return const [];
    final out = <int>[];
    var droppedHigher = false;
    for (final s in sorted) {
      if (s <= available) {
        out.add(s);
      } else {
        droppedHigher = true;
      }
    }
    if (droppedHigher && !out.contains(available)) {
      out.add(available);
    }
    if (out.length <= 1) return const [];
    return out;
  }

  static int defaultSize(List<int> sizes, int available) {
    if (sizes.isEmpty) return available;
    final capped = sizes.where((s) => s <= 20).toList();
    return capped.isNotEmpty ? capped.last : sizes.first;
  }
}

/// Album người dùng ghim lên Sóng.
class VesperPin {
  const VesperPin({required this.title, required this.tracks});

  final String title;
  final List<TrackItem> tracks;
}

/// Nơi giữ playlist đã ghim, mới nhất trước. Lõi Rust lưu chúng như album nên
/// chúng đi theo tài khoản.
abstract interface class VesperPinStore {
  Future<List<VesperPin>> list();

  /// Thay bản đang ghim cùng tên nếu có.
  Future<void> add(VesperPin pin);
  Future<void> remove(String title);
}

class RustVesperPinStore implements VesperPinStore {
  const RustVesperPinStore();

  @override
  Future<List<VesperPin>> list() async => [
    for (final pin in await rust.libraryVesperPins())
      VesperPin(title: pin.title, tracks: pin.tracks),
  ];

  @override
  Future<void> add(VesperPin pin) =>
      rust.libraryVesperPin(title: pin.title, tracks: pin.tracks);

  @override
  Future<void> remove(String title) => rust.libraryVesperUnpin(title: title);
}

/// Chỉ giữ trong bộ nhớ, dùng khi không có lõi Rust.
class MemoryVesperPinStore implements VesperPinStore {
  final List<VesperPin> _pins = [];

  @override
  Future<List<VesperPin>> list() async => List.of(_pins);

  @override
  Future<void> add(VesperPin pin) async {
    await remove(pin.title);
    _pins.insert(0, pin);
  }

  @override
  Future<void> remove(String title) async =>
      _pins.removeWhere((pin) => pin.title == title);
}

class VesperMessage {
  VesperMessage({
    required this.mine,
    required this.text,
    this.album,
    this.learned,
  });

  final bool mine;
  final String text;
  final VesperAlbum? album;

  /// Điều Vesper vừa ghi vào sổ nhớ nhờ tin trước câu này.
  final VesperLearned? learned;

  /// Người dùng thích hay không thích câu này, null khi chưa chấm.
  bool? liked;

  /// Mã của đoạn đã chia sẻ, null khi chưa chia sẻ.
  String? sharedId;

  /// Câu chỉ số cấp cứu thì không mời chấm và không bao giờ chia sẻ.
  late final bool canRate = !mine && !RegExp(r'\b11[35]\b').hasMatch(text);
}

/// Vì sao chưa nói chuyện được với Vesper.
enum VesperTrouble { signedOut, notInvited, offline }

/// Cuộc trò chuyện với Vesper-07. Máy chủ trả lời ở `/api/ai`, xem
/// `SPYTIFY_AI_HANDOFF.md`.
class VesperChat extends ChangeNotifier {
  VesperChat({
    required this.post,
    required this.find,
    required this.recent,
    required this.store,
    required this.pinStore,
    required this.onPinsChanged,
    required this.account,
    required this.fromJson,
    required this.taste,
  }) : memory = VesperMemory(store: store, account: account) {
    memory.addListener(notifyListeners);
  }

  /// Gửi một yêu cầu đã ký. Trả null khi chưa đăng nhập hoặc mất mạng.
  final Future<Map<String, dynamic>?> Function(Map<String, dynamic>) post;

  /// Tìm bản nghe được của một bài.
  final Future<TrackItem?> Function(VesperPick pick) find;
  final List<TrackItem> Function() recent;

  /// Nơi bản cũ giữ playlist ghim.
  final LocalStore store;
  final VesperPinStore pinStore;

  /// Gọi sau khi ghim hoặc bỏ ghim để đồng bộ lên tài khoản.
  final void Function() onPinsChanged;
  final String Function() account;
  final TrackItem? Function(Object?) fromJson;

  /// Gu nhạc và album, `said` là lời người dùng vừa nói. Chỉ gọi khi đã được phép.
  final Future<Map<String, dynamic>?> Function(String said) taste;

  /// Những gì Vesper nhớ về người dùng giữa các lần trò chuyện.
  final VesperMemory memory;

  static const _openedKey = 'vesper_opened';

  /// Đã bấm nút Vesper lần nào trên máy này chưa. Rồi thì thôi mời.
  late bool opened = store.read(_openedKey) == true;

  static const _effortKey = 'vesper_effort';
  late VesperEffort _effort =
      VesperEffort.values.asNameMap()[store.read(_effortKey)] ??
      VesperEffort.low;

  VesperEffort get effort => _effort;

  set effort(VesperEffort value) {
    if (_effort == value) return;
    _effort = value;
    unawaited(store.write(_effortKey, value.name));
    notifyListeners();
  }

  void markOpened() {
    if (opened) return;
    opened = true;
    unawaited(store.write(_openedKey, true));
    notifyListeners();
  }

  /// Câu vừa được chấm mà người dùng chưa trả lời có chia sẻ hay không.
  VesperMessage? askShareFor;

  static const _maxSent = 12;

  /// Chia sẻ câu được chấm và vài tin ngay trước nó.
  static const _maxShared = 4;

  final List<VesperMessage> messages = [];

  /// Chỗ đang đọc dở khi đóng khung chat. Null là đang ở tin mới nhất.
  double? readingAt;
  bool replying = false;
  bool checking = false;
  VesperTrouble? trouble;

  /// Phần hạn mức token còn lại hôm nay, từ 0 đến 1. Null khi máy chủ chưa cho biết.
  double? tokensLeft;

  /// Tài khoản được dùng gu nhạc và album, quyền lợi Premium. Máy chủ quyết định,
  /// null khi chưa biết.
  bool? tasteAllowed;

  /// Lúc có hạn mức mới, theo máy chủ. Null khi máy chủ chưa cho biết.
  DateTime? tokensResetAt;

  /// Lời báo lỗi của lượt gửi gần nhất, null khi không lỗi.
  String? error;

  /// Tin cuối gửi chưa được, nên gửi lại được.
  bool canRetry = false;

  /// Ý chính của đoạn chat do Vesper ghi lại, gửi kèm để nhớ cả tin đã cũ.
  /// Chỉ nằm trong bộ nhớ, mất khi đóng app.
  String? _memo;
  int _seq = 0;
  String? _pinAccount;
  List<VesperPin> _pins = const [];
  int _pinLoads = 0;
  bool _disposed = false;

  /// Hỏi máy chủ xem Vesper có đang nhận tin không.
  Future<void> check() async {
    if (checking) return;
    checking = true;
    notifyListeners();
    final answer = await post(const {'action': 'status'});
    checking = false;
    trouble =
        _troubleOf(answer) ??
        (answer?['enabled'] == true
            ? null
            // Admin tắt AI thì ai cũng nghỉ, còn lại là vì tài khoản chưa có Premium.
            : answer?['reason'] == 'AI_OFFLINE'
            ? VesperTrouble.offline
            : VesperTrouble.notInvited);
    _readLimits(answer);
    notifyListeners();
  }

  void _readLimits(Map<String, dynamic>? answer) {
    if (answer?['tasteAllowed'] case final bool allowed) tasteAllowed = allowed;
    final limit = answer?['dailyLimit'];
    final left = answer?['remainingToday'];
    // Máy chủ bản cũ đếm theo lượt và không gửi `unit`.
    if (answer?['unit'] != 'tokens' || limit is! num || left is! num) return;
    tokensLeft = limit > 0 ? (left / limit).clamp(0.0, 1.0).toDouble() : null;
    tokensResetAt = DateTime.tryParse('${answer?['resetsAt']}');
  }

  VesperTrouble? _troubleOf(Map<String, dynamic>? answer) {
    if (answer == null) return VesperTrouble.offline;
    if (answer['_httpError'] != true) return null;
    return switch (answer['status']) {
      401 => VesperTrouble.signedOut,
      403 => VesperTrouble.notInvited,
      _ => VesperTrouble.offline,
    };
  }

  Future<void> send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || replying) return;
    final last = messages.lastOrNull;
    final album = last?.album;
    messages.add(VesperMessage(mine: true, text: text));
    if (album != null && album.offer == VesperOffer.waiting) {
      final chosen = _parseChosenSize(text, album);
      if (chosen != null) {
        album.size = chosen;
        accept(album);
        return;
      }
      if (_acceptsOffer(text, last!.text, hasSizes: album.sizes.isNotEmpty)) {
        // Đồng ý thì có album ngay trên máy, không tốn token.
        accept(album);
        return;
      }
    }
    await _ask();
  }

  static const _sizeFillerWords = {
    'bài',
    'bai',
    'cho',
    'mình',
    'minh',
    'lấy',
    'lay',
    'nha',
    'nhé',
    'nhe',
    'đi',
    'di',
    'thôi',
    'thoi',
    'songs',
    'song',
    'please',
    'pls',
    'ghép',
    'ghep',
    'muốn',
    'muon',
    'làm',
    'lam',
    'chọn',
    'chon',
    'bạn',
    'ban',
    'ừ',
    'ừm',
    'uh',
    'ok',
    'oke',
    'okay',
    'được',
    'dạ',
    'nè',
    'ạ',
    'yes',
    'sure',
    'i',
    'want',
    'make',
    'it',
  };

  static int? _parseChosenSize(String userText, VesperAlbum album) {
    if (album.sizes.isEmpty) return null;
    final tokens = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true)
        .allMatches(userText.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    if (tokens.isEmpty) return null;
    int? number;
    for (final token in tokens) {
      final parsed = int.tryParse(token);
      if (parsed != null) {
        if (number != null) return null;
        number = parsed;
      } else if (!_sizeFillerWords.contains(token)) {
        return null;
      }
    }
    if (number == null) return null;
    final maxAllowed = album.sizes.last;
    final minAllowed = min(5, maxAllowed);
    return number.clamp(minAllowed, maxAllowed);
  }

  static bool _acceptsOffer(
    String userText,
    String vesperReply, {
    bool hasSizes = false,
  }) {
    final cleaned = userText.toLowerCase().replaceAll(_notLetters, '');
    if (cleaned == 'ghépđi') return true;
    if (!_genericYes.contains(cleaned)) return false;
    if (hasSizes) return true;
    final qEnd = vesperReply.lastIndexOf('?');
    if (qEnd < 0) return false;
    var start = 0;
    for (var i = qEnd - 1; i >= 0; i--) {
      final c = vesperReply[i];
      if (c == '.' || c == '!' || c == '?' || c == '\n') {
        start = i + 1;
        break;
      }
    }
    final question = vesperReply.substring(start, qEnd + 1).toLowerCase();
    return const [
      'ghép',
      'danh sách',
      'album này',
      'một album',
      'this album',
      'an album',
    ].any(question.contains);
  }

  static const _genericYes = {
    'ừ',
    'ừm',
    'uh',
    'ok',
    'oke',
    'okay',
    'được',
    'yes',
    'sure',
  };

  static final _notLetters = RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true);

  void selectSize(VesperAlbum album, int nextSize) {
    if (album.size == nextSize) return;
    album.size = nextSize;
    notifyListeners();
  }

  void accept(VesperAlbum album) {
    if (album.sizes.isNotEmpty && album.size < album.picks.length) {
      album.picks = album.picks.take(album.size).toList();
    }
    _answer(album, VesperOffer.accepted);
  }

  void decline(VesperAlbum album) => _answer(album, VesperOffer.declined);

  void _answer(VesperAlbum album, VesperOffer offer) {
    album.offer = offer;
    error = null;
    notifyListeners();
  }

  /// Album gần nhất, null khi chưa có hoặc người dùng đã từ chối.
  VesperAlbum? get currentAlbum {
    final album = messages.map((m) => m.album).nonNulls.lastOrNull;
    return album?.offer == VesperOffer.declined ? null : album;
  }

  /// Gửi lại câu cuối sau khi lỗi.
  Future<void> retry() async {
    if (replying || !canRetry) return;
    await _ask();
  }

  Future<void> _ask() async {
    final seq = ++_seq;
    replying = true;
    canRetry = false;
    error = null;
    notifyListeners();
    final from = messages.length > _maxSent ? messages.length - _maxSent : 0;
    Map<String, dynamic>? liking;
    if (memory.taste == true && tasteAllowed == true) {
      // Hai tin cuối của người dùng, để "bài đầu của nó" vẫn hiểu là album vừa nhắc.
      final said = messages.reversed.where((m) => m.mine).take(2);
      liking = await taste(said.map((m) => m.text).join('\n'));
      if (seq != _seq) return;
    }
    final answer = await post({
      'action': 'chat',
      'effort': _effort.name,
      'messages': [
        for (final m in messages.skip(from))
          {
            'role': m.mine ? 'user' : 'assistant',
            'content': m.text,
            // Để Vesper hiểu "thêm nữa" hay "nhanh hơn" là nói về album nào.
            if (m.album case final album?
                when album.offer != VesperOffer.declined)
              'album': {
                'title': album.title,
                'tracks': [
                  for (final pick in album.chosen.take(30))
                    {'title': pick.title, 'artist': pick.artist},
                ],
              },
          },
      ],
      'memo': ?_memo,
      ...memory.toRequest(),
      'taste': ?liking,
      'recent': [
        // Bài trong máy và bài SoundCloud là chuyện riêng, không gửi đi.
        for (final t
            in recent()
                .where(
                  (t) =>
                      t.source != TrackSource.local &&
                      t.source != TrackSource.soundCloud,
                )
                .take(10))
          {'title': t.title, 'artist': t.artist},
      ],
    });
    if (seq != _seq) return;
    replying = false;
    _readLimits(answer);
    final reply = answer?['reply'];
    if (answer?['_httpError'] == true || reply is! String) {
      error = _errorText(answer);
      canRetry = true;
      // Phần báo lỗi không kèm số liệu, nên tự đặt về 0.
      if (_outOfTokens(answer)) tokensLeft = 0;
      final found = _troubleOf(answer);
      if (found == VesperTrouble.signedOut ||
          found == VesperTrouble.notInvited) {
        trouble = found;
      }
      notifyListeners();
      return;
    }
    trouble = null;
    if (answer?['memo'] case final String memo when memo.isNotEmpty) {
      _memo = memo;
    }
    messages.add(
      VesperMessage(
        mine: false,
        // Vesper tưởng đã có album, nhưng kho không có bài nào hợp.
        text: answer?['noMatch'] == true
            ? '$reply\n\n${tr('Mà kho nhạc chưa có bài hợp ý này. Bạn thử tả cách khác nhé.', "The library has nothing that fits yet, though. Try describing it another way.")}'
            : reply,
        album: _albumFrom(answer),
        learned: memory.learn(answer?['learned']),
      ),
    );
    notifyListeners();
  }

  /// Chấm một câu trả lời. Bấm lại đúng nút đó thì bỏ chấm, và xóa đoạn đã chia sẻ.
  Future<void> rate(VesperMessage message, bool good) async {
    if (!message.canRate) return;
    error = null;
    final undo = message.liked == good;
    message.liked = undo ? null : good;
    askShareFor = !undo && memory.share == null ? message : null;
    notifyListeners();
    if (undo) {
      if (message.sharedId case final id?) {
        message.sharedId = null;
        await _forget([id]);
      }
    } else if (memory.share == true) {
      await _shareChat(message);
    }
  }

  /// Trả lời thẻ hỏi chia sẻ. Lựa chọn được nhớ, đổi lại trong sổ nhớ.
  Future<void> answerShare(bool yes) async {
    final message = askShareFor;
    askShareFor = null;
    memory.share = yes;
    if (yes && message != null) await _shareChat(message);
  }

  Future<void> _shareChat(VesperMessage message) async {
    final end = messages.indexOf(message) + 1;
    final good = message.liked;
    if (end == 0 || good == null) return;
    final id = message.sharedId ??= _newId();
    // Ghi mã trước khi gửi, để mất mạng giữa chừng vẫn xóa được đoạn đã tới nơi.
    memory.addShared(id);
    final answer = await post({
      'action': 'feedback',
      'id': id,
      'good': good,
      'name': memory.name,
      'messages': [
        for (final m in messages.sublist(max(0, end - _maxShared), end))
          {'role': m.mine ? 'user' : 'assistant', 'content': m.text},
      ],
    });
    if (answer?['ok'] == true && answer?['_httpError'] != true) return;
    if (message.liked == good) message.liked = null;
    error = tr(
      'Chưa gửi được đánh giá. Thử lại nhé.',
      "Couldn't send your rating. Try again.",
    );
    notifyListeners();
  }

  /// Xóa khỏi máy chủ mọi đoạn đã chia sẻ từ máy này.
  Future<bool> forgetShared() => _forget(memory.shared);

  Future<bool> _forget(List<String> ids) async {
    final who = account();
    for (var i = 0; i < ids.length; i += 100) {
      final part = ids.skip(i).take(100).toList();
      final answer = await post({'action': 'forget_feedback', 'ids': part});
      if (account() != who) return false;
      if (answer?['ok'] != true || answer?['_httpError'] == true) {
        error = tr(
          'Chưa xóa được đoạn đã chia sẻ. Thử lại trong sổ nhớ nhé.',
          "Couldn't delete the shared chat. Try again from the notebook.",
        );
        notifyListeners();
        return false;
      }
      memory.dropShared(part);
      for (final m in messages) {
        if (part.contains(m.sharedId)) m.sharedId = null;
      }
    }
    return true;
  }

  /// UUID v4. Không đoán được, vì ai có mã thì xóa được đoạn đó.
  static String _newId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
    return [
      hex.sublist(0, 4),
      hex.sublist(4, 6),
      hex.sublist(6, 8),
      hex.sublist(8, 10),
      hex.sublist(10),
    ].map((part) => part.join()).join('-');
  }

  static bool _outOfTokens(Map<String, dynamic>? answer) =>
      answer?['status'] == 429 && '${answer?['error']}'.contains('Daily');

  static String _errorText(Map<String, dynamic>? answer) =>
      switch (answer?['status']) {
        429 when _outOfTokens(answer) => tr(
          'Bạn đã dùng hết hạn mức token AI hôm nay. Hạn mức mới có lúc 0 giờ, giờ Việt Nam.',
          "You've used today's AI token limit. It resets at midnight, Vietnam time.",
        ),
        429 => tr(
          'Bạn nhắn nhiều quá rồi. Chờ một lúc rồi thử lại nhé.',
          'That was a lot of messages. Wait a little and try again.',
        ),
        _ => tr(
          'Vesper chưa trả lời được. Thử gửi lại nhé.',
          "Vesper couldn't answer. Try sending it again.",
        ),
      };

  static VesperAlbum? _albumFrom(Map<String, dynamic>? answer) {
    final raw = answer?['album'];
    if (raw is! Map) return null;
    final picks = <VesperPick>[
      if (raw['tracks'] case final List list)
        for (final t in list)
          if (t is Map && t['title'] is String)
            (title: t['title'] as String, artist: '${t['artist'] ?? ''}'),
    ];
    if (picks.isEmpty) return null;
    final sizes = <int>[
      if (answer?['albumSizes'] case final List list)
        for (final s in list)
          if (s is num && s.isFinite) s.toInt(),
    ];
    final premiumSongs = answer?['premiumAlbumSongs'] is num
        ? (answer!['premiumAlbumSongs'] as num).toInt()
        : null;
    final title = '${raw['title'] ?? ''}'.trim();
    return VesperAlbum(
      title: title.isEmpty ? tr('Album của Vesper', "Vesper's album") : title,
      picks: picks,
      sizes: sizes,
      premiumSongs: premiumSongs,
    );
  }

  /// Tìm bản nghe được cho cả album, năm bài một lượt.
  Future<List<TrackItem>> resolve(VesperAlbum album) async {
    final ready = album.tracks;
    if (ready != null) return ready;
    if (album.finding) return const [];
    album.finding = true;
    album.foundProgress = 0;
    error = null;
    notifyListeners();
    final found = <TrackItem>[];
    for (var i = 0; i < album.picks.length; i += 5) {
      final part = await Future.wait([
        for (final pick in album.picks.skip(i).take(5))
          find(pick).catchError((Object _) => null),
      ]);
      for (final t in part.whereType<TrackItem>()) {
        if (!found.any((f) => f.id == t.id)) found.add(t);
      }
      album.foundProgress = min(i + 5, album.picks.length);
      notifyListeners();
    }
    album.finding = false;
    if (found.isEmpty) {
      error = tr(
        'Chưa tìm được bản nghe của album này.',
        "Couldn't find playable songs for this album.",
      );
    } else {
      album.tracks = found;
    }
    notifyListeners();
    return found;
  }

  /// Playlist đã ghim của tài khoản đang dùng, trống khi chưa đọc xong.
  List<VesperPin> get pins => _pinAccount == account() ? _pins : const [];

  /// Đọc lại playlist đã ghim, chạy khi mở app, đổi tài khoản và sau khi đồng bộ.
  Future<void> loadPins() async {
    final who = account();
    final load = ++_pinLoads;
    bool stale() => _disposed || load != _pinLoads || account() != who;
    try {
      var loaded = await pinStore.list();
      if (stale()) return;
      if (await _moveOldPins(who, loaded, stale)) loaded = await pinStore.list();
      if (stale()) return;
      _pins = loaded;
      _pinAccount = who;
      notifyListeners();
    } catch (_) {
      // Giữ danh sách đang có, lần đọc sau thử lại.
    }
  }

  /// Bản cũ chỉ ghi playlist ghim trên máy. Chuyển sang chỗ mới một lần, cái cũ
  /// nhất trước để giữ thứ tự. Lỗi giữa chừng thì lần sau chuyển tiếp.
  Future<bool> _moveOldPins(
    String who,
    List<VesperPin> loaded,
    bool Function() stale,
  ) async {
    final raw = store.read('vesper_pins_$who');
    if (raw is! List || raw.isEmpty) return false;
    final have = {for (final pin in loaded) pin.title};
    for (final item in raw.reversed) {
      if (item is! Map || item['tracks'] is! List) continue;
      final title = '${item['title'] ?? ''}';
      final tracks = (item['tracks'] as List)
          .map(fromJson)
          .whereType<TrackItem>()
          .toList();
      if (tracks.isEmpty || !have.add(title)) continue;
      if (stale()) return false;
      await pinStore.add(VesperPin(title: title, tracks: tracks));
    }
    await store.write('vesper_pins_$who', const <Object>[]);
    onPinsChanged();
    return true;
  }

  bool isPinned(String title) => pins.any((pin) => pin.title == title);

  Future<void> pin(VesperAlbum album) async {
    final who = account();
    final tracks = await resolve(album);
    // Đổi tài khoản trong lúc tìm bài thì không ghim sang tài khoản kia.
    if (tracks.isEmpty || account() != who) return;
    final pin = VesperPin(title: album.title, tracks: tracks);
    await _changePins(() => pinStore.add(pin));
  }

  Future<void> unpin(String title) => _changePins(() => pinStore.remove(title));

  Future<void> _changePins(Future<void> Function() change) async {
    try {
      await change();
      onPinsChanged();
    } catch (_) {
      error = tr(
        'Chưa lưu được thay đổi ghim. Thử lại nhé.',
        "Couldn't save the pin change. Try again.",
      );
      notifyListeners();
    }
    await loadPins();
  }

  @override
  void dispose() {
    _disposed = true;
    memory.dispose();
    super.dispose();
  }

  /// Đổi tài khoản thì không để lại cuộc trò chuyện của người trước.
  void clear() {
    _seq++;
    _memo = null;
    askShareFor = null;
    messages.clear();
    readingAt = null;
    replying = false;
    canRetry = false;
    error = null;
    trouble = null;
    tokensLeft = null;
    tokensResetAt = null;
    tasteAllowed = null;
    notifyListeners();
  }
}
