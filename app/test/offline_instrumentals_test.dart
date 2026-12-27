import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/services/offline_instrumentals.dart';
import 'package:spytify_ferrum/src/rust/lyrics.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';

TrackItem _track(
  String id, {
  String title = 'Chăm Hoa',
  String artist = 'MONO',
  int secs = 200,
  String path = 'x',
  TrackSource source = TrackSource.youTube,
}) => TrackItem(
  id: id,
  title: title,
  artist: artist,
  album: '',
  durationSecs: BigInt.from(secs),
  pathOrUrl: path,
  source: source,
);

void main() {
  test('finds the saved instrumental for the same recording only', () {
    final dir = Directory.systemTemp.createTempSync('instrumental');
    addTearDown(
      () => dir.existsSync() ? dir.deleteSync(recursive: true) : null,
    );
    final file = File('${dir.path}/MONO - Chăm Hoa (Instrumental).m4a')
      ..writeAsStringSync('x');
    final library = OfflineInstrumentals()
      ..add(
        OfflineInstrumental(
          original: _track('yt_a'),
          path: file.path,
          songKey: 'chăm hoa',
          sourceUrl: 'url-a',
        ),
      );
    OfflineInstrumental? find(TrackItem track, {String? url}) =>
        library.find(track, songKey: 'chăm hoa', sourceUrl: url);

    expect(find(_track('yt_a')), isNotNull);
    expect(find(_track('loc_a', secs: 0), url: 'url-a'), isNotNull);
    expect(
      find(_track('loc_b', title: 'MONO - Chăm Hoa', artist: 'Local Audio')),
      isNotNull,
    );
    expect(find(_track('yt_b', secs: 260)), isNull);
    expect(find(_track('yt_c', artist: 'Ca sĩ khác')), isNull);
    expect(library.at(file.path.toUpperCase()), isNotNull);

    file.deleteSync();
    expect(find(_track('yt_a')), isNull);
  });

  test('lyrics are kept with the saved instrumental', () {
    final saved = OfflineInstrumental(
      original: _track('yt_a'),
      path: '/m/a.m4a',
      songKey: 'chăm hoa',
      lyrics: const LyricsDataDto(
        synced: true,
        lines: [LyricLineDto(timeSecs: 3, text: 'Câu một')],
        plainText: 'Câu một',
        source: 'LRCLIB',
      ),
    );
    final json = jsonDecode(jsonEncode(saved.toJson((t) => {'id': t.id})));
    final read = OfflineInstrumental.fromJson(json, (_) => _track('yt_a'))!;
    expect(read.path, '/m/a.m4a');
    expect(read.lyrics!.synced, isTrue);
    expect(read.lyrics!.lines.single, saved.lyrics!.lines.single);
    expect(OfflineInstrumental.fromJson({'path': 1}, (_) => null), isNull);
  });

  for (final size in const [Size(1440, 900), Size(390, 700)]) {
    testWidgets('says when no instrumental exists at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(Scaffold).first);
      showDownloadOptionsModal(context, controller, _track('yt_a'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tải kèm video'));
      await tester.pumpAndSettle();
      final instrumentalToggle = find.byType(CheckboxListTile).first;
      await tester.ensureVisible(instrumentalToggle);
      await tester.pumpAndSettle();
      await tester.tap(instrumentalToggle);
      await tester.pumpAndSettle();
      expect(find.text('1080p'), findsOneWidget, reason: 'video stays chosen');
      await tester.ensureVisible(find.text('Chỉ tải nhạc'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chỉ tải nhạc'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<CheckboxListTile>(instrumentalToggle).value,
        isTrue,
      );
      await tester.tap(find.text('Tải xuống ngay'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Không tìm thấy bản không lời'),
        findsOneWidget,
      );
      expect(controller.isTrackDownloaded(_track('yt_a')), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
