import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';

TrackItem _track(String id, String artist, {TrackSource? source}) => TrackItem(
  id: id,
  title: 'Golden',
  artist: artist,
  album: '',
  durationSecs: BigInt.from(194),
  pathOrUrl: id,
  source: source ?? TrackSource.youTube,
);

void main() {
  for (final compact in [false, true]) {
    testWidgets('A finished download shows a tick, compact: $compact', (
      tester,
    ) async {
      final controller = FerrumController(rustReady: false)..locale = 'vi';
      final track = _track('yt_a', 'HUNTR/X');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => SpyTrackRow(
                controller: controller,
                track: track,
                number: 1,
                compact: compact,
                onPlay: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      await controller.downloadTrackOffline(track);
      await tester.pump();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.download_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  test('A song with the same name by another artist has no tick', () {
    final controller = FerrumController(rustReady: false)
      ..localTracks = [_track('loc_1', 'HUNTR/X', source: TrackSource.local)];
    expect(controller.isTrackDownloaded(_track('yt_a', 'HUNTR/X')), isTrue);
    expect(controller.isTrackDownloaded(_track('yt_b', 'Jungkook')), isFalse);
  });
}
