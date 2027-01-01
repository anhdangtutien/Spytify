import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/services/local_store.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_chat.dart';
import 'package:spytify_ferrum/state/vesper_effort.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart' show kSpyTextFont;
import 'package:spytify_ferrum/widgets/album_mix_modal.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/vesper_figure.dart';
import 'package:spytify_ferrum/widgets/vesper_panel.dart';
import 'package:spytify_ferrum/widgets/vesper_picker.dart';
import 'package:spytify_ferrum/widgets/vesper_quota.dart';

TrackItem _track(String title, [TrackSource source = TrackSource.youTube]) =>
    TrackItem(
      id: title,
      title: title,
      artist: 'Ca sĩ',
      album: '',
      durationSecs: BigInt.from(180),
      pathOrUrl: title,
      source: source,
    );

VesperChat _chat(
  Future<Map<String, dynamic>?> Function(Map<String, dynamic>) post, {
  List<TrackItem> recent = const [],
  LocalStore? store,
  VesperPinStore? pinStore,
  void Function()? onPinsChanged,
  String Function()? account,
  Future<Map<String, dynamic>?> Function(String)? taste,
}) => VesperChat(
  post: post,
  find: (pick) async => pick.title == 'Mất' ? null : _track(pick.title),
  recent: () => recent,
  store: store ?? LocalStore.memory(),
  account: account ?? () => 'a',
  pinStore: pinStore ?? MemoryVesperPinStore(),
  onPinsChanged: onPinsChanged ?? () {},
  taste: taste ?? (_) async => null,
  fromJson: (raw) => raw is Map ? _track('${raw['title']}') : null,
);

void main() {
  test('a reply with an album can be resolved and pinned', () async {
    final sent = <Map<String, dynamic>>[];
    final store = LocalStore.memory();
    var who = 'a';
    final chat = _chat(
      (payload) async {
        sent.add(payload);
        return {
          'ok': true,
          'reply': 'Album đây',
          'album': {
            'title': 'Đêm mưa',
            'tracks': [
              {'title': 'Một', 'artist': 'A'},
              {'title': 'Mất', 'artist': 'B'},
              {'title': 'Ba', 'artist': 'C'},
            ],
          },
        };
      },
      recent: [
        _track('Trong máy', TrackSource.local),
        _track('Trên SC', TrackSource.soundCloud),
        _track('Trên YT'),
      ],
      store: store,
      account: () => who,
    );
    await chat.send('  Mưa rồi  ');
    expect(sent.single['messages'], [
      {'role': 'user', 'content': 'Mưa rồi'},
    ]);
    // Bài trong máy và bài SoundCloud không được gửi đi.
    expect(sent.single['recent'], [
      {'title': 'Trên YT', 'artist': 'Ca sĩ'},
    ]);
    final album = chat.messages.last.album!;
    await chat.pin(album);
    expect(album.tracks!.map((t) => t.title), ['Một', 'Ba']);
    expect(chat.isPinned('Đêm mưa'), isTrue);

    // Người dùng khác không thấy album của người này.
    who = 'b';
    expect(chat.pins, isEmpty);
    who = 'a';
    expect(chat.pins.single.tracks, hasLength(2));
    await chat.unpin('Đêm mưa');
    expect(chat.pins, isEmpty);
  });

  test('pins saved by older versions move to the account once', () async {
    final store = LocalStore.memory();
    await store.write('vesper_pins_a', [
      for (final title in ['Mới', 'Trùng', 'Cũ'])
        {
          'title': title,
          'tracks': [
            {'title': 'Bài cũ'},
          ],
        },
    ]);
    final pinStore = MemoryVesperPinStore();
    await pinStore.add(VesperPin(title: 'Trùng', tracks: [_track('Bài mới')]));
    var changes = 0;
    final chat = _chat(
      (_) async => null,
      store: store,
      pinStore: pinStore,
      onPinsChanged: () => changes++,
    );
    addTearDown(chat.dispose);
    await chat.loadPins();
    expect(chat.pins.map((p) => p.title), ['Mới', 'Cũ', 'Trùng']);
    expect(chat.pins.last.tracks.single.title, 'Bài mới');
    expect(store.read('vesper_pins_a'), isEmpty);

    // Đã chuyển rồi thì bỏ ghim không bị hiện lại.
    await chat.unpin('Cũ');
    await chat.loadPins();
    expect(chat.pins.map((p) => p.title), ['Mới', 'Trùng']);
    expect(changes, 2);
  });

  test('errors keep the message so it can be sent again', () async {
    Map<String, dynamic>? answer = {'_httpError': true, 'status': 429};
    final sent = <Map<String, dynamic>>[];
    final chat = _chat((payload) async {
      sent.add(payload);
      return answer;
    });
    await chat.send('Chào');
    expect(chat.error, isNotNull);
    expect(chat.messages, hasLength(1));
    answer = {'ok': true, 'reply': 'Chào bạn', 'album': null};
    await chat.retry();
    expect(chat.error, isNull);
    expect(chat.messages.map((m) => m.text), ['Chào', 'Chào bạn']);

    for (var i = 0; i < 10; i++) {
      await chat.send('Tin $i');
    }
    final last = sent.last['messages'] as List;
    expect(last, hasLength(12));
    expect((last.last as Map)['role'], 'user');

    answer = {'_httpError': true, 'status': 403};
    await chat.check();
    expect(chat.trouble, VesperTrouble.notInvited);
    answer = null;
    await chat.check();
    expect(chat.trouble, VesperTrouble.offline);
    answer = {'ok': true, 'enabled': false};
    await chat.check();
    expect(chat.trouble, VesperTrouble.notInvited);
    answer = {'ok': true, 'enabled': true};
    await chat.check();
    expect(chat.trouble, isNull);
  });

  test('vesper is reminded of its album and of older messages', () async {
    spyLanguage = 'vi';
    final sent = <Map<String, dynamic>>[];
    Map<String, dynamic> answer = {
      'ok': true,
      'reply': 'Đây',
      'memo': 'Tên Nam',
      'album': {
        'title': 'Đêm mưa',
        'tracks': [
          for (var i = 0; i < 12; i++) {'title': 'Bài $i', 'artist': 'A'},
        ],
      },
    };
    final chat = _chat((payload) async {
      sent.add(payload);
      return answer;
    });
    await chat.send('Nhạc mưa');
    expect(sent.last.containsKey('memo'), isFalse);
    answer = {'ok': true, 'reply': 'Có ngay', 'album': null, 'noMatch': true};
    await chat.send('Thêm nữa');
    final album = ((sent.last['messages'] as List)[1] as Map)['album'] as Map;
    expect(album['title'], 'Đêm mưa');
    expect(album['tracks'], hasLength(12));
    expect(sent.last['memo'], 'Tên Nam');
    expect(chat.messages.last.text, contains('kho nhạc chưa có'));

    // Máy chủ không gửi ghi chú mới thì giữ ghi chú cũ, đổi tài khoản thì xóa.
    await chat.send('Ừ');
    expect(sent.last['memo'], 'Tên Nam');
    chat.clear();
    await chat.send('Chào');
    expect(sent.last.containsKey('memo'), isFalse);
  });

  test('the share of tokens left follows the server', () async {
    Map<String, dynamic>? answer = {
      'ok': true,
      'enabled': true,
      'dailyLimit': 30,
      'remainingToday': 15,
    };
    final chat = _chat((_) async => answer);
    // Máy chủ bản cũ đếm theo lượt thì không hiện.
    await chat.check();
    expect(chat.tokensLeft, isNull);
    answer = {
      'ok': true,
      'reply': 'Chào',
      'unit': 'tokens',
      'dailyLimit': 60000,
      'remainingToday': 45000,
      'resetsAt': '2026-12-31T17:00:00.000Z',
    };
    await chat.send('Chào');
    expect(chat.tokensLeft, 0.75);
    expect(chat.tokensResetAt, DateTime.utc(2026, 12, 31, 17));
    answer = {
      '_httpError': true,
      'status': 429,
      'error': 'Daily AI limit reached',
    };
    await chat.send('Nữa');
    expect(chat.tokensLeft, 0);
    expect(chat.tokensResetAt, isNotNull);
    expect(chat.error, contains('token'));
    chat.clear();
    expect(chat.tokensLeft, isNull);
    expect(chat.tokensResetAt, isNull);
  });

  test('the quota line rounds without hiding use or waiting', () {
    expect(
      [1.0, 0.999, 0.5, 0.004, 0.0].map(VesperQuota.usedPercent),
      [0, 1, 50, 99, 100],
    );
    spyLanguage = 'vi';
    addTearDown(() => spyLanguage = 'en');
    String text(int seconds) =>
        VesperQuota.resetText(Duration(seconds: seconds));
    expect(text(5 * 3600 + 58 * 60), 'Reset sau 5 giờ 58 phút');
    expect(text(2 * 3600), 'Reset sau 2 giờ');
    expect(text(59 * 60 + 30), 'Reset sau 1 giờ');
    expect(text(5), 'Reset sau 1 phút');
    spyLanguage = 'en';
    expect(text(5 * 3600 + 58 * 60), 'Resets in 5 hr 58 min');
  });

  group('an offered album', () {
    late List<Map<String, dynamic>> sent;
    late VesperChat chat;
    final offer = <String, dynamic>{
      'ok': true,
      'reply': 'Ghép album nghe thử nha?',
      'album': {
        'title': 'Đêm mưa',
        'tracks': [
          {'title': 'Một', 'artist': 'A'},
        ],
      },
    };
    Map<String, dynamic>? answer;

    setUp(() async {
      sent = [];
      answer = offer;
      chat = _chat((payload) async {
        sent.add(payload);
        return answer;
      });
      await chat.send('Nhạc mưa');
      answer = {'ok': true, 'reply': 'Dạ', 'album': null};
    });

    Object? albumSent(int message) =>
        ((sent.last['messages'] as List)[message] as Map)['album'];

    test('is accepted by a short yes without asking the server', () async {
      for (final yes in ['Ừ!', ' ok ', 'Ghép đi.', 'ĐƯỢC', 'Sure!!']) {
        chat.clear();
        sent.clear();
        answer = offer;
        await chat.send('Nhạc mưa');
        final album = chat.messages.last.album!;
        expect(album.offer, VesperOffer.waiting);
        await chat.send(yes);
        expect(album.offer, VesperOffer.accepted, reason: yes);
        expect(sent, hasLength(1));
        expect(chat.messages.last.text, yes.trim());
        expect(chat.replying, isFalse);
        // Không có gì để gửi lại, kể cả khi sau đó báo lỗi khác.
        expect(chat.canRetry, isFalse);
        await chat.retry();
        expect(sent, hasLength(1));
      }
      // Đã nhận rồi thì tin sau gửi như thường, vẫn kèm album.
      await chat.send('Ừ');
      expect(sent, hasLength(2));
      expect(albumSent(1), isNotNull);
    });

    test('stays waiting when the user says something else', () async {
      final album = chat.messages.last.album!;
      await chat.send('ok nhưng nhanh hơn');
      expect(sent, hasLength(2));
      expect(album.offer, VesperOffer.waiting);
      expect(albumSent(1), isNotNull);
      // Album không còn ở tin cuối thì "ừ" là trả lời câu khác.
      await chat.send('Ừ');
      expect(sent, hasLength(3));
      expect(album.offer, VesperOffer.waiting);
    });

    test('is forgotten once declined', () async {
      final album = chat.messages.last.album!;
      expect(chat.currentAlbum, album);
      chat.decline(album);
      expect(chat.currentAlbum, isNull);
      await chat.send('Ừ');
      expect(sent, hasLength(2));
      expect(albumSent(1), isNull);
    });

    test('accepts generic yes when last question asks to make the album', () async {
      for (final reply in [
        'Trời mưa buồn quá. Mình ghép album cho bạn nha?',
        'Bạn có muốn mình chuẩn bị một danh sách nhạc không nè?',
        'Rainy mood! Want me to make this album?',
        'Shall I put together an album for you?',
      ]) {
        chat.clear();
        sent.clear();
        answer = {...offer, 'reply': reply};
        await chat.send('Nhạc mưa');
        final album = chat.messages.last.album!;
        await chat.send('ừ');
        expect(album.offer, VesperOffer.accepted, reason: reply);
        expect(sent, hasLength(1));
      }
    });

    test(
      'sends generic yes to server for off-topic or non-question replies, but always accepts ghép đi',
      () async {
        for (final reply in [
          'Mình chọn sẵn album rồi nè. Bạn có đang ở một mình không?',
          'Bạn thích album nào của Adele?',
          'Do you listen to music at work?',
          'Kể mình nghe chuyện đó nha.',
        ]) {
          chat.clear();
          sent.clear();
          answer = {...offer, 'reply': reply};
          await chat.send('Nhạc mưa');
          final album = chat.messages.last.album!;
          answer = {'ok': true, 'reply': 'Mình nghe đây nè', 'album': null};
          await chat.send('ừ');
          expect(album.offer, VesperOffer.waiting, reason: reply);
          expect(sent, hasLength(2), reason: reply);
        }

        // "ghép đi" luôn accept ngay kể cả khi tin không có câu hỏi hoặc hỏi chuyện khác.
        for (final reply in [
          'Mình chọn sẵn album rồi nè. Bạn có đang ở một mình không?',
          'Kể mình nghe chuyện đó nha.',
        ]) {
          chat.clear();
          sent.clear();
          answer = {...offer, 'reply': reply};
          await chat.send('Nhạc mưa');
          final album = chat.messages.last.album!;
          await chat.send('ghép đi');
          expect(album.offer, VesperOffer.accepted, reason: reply);
          expect(sent, hasLength(1), reason: reply);
        }
      },
    );
  });

  Future<void> open(
    WidgetTester tester,
    Size size,
    Future<void> Function(BuildContext) show, {
    double keyboard = 0,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  for (final (name, size, keyboard) in [
    ('desktop', const Size(1440, 900), 0.0),
    ('a low window', const Size(960, 540), 0.0),
    ('phone', const Size(390, 844), 0.0),
    ('phone with keyboard', const Size(390, 844), 336.0),
  ]) {
    testWidgets('signed out visitors are asked to sign in on $name', (
      tester,
    ) async {
      final c = FerrumController(rustReady: false)..locale = 'vi';
      addTearDown(c.dispose);
      await open(
        tester,
        size,
        (context) => showVesperPanel(context, c),
        keyboard: keyboard,
      );
      expect(find.text('Đăng nhập'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final width in [320.0, 1440.0]) {
    testWidgets('tokens left show under the message box at $width', (
      tester,
    ) async {
      final c = FerrumController(rustReady: false)
        ..locale = 'vi'
        ..authSession = const AuthSessionDto(
          userId: 'a',
          email: '',
          displayName: 'a',
          authenticated: true,
        );
      addTearDown(c.dispose);
      await open(
        tester,
        Size(width, 844),
        (context) => showVesperPanel(context, c),
      );
      // Không có máy chủ nên Vesper báo nghỉ, bỏ lỗi đó đi để thấy ô nhắn tin.
      c.vesper
        ..trouble = null
        ..tokensLeft = 0.004
        ..tokensResetAt = DateTime.now().add(
          const Duration(hours: 5, minutes: 58),
        );
      await tester.tap(find.text('Nửa người'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('99%'), findsOneWidget);
      await tester.tap(find.byType(VesperPickerButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Đã dùng 99% · Reset sau 5 giờ 58 phút', findRichText: true),
        findsOneWidget,
      );
      // Qua giờ reset thì tự về 0%, không cần hỏi lại máy chủ.
      c.vesper.tokensResetAt = DateTime.now().subtract(
        const Duration(minutes: 1),
      );
      c.notifyListeners();
      await tester.pump();
      expect(
        find.text('Đã dùng 0% · Reset sau 23 giờ 59 phút', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  group('a new reply', () {
    const text =
        'Chào bạn, Vesper nghe đây. Hôm nay của bạn thế nào? Kể mình nghe với.';
    final typed = find.textContaining('Chào');

    Future<FerrumController> openChat(
      WidgetTester tester, {
      bool still = false,
      double width = 390,
    }) async {
      final c = FerrumController(rustReady: false)
        ..locale = 'vi'
        ..authSession = const AuthSessionDto(
          userId: 'a',
          email: '',
          displayName: 'a',
          authenticated: true,
        );
      addTearDown(c.dispose);
      if (still) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      await open(
        tester,
        Size(width, 844),
        (context) => showVesperPanel(context, c),
      );
      return c;
    }

    // Không có máy chủ, nên đặt thẳng tin vào rồi nhờ `check` báo cho khung.
    Future<void> receive(
      WidgetTester tester,
      FerrumController c,
      String text, {
      bool album = false,
    }) async {
      c.vesper.messages.add(
        VesperMessage(
          mine: false,
          text: text,
          album: album
              ? VesperAlbum(
                  title: 'Đêm mưa',
                  picks: [(title: 'Lạ Lùng', artist: 'Vũ.')],
                )
              : null,
        ),
      );
      await c.vesper.check();
      await tester.pump();
    }

    String shown(WidgetTester tester) => tester.widget<Text>(typed).data!;

    Future<void> close(WidgetTester tester) async {
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }

    testWidgets('appears letter by letter, then its album', (tester) async {
      final c = await openChat(tester);
      final semantics = tester.ensureSemantics();
      await receive(tester, c, text, album: true);
      await tester.pump(const Duration(milliseconds: 500));
      expect(text, startsWith(shown(tester)));
      expect(shown(tester).length, inInclusiveRange(20, 40));
      expect(find.text('Đêm mưa'), findsNothing);
      expect(find.bySemanticsLabel(text), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(shown(tester), text);
      expect(find.text('Đêm mưa', skipOffstage: false), findsOneWidget);
      semantics.dispose();
      await close(tester);
    });

    for (final width in [320.0, 1440.0]) {
      testWidgets('asks before making its album at $width', (tester) async {
        final c = await openChat(tester, width: width);
        Finder see(String text) => find.text(text, skipOffstage: false);
        await receive(tester, c, text, album: true);
        final album = c.vesper.messages.last.album!;
        // Không có máy chủ nên Vesper báo nghỉ, bỏ lỗi đó đi để thấy ô nhắn tin.
        c.vesper.trouble = null;
        await tester.pump(const Duration(milliseconds: 300));
        expect(shown(tester), isNot(text));
        expect(see('Ghép album'), findsNothing);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 1));
        expect(shown(tester), text);
        expect(see('Đêm mưa'), findsOneWidget);
        expect(see('1 bài'), findsOneWidget);
        for (final hidden in ['Nghe', 'Ghim', 'Lạ Lùng, Vũ.']) {
          expect(see(hidden), findsNothing);
        }
        expect(album.finding, isFalse);
        expect(album.tracks, isNull);
        for (final label in ['Ghép album', 'Thôi']) {
          final button = find.widgetWithText(SpyPillButton, label);
          expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
          expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
        }
        // Muốn đổi nhạc thì người dùng tự gõ, không có nút gợi ý.
        expect(find.text('Nhanh hơn'), findsNothing);

        await tester.tap(find.text('Ghép album'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(see('Ghép album'), findsNothing);
        expect(see('Nghe'), findsOneWidget);
        expect(see('Ghim'), findsOneWidget);
        expect(shown(tester), text);

        await receive(tester, c, '$text Nữa nè.', album: true);
        c.vesper.trouble = null;
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 1));
        // Thẻ hỏi vừa hiện thì danh sách cuộn xuống tới nó.
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text('Thôi'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(see('Ghép album'), findsNothing);
        expect(see('Nghe'), findsOneWidget);
        await close(tester);
      });
    }

    testWidgets('never splits a letter and takes 2.5 s at most', (
      tester,
    ) async {
      final c = await openChat(tester);
      final long = 'Chào e\u0302\u0301👨‍👩‍👧 ' * 60;
      await receive(tester, c, long);
      final whole = long.characters.toList();
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final part = shown(tester).characters.toList();
        expect(part, whole.take(part.length));
        expect(part.length, lessThan(whole.length));
      }
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(shown(tester), long);
      await close(tester);
    });

    testWidgets('shows in full when tapped', (tester) async {
      final c = await openChat(tester);
      await receive(tester, c, text, album: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(shown(tester), isNot(text));
      await tester.tap(typed);
      await tester.pump();
      expect(shown(tester), text);
      expect(find.text('Đêm mưa', skipOffstage: false), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await close(tester);
    });

    testWidgets('shows in full at once with reduced motion', (tester) async {
      final c = await openChat(tester, still: true);
      await receive(tester, c, text, album: true);
      expect(shown(tester), text);
      expect(find.text('Đêm mưa', skipOffstage: false), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await close(tester);
    });

    testWidgets('does not type again when the panel is reopened', (
      tester,
    ) async {
      final c = await openChat(tester);
      await receive(tester, c, text);
      await tester.pump(const Duration(milliseconds: 300));
      expect(shown(tester), isNot(text));
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(typed, findsNothing);
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(shown(tester), text);
      await tester.pump(const Duration(seconds: 1));
      await close(tester);
    });

    testWidgets('survives a new message and a cleared chat', (tester) async {
      final c = await openChat(tester);
      await receive(tester, c, text);
      await tester.pump(const Duration(milliseconds: 200));
      await c.vesper.send('Ừ');
      await tester.pump();
      expect(shown(tester), text);
      await receive(tester, c, 'Chào lần nữa, $text');
      await tester.pump(const Duration(milliseconds: 200));
      c.vesper.clear();
      await tester.pump();
      expect(typed, findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await close(tester);
    });

    testWidgets('keeps the end in view unless the user scrolled up', (
      tester,
    ) async {
      final c = await openChat(tester);
      final long = 'Chào bạn nhé. ' * 40;
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      await receive(tester, c, 'Mở đầu. ' * 40);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await receive(tester, c, long);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(position().extentAfter, lessThan(60));
      await tester.drag(find.byType(ListView), const Offset(0, 200));
      await tester.pump();
      final kept = position().pixels;
      expect(position().extentAfter, greaterThan(100));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(position().pixels, closeTo(kept, 1));
      await close(tester);
    });

    testWidgets('opens at the newest message and keeps the reading place', (
      tester,
    ) async {
      final c = await openChat(tester);
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> reopen() async {
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await settle();
        await tester.tap(find.text('open'));
        await settle();
      }

      for (var i = 0; i < 20; i++) {
        c.vesper.messages.add(
          VesperMessage(
            mine: i.isEven,
            text: 'Tin $i. ${'dài ' * (i * 9 % 50)}',
          ),
        );
      }
      await reopen();
      expect(position().extentAfter, lessThan(1));
      final latest = find.byTooltip('Tới tin mới nhất');
      expect(latest, findsNothing);

      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await settle();
      final kept = position().pixels;
      expect(latest, findsOneWidget);
      await reopen();
      expect(position().pixels, closeTo(kept, 1));

      await tester.tap(latest);
      await settle();
      expect(position().extentAfter, lessThan(1));
      expect(latest, findsNothing);
      await reopen();
      expect(position().extentAfter, lessThan(1));
      await close(tester);
    });

    group('in the real font', () {
      setUpAll(() async {
        // Phông mặc định của test rộng gấp đôi chữ thật.
        final font = File('assets/fonts/BeVietnamPro-Bold.ttf');
        await (FontLoader(kSpyTextFont)..addFont(
              Future.value(ByteData.sublistView(font.readAsBytesSync())),
            ))
            .load();
      });

      testWidgets('offers fit in English with large text', (tester) async {
        final c = await openChat(tester, width: 320);
        c.locale = 'en';
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await receive(tester, c, text, album: true);
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 1));
        for (final label in ['Make the album', 'Not now']) {
          final box = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(label, skipOffstage: false),
              matching: find.byType(RichText, skipOffstage: false),
              skipOffstage: false,
            ),
          );
          expect(box.didExceedMaxLines, isFalse, reason: label);
        }
        await close(tester);
      });
    });
  });

  testWidgets('vesper can be seen full body or from the chest up', (
    tester,
  ) async {
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    await open(
      tester,
      const Size(390, 844),
      (context) => showVesperPanel(context, c),
    );
    VesperFigure figure() => tester.widget(find.byType(VesperFigure));
    double height() => tester.getSize(find.byType(VesperFigure)).height;
    expect(figure().fullBody, isTrue);
    final full = height();
    await tester.tap(find.text('Nửa người'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(figure().fullBody, isFalse);
    expect(height(), lessThan(full));
    // Vesper tạo dáng khi chuyển sang nửa người và khi phóng to nửa người.
    expect(figure().poses, 1);
    await tester.tap(find.byTooltip('Phóng to Vesper'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(figure().poses, 2);
    await tester.tap(find.byTooltip('Thu nhỏ Vesper'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(figure().poses, 2);
    await tester.tap(find.text('Cả người'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(figure().fullBody, isTrue);
    expect(figure().poses, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('smart dj songs move up and phone rows swipe away', (
    tester,
  ) async {
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    final songs = [_track('A'), _track('B'), _track('C')];
    await c.playTrack(songs.first, queue: songs);
    c.smartDjTracks = [_track('D')];
    await open(
      tester,
      const Size(390, 844),
      (context) => showQueueModal(context, c),
    );
    await tester.tap(find.byTooltip('Đưa lên phần Bạn chọn'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.queue.map((t) => t.title), ['A', 'B', 'C', 'D']);
    expect(find.byTooltip('Đưa lên phần Bạn chọn'), findsNothing);

    await tester.drag(find.text('B'), const Offset(-360, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.queue.map((t) => t.title), ['A', 'C', 'D']);
    expect(find.text('B'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a queued song can be dragged by its handle', (tester) async {
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    final songs = [_track('A'), _track('B'), _track('C'), _track('D')];
    await c.playTrack(songs.first, queue: songs);
    await open(
      tester,
      const Size(1440, 900),
      (context) => showQueueModal(context, c),
    );
    final handle = find.byIcon(Icons.drag_handle_rounded).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, 11));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.queue.map((t) => t.title), ['A', 'C', 'B', 'D']);
    await tester.pumpWidget(const SizedBox());
  });

  test('queue modes can be chosen directly', () async {
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    final songs = [_track('A'), _track('B')];
    await c.playTrack(songs.first, queue: songs);
    c.smartDjTracks = [_track('D')];
    await c.setQueuePlayMode('mix');
    expect(c.queuePlayMode, 'mix');
    await c.setQueuePlayMode('fresh');
    expect(c.queuePlayMode, 'fresh');
    await c.setQueuePlayMode('normal');
    expect(c.queuePlayMode, 'normal');
  });

  for (final (name, size) in [
    ('desktop', const Size(1440, 2400)),
    ('phone', const Size(390, 2400)),
  ]) {
    testWidgets('a pinned album opens its songs on $name', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final c = FerrumController(rustReady: false)..locale = 'vi';
      addTearDown(c.dispose);
      final album = VesperAlbum(title: 'Giai điệu mơ màng', picks: const [])
        ..tracks = [_track('Bài một'), _track('Bài hai'), _track('Bài ba')];
      await c.vesper.pin(album);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: c,
              builder: (_, _) => HomeScreen(controller: c),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      // Bấm thẻ chỉ mở danh sách, chưa phát gì.
      await tester.ensureVisible(find.text('3 bài, 9 phút'));
      await tester.tap(find.text('3 bài, 9 phút'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final dialog = find.byType(Dialog);
      expect(dialog, findsOneWidget);
      for (final title in ['Bài một', 'Bài hai', 'Bài ba', 'Lưu thành album']) {
        expect(
          find.descendant(of: dialog, matching: find.text(title)),
          findsOneWidget,
        );
      }
      expect(c.queue, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(dialog, findsNothing);

      // Nút ▶ phát luôn.
      await tester.tap(find.byTooltip('Phát Giai điệu mơ màng'));
      await tester.pump(const Duration(seconds: 1));
      expect(dialog, findsNothing);
      expect(c.queue.map((t) => t.title), ['Bài một', 'Bài hai', 'Bài ba']);

      // Nút ghim chỉ bỏ ghim.
      await tester.tap(find.byTooltip('Bỏ ghim'));
      await tester.pump(const Duration(seconds: 1));
      expect(dialog, findsNothing);
      expect(c.vesper.pins, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('Daily Mix caps 40 songs to 25 and tops up short groups at the end', () {
    final c = _MixTestController();
    addTearDown(c.dispose);
    final forty = [for (var i = 0; i < 40; i++) _track('Forty $i')];
    final short = [for (var i = 0; i < 6; i++) _track('Short $i')];
    c.extraGroupTracks = [for (var i = 0; i < 20; i++) _track('Extra $i')];

    final groups = c.dailyMixGroupsForHome(() => [forty, short]);
    expect(groups, hasLength(2));
    expect(groups[0], hasLength(FerrumController.mixSize));
    expect(groups[1].length, FerrumController.mixSize);
    expect(
      groups[1].take(6).map((t) => t.title),
      [for (var i = 0; i < 6; i++) 'Short $i'],
    );
    expect(groups[1][6].title, 'Extra 0');
  });

  test('choosing 12 cuts picks to 12 and sends 12 songs on next message', () async {
    final sent = <Map<String, dynamic>>[];
    var replyCount = 0;
    final chat = _chat((payload) async {
      sent.add(payload);
      replyCount++;
      if (replyCount == 1) {
        return {
          'ok': true,
          'reply': 'Bạn muốn mấy bài nè?',
          'albumSizes': [12, 15],
          'premiumAlbumSongs': 30,
          'album': {
            'title': 'Đêm mưa',
            'tracks': [
              for (var i = 0; i < 15; i++) {'title': 'Bài $i', 'artist': 'A'},
            ],
          },
        };
      }
      return {'ok': true, 'reply': 'Đã thêm.', 'album': null};
    });
    addTearDown(chat.dispose);

    await chat.send('nhạc mưa');
    final album = chat.messages.last.album!;
    expect(album.sizes, [12, 15]);
    expect(album.size, 15);
    expect(album.premiumSongs, 30);

    chat.selectSize(album, 12);
    chat.accept(album);
    expect(album.picks, hasLength(12));

    await chat.send('thêm nữa');
    final lastAlbum =
        ((sent.last['messages'] as List)[1] as Map)['album'] as Map;
    expect(lastAlbum['tracks'], hasLength(12));
  });

  test('typing size or yes accepts without calling server; extra words call server', () async {
    var calls = 0;
    Map<String, dynamic> offerAnswer() => {
      'ok': true,
      'reply': 'Bạn muốn mấy bài nè?',
      'albumSizes': [15, 20, 30],
      'album': {
        'title': 'Đêm mưa',
        'tracks': [
          for (var i = 0; i < 30; i++) {'title': 'Bài $i', 'artist': 'A'},
        ],
      },
    };
    final chat = _chat((_) async {
      calls++;
      return offerAnswer();
    });
    addTearDown(chat.dispose);

    await chat.send('nhạc mưa');
    expect(calls, 1);
    await chat.send('20 bài');
    expect(calls, 1);
    expect(chat.messages[1].album!.offer, VesperOffer.accepted);
    expect(chat.messages[1].album!.picks, hasLength(20));

    // Thử trả lời "ừ" khi có sizes.
    await chat.send('nhạc vui');
    expect(calls, 2);
    await chat.send('ừ');
    expect(calls, 2);
    expect(chat.messages[4].album!.offer, VesperOffer.accepted);
    expect(chat.messages[4].album!.picks, hasLength(20));

    // Câu có thêm yêu cầu khác vẫn gửi lên máy chủ.
    await chat.send('nhạc buồn');
    expect(calls, 3);
    await chat.send('20 bài nhưng buồn hơn');
    expect(calls, 4);

    // Các câu tự nhiên có số bài nhận album mà không gọi máy chủ.
    for (final phrase in [
      'ghép 20 bài đi',
      'ừ 20 bài',
      'mình muốn 20 bài',
    ]) {
      final before = calls;
      await chat.send('nhạc đêm');
      expect(calls, before + 1);
      await chat.send(phrase);
      expect(calls, before + 1, reason: phrase);
      expect(chat.currentAlbum!.offer, VesperOffer.accepted);
      expect(chat.currentAlbum!.picks, hasLength(20));
    }

    // "thêm 5 bài" và "ghép album khác 20 bài" vẫn gọi máy chủ.
    for (final phrase in ['thêm 5 bài', 'ghép album khác 20 bài']) {
      final before = calls;
      await chat.send('nhạc chiều');
      expect(calls, before + 1);
      await chat.send(phrase);
      expect(calls, before + 2, reason: phrase);
    }
  });

  test('waiting album sends only the chosen size when user asks for more', () async {
    final sent = <Map<String, dynamic>>[];
    final chat = _chat((payload) async {
      sent.add(payload);
      return {
        'ok': true,
        'reply': 'Bạn muốn mấy bài nè?',
        'albumSizes': [15, 20, 30],
        'album': {
          'title': 'Đêm mưa',
          'tracks': [
            for (var i = 0; i < 30; i++) {'title': 'Bài $i', 'artist': 'A'},
          ],
        },
      };
    });
    addTearDown(chat.dispose);

    await chat.send('nhạc mưa');
    expect(chat.messages.last.album!.offer, VesperOffer.waiting);
    expect(chat.messages.last.album!.size, 20);

    await chat.send('thêm nữa');
    final album =
        ((sent.last['messages'] as List)[1] as Map)['album'] as Map;
    expect(album['tracks'], hasLength(20));
  });

  testWidgets(
    'album offer shows Free and Premium sizes, legacy offer without sizes, and fits 320px large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 1800);
      addTearDown(tester.view.reset);

      final c = FerrumController(rustReady: false)..locale = 'vi';
      addTearDown(c.dispose);
      c.vesper.messages.addAll([
        VesperMessage(
          mine: false,
          text: 'Bạn muốn mấy bài nè?',
          album: VesperAlbum(
            title: 'Đêm mưa Free',
            picks: [for (var i = 0; i < 15; i++) (title: 'F$i', artist: 'A')],
            sizes: const [12, 15],
            premiumSongs: 30,
          ),
        ),
        VesperMessage(
          mine: false,
          text: 'Bạn muốn mấy bài nè?',
          album: VesperAlbum(
            title: 'Đêm mưa Pro',
            picks: [for (var i = 0; i < 30; i++) (title: 'P$i', artist: 'A')],
            sizes: const [15, 20, 30],
          ),
        ),
        VesperMessage(
          mine: false,
          text: 'Ghép album này nha?',
          album: VesperAlbum(
            title: 'Bản cũ',
            picks: [for (var i = 0; i < 9; i++) (title: 'L$i', artist: 'A')],
          ),
        ),
        VesperMessage(
          mine: false,
          text: 'Có 15 bài nha?',
          album: VesperAlbum(
            title: 'Free xin 30',
            picks: [for (var i = 0; i < 15; i++) (title: 'S$i', artist: 'A')],
            premiumSongs: 30,
          ),
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 1800),
              textScaler: TextScaler.linear(1.4),
            ),
            child: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => showVesperPanel(ctx, c),
                  child: const Text('Mở Vesper'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở Vesper'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Bạn muốn mấy bài?'), findsNWidgets(2));
      expect(find.text('12'), findsOneWidget);
      expect(find.text('15'), findsNWidgets(2));
      expect(find.text('20'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      expect(find.text('Premium ghép được tới 30 bài.'), findsNWidgets(2));
      expect(find.text('9 bài'), findsOneWidget);
      expect(find.text('15 bài'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('album mix modal disables Save while hydrating more songs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);

    final pending = Completer<List<TrackItem>>();
    final c = _HydratingMixController(pending);
    addTearDown(c.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showAlbumMixModal(
                ctx,
                c,
                badgeLabel: 'Album Mix',
                title: 'Vũ. Mix',
                subtitle: 'Những bài hay nhất',
                artistName: 'Vũ.',
                tracks: [_track('Lạ Lùng')],
              ),
              child: const Text('Mở'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Đang tìm thêm bài'), findsOneWidget);
    final saveButton = find.widgetWithText(FilledButton, 'Lưu thành album');
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    final playButton = find.widgetWithText(FilledButton, 'Phát');
    expect(tester.widget<FilledButton>(playButton).onPressed, isNotNull);

    pending.complete([_track('Lạ Lùng'), _track('Bước Qua Nhau')]);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('effort defaults to low, persists in store, and is sent in requests', () async {
    final store = LocalStore.memory();
    final sent = <Map<String, dynamic>>[];
    final first = _chat((payload) async {
      sent.add(payload);
      return {'ok': true, 'reply': 'Chào nè!'};
    }, store: store);
    addTearDown(first.dispose);

    expect(first.effort, VesperEffort.low);
    await first.send('chào');
    expect(sent.last['effort'], 'low');

    first.effort = VesperEffort.high;
    await first.send('kể thêm đi');
    expect(sent.last['effort'], 'high');

    // Mở lại với cùng store thì nhớ mức đã chọn.
    final reopened = _chat((_) async => {'ok': true, 'reply': 'Ok'}, store: store);
    addTearDown(reopened.dispose);
    expect(reopened.effort, VesperEffort.high);

    // Giá trị lạ trong store tự quay về low.
    await store.write('vesper_effort', 'extreme');
    final fallback = _chat((_) async => {'ok': true, 'reply': 'Ok'}, store: store);
    addTearDown(fallback.dispose);
    expect(fallback.effort, VesperEffort.low);
  });

  testWidgets(
    'character picker locks unreleased characters, switches effort, and fits 320px large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 844);
      addTearDown(tester.view.reset);

      final c = FerrumController(rustReady: false)
        ..locale = 'vi'
        ..authSession = const AuthSessionDto(
          userId: 'a',
          email: '',
          displayName: 'a',
          authenticated: true,
        );
      addTearDown(c.dispose);
      c.vesper
        ..trouble = null
        ..tokensLeft = 0.62
        ..tokensResetAt = DateTime.now().add(const Duration(hours: 12));

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 844),
              textScaler: TextScaler.linear(1.35),
            ),
            child: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => showVesperPanel(ctx, c),
                  child: const Text('Mở'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      c.vesper
        ..trouble = null
        ..tokensLeft = 0.62
        ..tokensResetAt = DateTime.now().add(const Duration(hours: 12));
      c.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(c.vesper.effort, VesperEffort.low);
      expect(find.text('38%'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(VesperPickerButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Vesper-07'), findsOneWidget);
      expect(find.text('1–2 câu, ít token nhất'), findsOneWidget);

      // Bấm nhân vật đang khóa không đóng bảng và hiện dòng chưa ra mắt.
      await tester.tap(find.text('Scarlet'));
      await tester.pump();
      expect(find.text('Chưa ra mắt nên chưa chọn được'), findsOneWidget);
      expect(find.text('Vesper-07'), findsOneWidget);

      // Đổi mức sang High: bảng vẫn mở, mô tả đổi ngay.
      await tester.tap(find.text('High'));
      await tester.pump();
      expect(c.vesper.effort, VesperEffort.high);
      expect(find.text('5–6 câu trở lên, tốn token nhất'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

class _MixTestController extends FerrumController {
  _MixTestController() : super(rustReady: false);

  List<TrackItem> extraGroupTracks = const [];

  @override
  List<TrackItem> getCachedGroupMix(
    List<String> artists, {
    List<TrackItem> seedTracks = const [],
  }) => FerrumController.dedupeWaveMixTracks(
    [...seedTracks, ...extraGroupTracks],
    limit: FerrumController.mixSize,
  );
}

class _HydratingMixController extends FerrumController {
  _HydratingMixController(this.pending) : super(rustReady: true) {
    locale = 'vi';
  }

  final Completer<List<TrackItem>> pending;

  @override
  List<TrackItem> getCachedArtistMix(
    String artistName, {
    List<TrackItem> seedTracks = const [],
  }) => seedTracks;

  @override
  Future<List<TrackItem>> fetchArtistMix(
    String artistName, {
    List<TrackItem> seedTracks = const [],
  }) => pending.future;
}
