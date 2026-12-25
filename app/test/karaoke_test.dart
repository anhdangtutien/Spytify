import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/lyrics.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/karaoke_lyrics.dart';
import 'package:spytify_ferrum/widgets/karaoke_modal.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/theater_modal.dart';

const _long =
    'Một câu hát rất dài để kiểm tra chữ tự thu nhỏ lại khi không còn đủ chỗ '
    'trên màn hình của người nghe trong đêm mưa';

Future<FerrumController> _start(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = FerrumController(rustReady: false)..locale = 'vi';
  await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
  await tester.pumpAndSettle();
  final track = TrackItem(
    id: 'dQw4w9WgXcQ',
    title: 'Bài thử',
    artist: 'Ca sĩ',
    album: '',
    durationSecs: BigInt.from(200),
    pathOrUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    source: TrackSource.youTube,
  );
  await controller.playTrack(track, queue: [track]);
  return controller;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUpAll(() async {
    for (final (family, files) in [
      (kSpyTextFont, ['BeVietnamPro-Regular', 'BeVietnamPro-Bold']),
      (kSpyDisplayFont, ['Phudu-Bold', 'Phudu-ExtraBold']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
      }
      await loader.load();
    }
  });

  test('words light up across the line and stop before long breaks', () {
    int sung(double elapsed, double line) =>
        estimateSungWords(wordCount: 8, elapsed: elapsed, lineSecs: line);
    expect(sung(-1, 4), 0);
    expect(sung(1.72, 4), 4);
    expect(sung(3.5, 4), 8);
    expect(sung(7, 60), 8);
  });

  for (final size in const [Size(1440, 900), Size(1040, 640)]) {
    testWidgets('karaoke fills a ${size.width.toInt()} window', (tester) async {
      final controller = await _start(tester, size);
      controller.openKaraokeOverlay();
      await _settle(tester);
      expect(tester.getSize(find.byType(KaraokeOverlay)), size);
      expect(find.byType(PlayerBar), findsNothing);
      expect(find.text('Lời 0,0 giây'), findsOneWidget);
      await tester.tap(find.byTooltip('Lời nhanh lên 0,5 giây'));
      await tester.pump();
      expect(find.text('Lời +0,5 giây'), findsOneWidget);

      controller.currentLyrics = const LyricsDataDto(
        synced: true,
        lines: [
          LyricLineDto(timeSecs: 0, text: _long),
          LyricLineDto(timeSecs: 20, text: _long),
          LyricLineDto(timeSecs: 40, text: ''),
        ],
        plainText: '',
        source: '',
      );
      controller.setLocale('en');
      await _settle(tester);
      expect(find.text('Remove vocals').evaluate().isEmpty, size.width < 1180);
      expect(find.text('Lyrics +0.5 s'), findsOneWidget);
      expect(tester.takeException(), isNull);

      controller.currentLyrics = const LyricsDataDto(
        synced: false,
        lines: [],
        plainText: 'Plain words',
        source: '',
      );
      controller.setSection(NavSection.search);
      await _settle(tester);
      expect(find.text('Plain words'), findsOneWidget);

      controller.closeKaraokeOverlay();
      await _settle(tester);
      expect(find.byType(KaraokeOverlay), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tapping a lyric line seeks to it', (tester) async {
    final controller = await _start(tester, const Size(1440, 900));
    controller.openKaraokeOverlay();
    await _settle(tester);
    await tester.tap(find.text('To tell you how I feel'));
    await _settle(tester);
    expect(controller.snapshot.positionSec, closeTo(8, 1));
  });

  testWidgets('the phone player shows long lyrics on a short screen', (
    tester,
  ) async {
    final controller = await _start(tester, const Size(360, 640));
    showTheaterModal(tester.element(find.byType(Scaffold).first), controller);
    await _settle(tester);
    controller.currentLyrics = const LyricsDataDto(
      synced: true,
      lines: [
        LyricLineDto(timeSecs: 0, text: _long),
        LyricLineDto(timeSecs: 20, text: _long),
      ],
      plainText: '',
      source: '',
    );
    controller.setLocale('en');
    await _settle(tester);
    expect(find.text(_long), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
