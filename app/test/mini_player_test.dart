import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/cover_pixels.dart';
import 'package:spytify_ferrum/widgets/mini_player.dart';

void main() {
  test('the most vivid cover colours come first', () {
    final pixels = <int>[];
    for (var i = 0; i < 10; i++) {
      pixels.addAll([90, 90, 90, 255]);
    }
    pixels.addAll([250, 20, 60, 255, 60, 70, 80, 255]);
    final colors = vividCoverColors(
      ByteData.sublistView(Uint8List.fromList(pixels)),
    );
    expect(colors, const [
      Color.fromARGB(255, 250, 20, 60),
      Color.fromARGB(255, 60, 70, 80),
    ]);
  });

  testWidgets('the pinned player fits its window and can like the song', (
    tester,
  ) async {
    tester.view.physicalSize = kMiniPlayerSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: c,
          builder: (_, _) => SpyMiniPlayer(controller: c),
        ),
      ),
    );
    expect(find.text('Chưa phát bài nào'), findsOneWidget);
    expect(find.byType(CoverCornerPixels), findsOneWidget);

    final song = TrackItem(
      id: 'yt_1',
      title: 'Một bài hát có cái tên rất là dài để thử tràn chữ',
      artist: 'Ca sĩ',
      album: '',
      durationSecs: BigInt.from(200),
      pathOrUrl: '1',
      source: TrackSource.youTube,
    );
    await c.playTrack(song, queue: [song]);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.favorite_border_rounded));
    await tester.pump();
    expect(c.favoriteIds, contains('yt_1'));
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
