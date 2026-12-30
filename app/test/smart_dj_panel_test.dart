import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';

TrackItem _track(String title, String artist) => TrackItem(
  id: title,
  title: title,
  artist: artist,
  album: '',
  durationSecs: BigInt.from(180),
  pathOrUrl: title,
  source: TrackSource.youTube,
);

void main() {
  Future<FerrumController> open(
    WidgetTester tester,
    Size size,
    Future<void> Function(BuildContext, FerrumController) show,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context, c),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    return c;
  }

  Future<void> tapOpen(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  for (final (name, size) in [
    ('desktop', const Size(1440, 1400)),
    ('small phone', const Size(320, 1400)),
  ]) {
    testWidgets('every music style is visible and filters picks on $name', (
      tester,
    ) async {
      final c = await open(tester, size, showQueueModal);
      await tapOpen(tester);
      c.smartDjTracks = [
        _track('Nơi Này Có Anh', 'Sơn Tùng M-TP'),
        _track('Shape of You', 'Ed Sheeran'),
      ];
      c.notifyListeners();
      await tester.pump();
      for (final style in [
        'Tự động',
        'V-Pop',
        'US-UK',
        'K-Pop',
        'J-Pop',
        'C-Pop',
      ]) {
        expect(find.text(style).hitTestable(), findsOneWidget);
      }
      expect(find.text('2 bài gợi ý'), findsOneWidget);

      await tester.tap(find.text('V-Pop'));
      await tester.pump(const Duration(seconds: 1));
      expect(c.smartDjLanguage, 'vi');
      expect(find.text('Nơi Này Có Anh'), findsOneWidget);
      expect(find.text('Shape of You'), findsNothing);

      await tester.tap(find.text('K-Pop'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Chưa tìm được bài K-Pop'), findsOneWidget);
      expect(find.text('Thêm hết'), findsNothing);

      await tester.tap(find.text('Bài mới'));
      await tester.pump(const Duration(seconds: 1));
      expect(c.queuePlayMode, 'fresh');
      await tester.tap(find.text('Tuần tự'));
      await tester.pump(const Duration(seconds: 1));
      expect(c.queuePlayMode, 'normal');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('adding to an album says what happened', (tester) async {
    final c = await open(
      tester,
      const Size(390, 844),
      (context, c) =>
          showAddToAlbumDialog(context, c, _track('Lemon', 'Kenshi Yonezu')),
    );
    await c.createAlbum('Đêm');
    await tapOpen(tester);
    await tester.tap(find.text('Đêm'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Đã thêm "Lemon" vào Album.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
