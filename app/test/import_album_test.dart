import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/playlist_import.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/import_album_dialog.dart';

TrackItem _track(int index, {required bool playable}) => TrackItem(
  id: playable ? 'yt_$index' : 'import_$index',
  title: 'Bài $index',
  artist: 'Ca sĩ',
  album: '',
  durationSecs: BigInt.from(200),
  pathOrUrl: playable ? '$index' : '',
  source: playable ? TrackSource.youTube : TrackSource.catalog,
);

class _Controller extends FerrumController {
  _Controller() : super(rustReady: false);

  int size = 12;
  int? missingAt;
  String? error;

  @override
  Future<ExternalPlaylistResult> readExternalPlaylist(String url) async {
    if (error != null) throw error!;
    return ExternalPlaylistResult(
      provider: 'deezer',
      title: 'Đêm',
      coverArt: 'cover',
      tracks: [for (var i = 0; i < size; i++) _track(i, playable: false)],
      total: size,
      needsMatch: true,
    );
  }

  @override
  Future<TrackItem?> matchExternalTrack(TrackItem track) async {
    final index = int.parse(track.id.split('_').last);
    // Bài đầu trả về chậm nhất, thứ tự trong album vẫn phải giữ nguyên.
    await Future<void>.delayed(Duration(milliseconds: (size - index) * 3));
    return index == missingAt ? null : _track(index, playable: true);
  }
}

void main() {
  test('Recognizes links by their host', () {
    ImportService? of(String link) => ImportService.ofLink(link);
    expect(
      of('https://music.youtube.com/playlist?list=PL1'),
      ImportService.youTubeMusic,
    );
    expect(of('on.soundcloud.com/abc'), ImportService.soundCloud);
    expect(of('https://open.spotify.com/album/1'), ImportService.spotify);
    expect(of('https://link.deezer.com/s/1'), ImportService.deezer);
    expect(of('https://audius.co/a/playlist/b'), ImportService.audius);
    expect(of('https://notdeezer.com/album/1'), isNull);
    expect(of('nhạc buồn'), isNull);
  });

  test('Keeps the song order and lists songs without a match', () async {
    final c = _Controller()..missingAt = 4;
    final steps = <int>[];
    final result = await c.importPlaylistUrl(
      'x',
      onProgress: (done, _) => steps.add(done),
    );
    expect(result!.missing, ['Bài 4 - Ca sĩ']);
    expect((result.added, result.total), (11, 12));
    expect(c.selectedAlbumTracks.map((t) => t.id), [
      for (var i = 0; i < 12; i++)
        if (i != 4) 'yt_$i',
    ]);
    expect(c.albums.first.name, 'Đêm');
    expect(c.albums.first.coverArt, 'cover');
    expect(steps, [for (var i = 0; i <= 12; i++) i]);
  });

  test('Makes no album when stopped', () async {
    final c = _Controller();
    final before = c.albums.length;
    var stop = false;
    final result = await c.importPlaylistUrl(
      'x',
      onProgress: (done, _) => stop = done >= 2,
      cancelled: () => stop,
    );
    expect(result, isNull);
    expect(c.albums.length, before);
  });

  testWidgets('The dialog shows errors, then the songs it missed', (
    tester,
  ) async {
    final c = _Controller()
      ..locale = 'vi'
      ..error = 'Danh sách riêng tư'
      ..missingAt = 0;
    await tester.pumpWidget(SpytifyFerrumApp(controller: c));
    await tester.pumpAndSettle();
    showImportAlbumDialog(tester.element(find.byType(Scaffold).first), c);
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    Finder inDialog(Finder f) => find.descendant(of: dialog, matching: f);
    final submit = inDialog(find.widgetWithText(FilledButton, 'Nhập album'));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.enterText(
      inDialog(find.byType(TextField)).first,
      'https://www.deezer.com/playlist/1',
    );
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Danh sách riêng tư'), findsOneWidget);

    c.error = null;
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Đã nhập 11/12 bài'), findsOneWidget);
    expect(find.text('Bài 0 - Ca sĩ'), findsOneWidget);
    await tester.tap(find.text('Mở album'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });
}
