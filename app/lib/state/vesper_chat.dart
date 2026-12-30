import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/services/local_store.dart';
import 'package:spytify_ferrum/src/rust/models.dart';

/// Một bài Vesper gợi ý, chưa biết nghe được ở đâu.
typedef VesperPick = ({String title, String artist});

/// Album Vesper ghép trong lúc trò chuyện.
class VesperAlbum {
  VesperAlbum({required this.title, required this.picks});

  final String title;
  final List<VesperPick> picks;

  /// Các bài đã tìm được bản nghe, null khi chưa tìm.
  List<TrackItem>? tracks;
  bool finding = false;
}

/// Album người dùng ghim lên Sóng.
class VesperPin {
  const VesperPin({required this.title, required this.tracks});

  final String title;
  final List<TrackItem> tracks;
}

class VesperMessage {
  const VesperMessage({required this.mine, required this.text, this.album});

  final bool mine;
  final String text;
  final VesperAlbum? album;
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
    required this.account,
    required this.toJson,
    required this.fromJson,
  });

  /// Gửi một yêu cầu đã ký. Trả null khi chưa đăng nhập hoặc mất mạng.
  final Future<Map<String, dynamic>?> Function(Map<String, dynamic>) post;

  /// Tìm bản nghe được của một bài.
  final Future<TrackItem?> Function(VesperPick pick) find;
  final List<TrackItem> Function() recent;
  final LocalStore store;
  final String Function() account;
  final Map<String, dynamic> Function(TrackItem) toJson;
  final TrackItem? Function(Object?) fromJson;

  static const _maxSent = 12;
  static const _maxPins = 12;

  final List<VesperMessage> messages = [];
  bool replying = false;
  bool checking = false;
  VesperTrouble? trouble;

  /// Lời báo lỗi của lượt gửi gần nhất, null khi không lỗi.
  String? error;
  int _seq = 0;
  String? _pinAccount;
  List<VesperPin> _pins = const [];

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
    notifyListeners();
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
    messages.add(VesperMessage(mine: true, text: text));
    await _ask();
  }

  /// Gửi lại câu cuối sau khi lỗi.
  Future<void> retry() async {
    if (replying || messages.isEmpty || !messages.last.mine) return;
    await _ask();
  }

  Future<void> _ask() async {
    final seq = ++_seq;
    replying = true;
    error = null;
    notifyListeners();
    final from = messages.length > _maxSent ? messages.length - _maxSent : 0;
    final answer = await post({
      'action': 'chat',
      'messages': [
        for (final m in messages.skip(from))
          {'role': m.mine ? 'user' : 'assistant', 'content': m.text},
      ],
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
    final reply = answer?['reply'];
    if (answer?['_httpError'] == true || reply is! String) {
      error = _errorText(answer);
      final found = _troubleOf(answer);
      if (found == VesperTrouble.signedOut ||
          found == VesperTrouble.notInvited) {
        trouble = found;
      }
      notifyListeners();
      return;
    }
    trouble = null;
    messages.add(
      VesperMessage(
        mine: false,
        text: reply,
        album: _albumFrom(answer?['album']),
      ),
    );
    notifyListeners();
  }

  static String _errorText(Map<String, dynamic>? answer) =>
      switch (answer?['status']) {
        429 when '${answer?['error']}'.contains('Daily') => tr(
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

  static VesperAlbum? _albumFrom(Object? raw) {
    if (raw is! Map) return null;
    final picks = <VesperPick>[
      if (raw['tracks'] case final List list)
        for (final t in list)
          if (t is Map && t['title'] is String)
            (title: t['title'] as String, artist: '${t['artist'] ?? ''}'),
    ];
    if (picks.isEmpty) return null;
    final title = '${raw['title'] ?? ''}'.trim();
    return VesperAlbum(
      title: title.isEmpty ? tr('Album của Vesper', "Vesper's album") : title,
      picks: picks,
    );
  }

  /// Tìm bản nghe được cho cả album, năm bài một lượt.
  Future<List<TrackItem>> resolve(VesperAlbum album) async {
    final ready = album.tracks;
    if (ready != null) return ready;
    if (album.finding) return const [];
    album.finding = true;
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

  List<VesperPin> get pins {
    final who = account();
    if (_pinAccount == who) return _pins;
    _pinAccount = who;
    final raw = store.read('vesper_pins_$who');
    _pins = [
      if (raw is List)
        for (final item in raw)
          if (item is Map && item['tracks'] is List)
            VesperPin(
              title: '${item['title'] ?? ''}',
              tracks: (item['tracks'] as List)
                  .map(fromJson)
                  .whereType<TrackItem>()
                  .toList(),
            ),
    ]..removeWhere((pin) => pin.tracks.isEmpty);
    return _pins;
  }

  bool isPinned(String title) => pins.any((pin) => pin.title == title);

  Future<void> pin(VesperAlbum album) async {
    final tracks = await resolve(album);
    if (tracks.isEmpty) return;
    await _savePins([
      VesperPin(title: album.title, tracks: tracks),
      for (final pin in pins)
        if (pin.title != album.title) pin,
    ]);
  }

  Future<void> unpin(String title) => _savePins([
    for (final pin in pins)
      if (pin.title != title) pin,
  ]);

  Future<void> _savePins(List<VesperPin> next) {
    _pins = next.take(_maxPins).toList();
    _pinAccount = account();
    notifyListeners();
    return store.write('vesper_pins_$_pinAccount', [
      for (final pin in _pins)
        {'title': pin.title, 'tracks': pin.tracks.map(toJson).toList()},
    ]);
  }

  /// Đổi tài khoản thì không để lại cuộc trò chuyện của người trước.
  void clear() {
    _seq++;
    messages.clear();
    replying = false;
    error = null;
    trouble = null;
    notifyListeners();
  }
}
