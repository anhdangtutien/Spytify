import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';

TrackItem _track(String title) => TrackItem(
  id: title,
  title: title,
  artist: 'Ca sĩ',
  album: '',
  durationSecs: BigInt.from(180),
  pathOrUrl: title,
  source: TrackSource.youTube,
);

/// Dựng màn điện thoại 390x844. [scale] khác 1 thì thu nhỏ như khung xem thử
/// `run mobile` trên Windows.
Future<FerrumController> _open(
  WidgetTester tester,
  double scale,
  Widget Function(BuildContext context, FerrumController c) home,
) async {
  const phone = Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = phone * scale;
  addTearDown(tester.view.reset);
  final c = FerrumController(rustReady: false)..locale = 'vi';
  addTearDown(c.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => FittedBox(
        child: SizedBox.fromSize(
          size: phone,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(size: phone),
            child: child!,
          ),
        ),
      ),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: c,
          builder: (context, _) => home(context, c),
        ),
      ),
    ),
  );
  return c;
}

/// Nhấn chuột trái, giữ [hold], rồi kéo xuống [distance].
Future<void> _mouseDrag(
  WidgetTester tester,
  Offset from, {
  required Duration hold,
  required double distance,
}) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: from);
  await tester.pump(const Duration(milliseconds: 100));
  await mouse.down(from);
  await tester.pump(hold ~/ 2);
  // Tay người luôn làm chuột nhích một chút trong lúc giữ.
  await mouse.moveBy(const Offset(2, 1));
  await tester.pump(hold ~/ 2);
  for (var i = 0; i < 10; i++) {
    await mouse.moveBy(Offset(0, distance / 10));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(milliseconds: 300));
  await mouse.up();
  await mouse.removePointer();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final scale in const [1.0, 0.7, 1.4]) {
    testWidgets('chuột kéo được bài trong hàng chờ, cỡ $scale', (tester) async {
      final c = await _open(
        tester,
        scale,
        (context, c) => TextButton(
          onPressed: () => showQueueModal(context, c),
          child: const Text('open'),
        ),
      );
      final songs = [for (final t in 'ABCDE'.split('')) _track(t)];
      await c.playTrack(songs.first, queue: songs);
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      List<String> order() => [for (final t in c.queue) t.title];
      Finder row(String t) => find.descendant(
        of: find.byType(SliverReorderableList),
        matching: find.text(t),
      );
      final step =
          tester.getCenter(row('C')).dy - tester.getCenter(row('B')).dy;

      // Tay nắm: kéo được ngay.
      await _mouseDrag(
        tester,
        tester.getCenter(find.byIcon(Icons.drag_handle_rounded).first),
        hold: const Duration(milliseconds: 20),
        distance: step,
      );
      expect(order(), ['A', 'C', 'B', 'D', 'E']);

      // Giữ chuột ở tên bài cũng kéo được.
      await _mouseDrag(
        tester,
        tester.getCenter(row('C')),
        hold: const Duration(milliseconds: 700),
        distance: step,
      );
      expect(order(), ['A', 'B', 'C', 'D', 'E']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('chuột kéo được bài yêu thích, cỡ $scale', (tester) async {
      final c = await _open(
        tester,
        scale,
        (_, c) => LibraryScreen(controller: c, compact: true),
      );
      c.favorites = [for (final t in 'ABCD'.split('')) _track(t)];
      c.setLibraryTab(0);
      await tester.pumpAndSettle();
      final step =
          tester.getCenter(find.text('B')).dy -
          tester.getCenter(find.text('A')).dy;
      await _mouseDrag(
        tester,
        tester.getCenter(find.text('A')),
        hold: const Duration(milliseconds: 700),
        distance: step,
      );
      expect([for (final t in c.favorites) t.title], ['B', 'A', 'C', 'D']);
      // Bấm mà chuột hơi rung vẫn là bấm phát, không phải kéo.
      final click = await tester.startGesture(
        tester.getCenter(find.text('C')),
        kind: PointerDeviceKind.mouse,
      );
      await click.moveBy(const Offset(0, 3));
      await click.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.snapshot.title, 'C');
      expect([for (final t in c.favorites) t.title], ['B', 'A', 'C', 'D']);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
