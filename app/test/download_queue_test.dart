import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';

/// Mỗi bài chỉ tải xong khi test cho phép.
class _SlowController extends FerrumController {
  _SlowController() : super(rustReady: false);

  final List<TrackItem> asked = [];
  Completer<bool> _gate = Completer();

  void finishSong({bool ok = true}) {
    final gate = _gate;
    _gate = Completer();
    gate.complete(ok);
  }

  @override
  Future<void> downloadTrackOffline(
    TrackItem track, {
    bool skipDuplicates = true,
  }) async {
    asked.add(track);
    if (await _gate.future) downloadedTrackIds.add(track.id);
  }
}

final _songs = [
  for (var i = 1; i <= 3; i++)
    TrackItem(
      id: 'yt_$i',
      title: 'Bài $i',
      artist: 'Ca sĩ',
      album: '',
      durationSecs: BigInt.from(200),
      pathOrUrl: 'yt_$i',
      source: TrackSource.youTube,
    ),
];

void main() {
  Future<_SlowController> start(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 59, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(tester.view.reset);
    final controller = _SlowController()..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    unawaited(
      showAlbumDownloadOptionsModal(
        tester.element(find.byType(Scaffold).first),
        controller,
        albumId: 'a',
        albumTitle: 'Đêm',
        tracks: _songs,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tải 3 bài'));
    // Vòng xoay chạy mãi nên không chờ đứng yên được.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Đang tải bài 1 trên 3'), findsOneWidget);
    return controller;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Dialog), findsNothing);
  }

  testWidgets('X closes the window and the album keeps downloading', (
    tester,
  ) async {
    final controller = await start(tester);
    await close(tester);

    controller.finishSong();
    await tester.pump();
    expect(controller.asked, hasLength(2));
    expect(find.text('1/3'), findsOneWidget);

    await tester.tap(find.text('Đang tải Đêm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Đang tải bài 2 trên 3'), findsOneWidget);

    controller.finishSong();
    await tester.pump();
    controller.finishSong();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(DownloadPill), findsNothing);
    expect(find.textContaining('Đã hoàn tất tải 3 bài'), findsOneWidget);
    expect(controller.downloadedTrackIds, hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('A song that failed after closing is still reported', (
    tester,
  ) async {
    final controller = await start(tester);
    await close(tester);
    controller.finishSong(ok: false);
    await tester.pump();
    controller.finishSong();
    await tester.pump();
    controller.finishSong();
    await tester.pumpAndSettle();
    expect(find.textContaining('Đã hoàn tất'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 4));

    await tester.tap(find.text('Tải chưa đủ: Đêm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 bài chưa tải được'), findsOneWidget);
    expect(find.text('Tải 1 bài'), findsOneWidget);
    await close(tester);
    expect(find.byType(DownloadPill), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
