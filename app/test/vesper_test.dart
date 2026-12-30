import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/services/local_store.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_chat.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/vesper_figure.dart';
import 'package:spytify_ferrum/widgets/vesper_panel.dart';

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
}) => VesperChat(
  post: post,
  find: (pick) async => pick.title == 'Mất' ? null : _track(pick.title),
  recent: () => recent,
  store: store ?? LocalStore.memory(),
  account: account ?? () => 'a',
  pinStore: pinStore ?? MemoryVesperPinStore(),
  onPinsChanged: onPinsChanged ?? () {},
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
    };
    await chat.send('Chào');
    expect(chat.tokensLeft, 0.75);
    answer = {
      '_httpError': true,
      'status': 429,
      'error': 'Daily AI limit reached',
    };
    await chat.send('Nữa');
    expect(chat.tokensLeft, 0);
    expect(chat.error, contains('token'));
    chat.clear();
    expect(chat.tokensLeft, isNull);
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
        ..tokensLeft = 0.004;
      await tester.tap(find.text('Nửa người'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Còn 1% token hôm nay'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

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
    await tester.tap(find.text('Cả người'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(figure().fullBody, isTrue);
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
}
