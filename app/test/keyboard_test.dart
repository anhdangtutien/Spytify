import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/top_bar.dart';

void main() {
  Future<FerrumController> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: c));
    await tester.pumpAndSettle();
    final song = TrackItem(
      id: 'yt_1',
      title: 'Bài 1',
      artist: 'Ca sĩ',
      album: '',
      durationSecs: BigInt.from(200),
      pathOrUrl: '1',
      source: TrackSource.youTube,
    );
    await c.playTrack(song, queue: [song]);
    await tester.pumpAndSettle();
    return c;
  }

  FocusNode focused() => FocusManager.instance.primaryFocus!;

  bool onButton() =>
      Actions.maybeFind<ActivateIntent>(focused().context!) != null;

  /// Đi bằng Tab tới một nút trên trang, như người dùng bàn phím.
  Future<FocusNode> tabToButton(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      if (onButton()) return focused();
    }
    fail('Tab không tới được nút nào');
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  final views = <String, void Function(FerrumController)>{
    'full video': (c) => c
      ..openMiniTheatre()
      ..setMiniTheatreSize(MiniTheatreSize.fullscreen),
    'karaoke': (c) => c.openKaraokeOverlay(),
  };
  for (final MapEntry(key: name, value: show) in views.entries) {
    testWidgets('$name takes the keys away from the page behind', (
      tester,
    ) async {
      final c = await open(tester);
      final behind = await tabToButton(tester);
      show(c);
      await tester.pumpAndSettle();
      expect(behind.hasFocus, isFalse);

      final playing = c.snapshot.isPlaying;
      await press(tester, LogicalKeyboardKey.space);
      expect(c.snapshot.isPlaying, !playing);
      expect(find.byType(Dialog), findsNothing);

      final volume = c.snapshot.volume;
      await press(tester, LogicalKeyboardKey.keyM);
      expect(c.snapshot.volume, isNot(volume));

      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(behind.hasFocus, isFalse);
      }
    });
  }

  testWidgets('space plays or pauses and arrows seek without moving focus', (
    tester,
  ) async {
    final c = await open(tester);
    final start = focused();
    final playing = c.snapshot.isPlaying;
    await press(tester, LogicalKeyboardKey.space);
    expect(c.snapshot.isPlaying, !playing);

    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(c.snapshot.positionSec, 5);
    expect(focused(), start);
  });

  testWidgets('holding space only counts once', (tester) async {
    final c = await open(tester);
    final playing = c.snapshot.isPlaying;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(c.snapshot.isPlaying, !playing);
  });

  testWidgets('space presses the button reached with Tab', (tester) async {
    final c = await open(tester);
    showDialog<void>(
      context: tester.element(find.byType(Scaffold).first),
      builder: (context) => Dialog(
        child: TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Xong'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tabToButton(tester);
    final playing = c.snapshot.isPlaying;
    await press(tester, LogicalKeyboardKey.space);
    expect(find.text('Xong'), findsNothing);
    expect(c.snapshot.isPlaying, playing);
  });

  testWidgets('space in the search box does not touch the song', (
    tester,
  ) async {
    final c = await open(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(SpyTopBar),
        matching: find.byType(EditableText),
      ),
    );
    await tester.pump();
    final playing = c.snapshot.isPlaying;
    // Không bị chặn thì hệ điều hành mới chèn dấu cách vào ô.
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.space), isFalse);
    expect(c.snapshot.isPlaying, playing);
    await tester.pumpAndSettle();
  });

  testWidgets('escape closes the window before the video behind it', (
    tester,
  ) async {
    final c = await open(tester);
    c.openMiniTheatre();
    await tester.pumpAndSettle();
    showDialog<void>(
      context: tester.element(find.byType(Scaffold).first),
      builder: (_) => const Dialog(child: Text('Cửa sổ')),
    );
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Cửa sổ'), findsNothing);
    expect(c.miniTheatreOpen, isTrue);
    await press(tester, LogicalKeyboardKey.escape);
    expect(c.miniTheatreOpen, isFalse);
  });
}
