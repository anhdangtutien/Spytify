import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/lyrics.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

void main() {
  for (final size in const [Size(390, 844), Size(320, 480), Size(844, 390)]) {
    testWidgets('màn hình chờ có bản đầy đủ và bản tối giản, $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final c = FerrumController(rustReady: false)
        ..locale = 'vi'
        ..splashDone = true;
      await tester.pumpWidget(SpytifyFerrumApp(controller: c));
      final track = TrackItem(
        id: 'a',
        title: 'Bài mẫu',
        artist: 'Ca sĩ',
        album: '',
        durationSecs: BigInt.from(200),
        pathOrUrl: 'a',
        source: TrackSource.catalog,
      );
      await c.playTrack(track, queue: [track]);
      c
        ..openStandby()
        ..currentLyrics = const LyricsDataDto(
          synced: true,
          plainText: '',
          source: '',
          lines: [
            LyricLineDto(timeSecs: 0, text: 'Câu đang hát'),
            LyricLineDto(timeSecs: 900, text: 'Câu kế'),
          ],
        );
      await tester.pump(const Duration(seconds: 1));
      if (size.height > 600) {
        expect(find.byKey(const ValueKey('standby-lyric')), findsOneWidget);
      }

      await tester.tap(find.byTooltip('Tối giản, đỡ tốn pin'));
      await tester.pumpFrames(
        tester.widget(find.byType(SpytifyFerrumApp)),
        const Duration(seconds: 1),
      );
      expect(find.byKey(const ValueKey('standby-dot-clock')), findsOneWidget);
      expect(find.byKey(const ValueKey('standby-full')), findsNothing);

      await tester.tap(find.byTooltip('Bản đầy đủ'));
      await tester.pumpFrames(
        tester.widget(find.byType(SpytifyFerrumApp)),
        const Duration(seconds: 1),
      );
      expect(find.byKey(const ValueKey('standby-minimal')), findsNothing);

      c.closeStandby();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
    });
  }
}
