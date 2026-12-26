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
        of: find.byType(ReorderableListView),
        matching: find.text(title),
      );
      expect(row('Bài Spytify'), findsOneWidget);

      await tester.tap(find.text('Spytify'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(row('Bài Spytify'), findsNothing);
      expect(row('Bài YouTube'), findsOneWidget);
      expect(row('Bài trên máy'), findsOneWidget);

      await tester.tap(find.text('Spytify'));
      await tester.tap(find.text('Local'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(row('Bài Spytify'), findsOneWidget);
      expect(row('Bài trên máy'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
