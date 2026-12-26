import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/listening_waves.dart';
import 'package:spytify_ferrum/widgets/mini_theatre_overlay.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/queue_float_button.dart';
import 'package:spytify_ferrum/widgets/sidebar.dart';
import 'package:spytify_ferrum/widgets/splash_screen.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_mark.dart';
import 'package:spytify_ferrum/widgets/theatre_screen.dart';

TrackItem _song(int i) => TrackItem(
  id: 'yt_$i',
  title: 'Bài $i',
  artist: 'Ca sĩ $i',
  album: '',
  durationSecs: BigInt.from(200),
  pathOrUrl: '$i',
  source: TrackSource.youTube,
);

void main() {
  Future<FerrumController> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> play(WidgetTester tester, FerrumController c) async {
    final songs = [for (var i = 0; i < 12; i++) _song(i)];
    await c.playTrack(songs.first, queue: songs);
    await tester.pumpAndSettle();
  }

  testWidgets('the queue opens from a faint button at the middle left', (
    tester,
  ) async {
    final c = await open(tester, const Size(1040, 640));
    final button = find.byType(QueueFloatButton);
    expect(button, findsNothing);

    await play(tester, c);
    expect(button, findsOneWidget);
    void expectBesideMenu() {
      final icon = find.descendant(
        of: button,
        matching: find.byType(AnimatedContainer),
      );
      final menu = tester.getRect(find.byType(SpySidebar));
      expect(tester.getCenter(icon).dy, 320);
      expect(tester.getCenter(icon).dx, menu.right + 8);
      // Nội dung bắt đầu cách menu 16, nút chỉ được lấn tối đa 8.
      expect(tester.getRect(icon).right, lessThanOrEqualTo(menu.right + 24));
    }

    expectBesideMenu();
    expect(
      find.descendant(
        of: find.byType(PlayerBar),
        matching: find.byTooltip('Hàng chờ phát'),
      ),
      findsNothing,
    );

    c.toggleSidebar();
    await tester.pumpAndSettle();
    expectBesideMenu();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('tapping the wave moves to the next unlocked one', (
    tester,
  ) async {
    final c = await open(tester, const Size(1440, 900));
    final logo = tester.getCenter(find.byType(SpyGrainLogo).first);

    // Chưa mở thêm sóng nào thì chỉ báo còn bao lâu nữa.
    await tester.tapAt(logo);
    await tester.pump(const Duration(milliseconds: 500));
    expect(c.waves.selected, SpyWave.ribbon);
    expect(find.text('Nghe thêm 30 phút để mở Mưa đêm'), findsOneWidget);
    await tester.pumpAndSettle();

    c.waves.listened = const Duration(minutes: 65);
    for (final next in [SpyWave.rain, SpyWave.ripple, SpyWave.ribbon]) {
      await tester.tapAt(logo);
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.waves.selected, next);
      expect(find.text(next.label), findsOneWidget);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('cards on the wave page leave the whole logo visible', (
    tester,
  ) async {
    for (final size in const [Size(1440, 900), Size(1920, 1080)]) {
      final c = await open(tester, size);
      await play(tester, c);
      final logo = tester.getRect(find.byType(SpyGrainLogo).first);
      final card = tester.getRect(find.text('Tiếp theo').first);
      expect(card.top, greaterThanOrEqualTo(logo.bottom), reason: '$size');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('player bar keeps song actions together at every width', (
    tester,
  ) async {
    for (final width in const [1040.0, 1200.0, 1440.0, 1920.0]) {
      final c = await open(tester, Size(width, 800));
      await play(tester, c);
      for (final expanded in [false, true]) {
        if (c.sidebarExpanded != expanded) c.toggleSidebar();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$width $expanded');
        Rect at(String tooltip) => tester.getRect(
          find.descendant(
            of: find.byType(PlayerBar),
            matching: find.byTooltip(tooltip),
          ),
        );
        expect(
          at('Thêm vào Album').left - at('Yêu thích').right,
          lessThan(4),
          reason: '$width $expanded',
        );
        final bar = tester.getRect(find.byType(PlayerBar)).width;
        if (bar >= 820) {
          expect(
            at('Tải xuống Offline').left - at('Thêm vào Album').right,
            lessThan(4),
          );
        }
        expect(
          tester.getSize(find.byType(SpySeekBar)).width,
          greaterThan(60),
          reason: '$width $expanded',
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('full theatre covers the app and gives the video the room', (
    tester,
  ) async {
    for (final size in const [Size(1040, 640), Size(1440, 900)]) {
      final c = await open(tester, size);
      await play(tester, c);
      c
        ..openMiniTheatre()
        ..setMiniTheatreSize(MiniTheatreSize.fullscreen);
      await tester.pumpAndSettle();
      expect(find.byType(SpySidebar), findsNothing);
      expect(find.byType(PlayerBar), findsOneWidget);
      expect(
        tester.getSize(find.byType(PlayerBar)).width,
        greaterThan(size.width - 40),
      );
      final wide = TheatreLayout(size, listOpen: false).video;
      final narrow = TheatreLayout(size, listOpen: true).video;
      expect(wide.width / wide.height, moreOrLessEquals(16 / 9));
      expect(wide.width, greaterThan(size.width * 0.6));
      expect(narrow.width, lessThanOrEqualTo(wide.width));

      await tester.tap(find.text('Danh sách'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bài 3'));
      await tester.pumpAndSettle();
      expect(c.snapshot.title, 'Bài 3');
      expect(tester.takeException(), isNull, reason: '$size');

      await tester.tap(find.text('Thu nhỏ'));
      await tester.pumpAndSettle();
      expect(find.byType(SpySidebar), findsOneWidget);
      expect(find.byType(MiniTheatreOverlay), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('opening screen', () {
    Future<FerrumController> start(WidgetTester tester) async {
      final c = FerrumController(rustReady: false)..isBootstrapping = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [SplashScreen(controller: c, onDone: c.markSplashDone)],
          ),
        ),
      );
      return c;
    }

    testWidgets('stays for 1.5 seconds even when the app is ready', (
      tester,
    ) async {
      final c = await start(tester);
      c.isBootstrapping = false;
      await tester.pump(const Duration(milliseconds: 1400));
      expect(find.byType(SpyMark), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.byType(SpyMark), findsNothing);
      expect(c.splashDone, isTrue);
    });

    testWidgets('waits for a slow start but never forever', (tester) async {
      await start(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(SpyMark), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(SpyMark), findsNothing);
    });

    testWidgets('a click skips it', (tester) async {
      await start(tester);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tapAt(const Offset(20, 20), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byType(SpyMark), findsNothing);
    });
  });
}
