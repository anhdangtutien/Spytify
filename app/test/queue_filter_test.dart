import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';

TrackItem _track(String title, TrackSource source) => TrackItem(
  id: title,
  title: title,
  artist: 'Ca sĩ',
  album: '',
  durationSecs: BigInt.from(180),
  pathOrUrl: title,
  source: source,
);

void main() {
  for (final (name, size) in [
    ('desktop', const Size(1440, 900)),
    ('phone', const Size(390, 844)),
  ]) {
    testWidgets('the queue filters Spytify songs on their own on $name', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final c = FerrumController(rustReady: false)..locale = 'vi';
      addTearDown(c.dispose);
      final songs = [
        _track('Bài YouTube', TrackSource.youTube),
        _track('Bài Spytify', TrackSource.catalog),
        _track('Bài trên máy', TrackSource.local),
      ];
      await c.playTrack(songs.first, queue: songs);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showQueueModal(context, c),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      Finder row(String title) => find.descendant(
        of: find.byType(SliverReorderableList),
        matching: find.text(title),
      );
      expect(row('Bài Spytify'), findsOneWidget);
      expect(row('Bài trên máy'), findsOneWidget);

      final spytifyTab = find.text('Spytify 1');
      await tester.ensureVisible(spytifyTab);
      await tester.pumpAndSettle();
      await tester.tap(spytifyTab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(row('Bài Spytify'), findsOneWidget);
      expect(row('Bài trên máy'), findsNothing);

      await tester.ensureVisible(find.text('Tất cả'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tất cả'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(row('Bài Spytify'), findsOneWidget);
      expect(row('Bài trên máy'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('dragging reorders upcoming songs in queue', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    final songs = [
      _track('A', TrackSource.youTube),
      _track('B', TrackSource.youTube),
      _track('C', TrackSource.youTube),
      _track('D', TrackSource.youTube),
    ];
    await c.playTrack(songs.first, queue: songs);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showQueueModal(context, c),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Danh sách tiếp theo đang hiện B, C, D (sau bài đang phát A).
    Future<List<String>> drag(int from, int to) async {
      final list = tester.widget<SliverReorderableList>(
        find.byType(SliverReorderableList),
      );
      list.onReorderItem!(from, to);
      await tester.pump(const Duration(milliseconds: 300));
      return [for (final t in c.queue) t.title];
    }

    expect(await drag(0, 1), ['A', 'C', 'B', 'D']);
    expect(await drag(1, 0), ['A', 'B', 'C', 'D']);
    await tester.pumpWidget(const SizedBox());
  });
}
