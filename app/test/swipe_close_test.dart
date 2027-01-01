import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/recap_modal.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spy_swipe_close.dart';
import 'package:spytify_ferrum/widgets/theater_modal.dart';
import 'package:spytify_ferrum/widgets/vesper_panel.dart';

Future<void> _open(
  WidgetTester tester,
  void Function(BuildContext) show, {
  Size size = const Size(390, 844),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext root;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) {
            root = context;
            return const SizedBox.expand();
          },
        ),
      ),
    ),
  );
  show(root);
  await _run(tester);
}

/// Các màn có hoạt ảnh chạy mãi nên không dùng pumpAndSettle được.
Future<void> _run(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void _dialog(BuildContext context, Widget body, {bool dismissible = true}) =>
    showDialog<void>(
      context: context,
      builder: (_) => SpyDialog(
        palette: FerrumController().palette,
        title: 'Popup',
        scrollable: false,
        dismissible: dismissible,
        body: body,
      ),
    );

Widget _list([ScrollController? scroll]) => SizedBox(
  height: 400,
  child: ListView(
    controller: scroll,
    children: [
      for (var i = 0; i < 30; i++) SizedBox(height: 50, child: Text('bài $i')),
    ],
  ),
);

Future<TestGesture> _pull(
  WidgetTester tester,
  Offset from,
  double dy, {
  int steps = 10,
}) async {
  final finger = await tester.startGesture(from);
  for (var i = 0; i < steps; i++) {
    await finger.moveBy(
      Offset(0, dy / steps),
      timeStamp: Duration(milliseconds: 40 * (i + 1)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  return finger;
}

void main() {
  final title = find.text('Popup');

  testWidgets('dragging down follows the finger and closes', (tester) async {
    await _open(tester, (x) => _dialog(x, const SizedBox(height: 200)));
    final top = tester.getTopLeft(title).dy;
    final finger = await _pull(tester, tester.getCenter(title), 200);
    final dragged = tester.getTopLeft(title).dy;
    expect(dragged - top, closeTo(200, 25));
    await finger.up(timeStamp: const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(title).dy, greaterThan(dragged));
    await _run(tester);
    expect(title, findsNothing);
  });

  testWidgets('a short drag springs back', (tester) async {
    await _open(tester, (x) => _dialog(x, const SizedBox(height: 200)));
    final top = tester.getTopLeft(title).dy;
    final finger = await _pull(tester, tester.getCenter(title), 70);
    await finger.up(timeStamp: const Duration(seconds: 1));
    await _run(tester);
    expect(tester.getTopLeft(title).dy, closeTo(top, 0.01));
  });

  testWidgets('grabbing it while it springs back never leaves it stuck', (
    tester,
  ) async {
    await _open(tester, (x) => _dialog(x, const SizedBox(height: 200)));
    final top = tester.getTopLeft(title).dy;
    var finger = await _pull(tester, tester.getCenter(title), 110);
    await finger.up(timeStamp: const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    finger = await _pull(tester, tester.getCenter(title), 30);
    await finger.moveBy(
      const Offset(0, -60),
      timeStamp: const Duration(milliseconds: 500),
    );
    await finger.up(timeStamp: const Duration(seconds: 2));
    await _run(tester);
    expect(tester.getTopLeft(title).dy, closeTo(top, 0.01));
  });

  testWidgets('a quick flick closes', (tester) async {
    await _open(tester, (x) => _dialog(x, const SizedBox(height: 200)));
    await tester.fling(title, const Offset(0, 90), 1500);
    await _run(tester);
    expect(title, findsNothing);
  });

  testWidgets('the close button slides the popup down without fading', (
    tester,
  ) async {
    await _open(tester, (x) => _dialog(x, const SizedBox(height: 200)));
    final top = tester.getTopLeft(title).dy;
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(title).dy, greaterThan(top + 50));
    final fades = tester.widgetList<FadeTransition>(
      find.ancestor(of: title, matching: find.byType(FadeTransition)),
    );
    expect(fades.every((f) => f.opacity.value == 1), isTrue);
    await _run(tester);
    expect(title, findsNothing);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a list scrolls first and closes only from its top on '
        '${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      final scroll = ScrollController(initialScrollOffset: 300);
      addTearDown(scroll.dispose);
      await _open(tester, (x) => _dialog(x, _list(scroll)));
      final top = tester.getTopLeft(title).dy;
      final middle = tester.getCenter(find.byType(ListView));

      // Đang ở giữa danh sách: kéo quá đầu vẫn không đóng.
      var finger = await _pull(tester, middle, 380);
      expect(tester.getTopLeft(title).dy, closeTo(top, 0.01));
      await finger.up(timeStamp: const Duration(seconds: 1));
      await _run(tester);
      expect(title, findsOneWidget);
      expect(scroll.offset, closeTo(0, 1));

      // Ở đầu danh sách: kéo xuống rồi đẩy lên lại thì popup về, không cuộn.
      finger = await _pull(tester, middle, 100);
      expect(tester.getTopLeft(title).dy, greaterThan(top + 60));
      await finger.moveBy(
        const Offset(0, -50),
        timeStamp: const Duration(milliseconds: 500),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(0, 0.01));
      await finger.up(timeStamp: const Duration(seconds: 2));
      await _run(tester);
      expect(title, findsOneWidget);

      finger = await _pull(tester, middle, 220);
      await finger.up(timeStamp: const Duration(seconds: 1));
      await _run(tester);
      expect(title, findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('scrolling up still works', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await _open(tester, (x) => _dialog(x, _list(scroll)));
    final finger = await _pull(
      tester,
      tester.getCenter(find.byType(ListView)),
      -150,
    );
    await finger.up(timeStamp: const Duration(seconds: 1));
    await _run(tester);
    expect(scroll.offset, greaterThan(100));
  });

  testWidgets('busy popups, vertical sliders and free areas do not close', (
    tester,
  ) async {
    await _open(
      tester,
      (x) => _dialog(x, const SizedBox(height: 200), dismissible: false),
    );
    await tester.fling(title, const Offset(0, 300), 1500);
    await _run(tester);
    expect(title, findsOneWidget);

    var moved = 0.0;
    await _open(
      tester,
      (x) => _dialog(
        x,
        Column(
          children: [
            GestureDetector(
              onVerticalDragUpdate: (d) => moved += d.delta.dy,
              child: const ColoredBox(
                color: Colors.red,
                child: SizedBox(width: 200, height: 150, child: Text('slider')),
              ),
            ),
            SpyNoSwipe(
              child: GestureDetector(
                onPanUpdate: (_) {},
                child: const ColoredBox(
                  color: Colors.blue,
                  child: SizedBox(width: 200, height: 150, child: Text('crop')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.fling(find.text('slider'), const Offset(0, 250), 1500);
    await _run(tester);
    expect(moved, greaterThan(150));
    await tester.fling(find.text('crop'), const Offset(0, 250), 1500);
    await _run(tester);
    expect(find.text('crop'), findsOneWidget);
  });

  testWidgets('with the keyboard open the first swipe only hides it', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await _open(tester, (x) => _dialog(x, TextField(focusNode: focus)));
    focus.requestFocus();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await _run(tester);
    await tester.fling(title, const Offset(0, 300), 1500);
    await _run(tester);
    expect(title, findsOneWidget);
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('wide screens keep the grain effect', (tester) async {
    await _open(
      tester,
      (x) => _dialog(x, const SizedBox(height: 200)),
      size: const Size(1280, 800),
    );
    await tester.fling(title, const Offset(0, 300), 1500);
    await _run(tester);
    expect(title, findsOneWidget);
    expect(find.byType(SpySlideOut), findsNothing);
  });

  final screens = <String, void Function(BuildContext, FerrumController)>{
    'queue': showQueueModal,
    'full screen player': showTheaterModal,
    'Vesper chat': showVesperPanel,
    'recap': showListeningRecap,
  };
  for (final MapEntry(key: name, value: show) in screens.entries) {
    testWidgets('$name swipes away', (tester) async {
      final c = FerrumController();
      await _open(tester, (x) => show(x, c));
      expect(find.byType(SpySwipeClose), findsOneWidget);
      final finger = await _pull(tester, const Offset(195, 150), 300);
      await finger.up(timeStamp: const Duration(seconds: 1));
      await _run(tester);
      expect(find.byType(SpySwipeClose), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
