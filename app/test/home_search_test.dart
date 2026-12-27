import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

class _FriendsController extends FerrumController {
  _FriendsController() : super(rustReady: false) {
    locale = 'vi';
  }

  @override
  List<PeerPresenceState> get listeningFriends => [
    PeerPresenceState(
      id: '1',
      username: 'meo',
      displayName: 'Mèo Mun',
      status: 'online',
      lastSeen: DateTime.now(),
      listening: 'Houdini — Dua Lipa',
    ),
  ];
}

void main() {
  Future<FerrumController> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _FriendsController();
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('a friend row searches for the song they are playing', (
    tester,
  ) async {
    final controller = await pump(tester, const Size(1440, 900));
    controller.searchFilter = 'local';
    await tester.tap(find.text('Mèo Mun'));
    await tester.pumpAndSettle();

    expect(controller.section, NavSection.search);
    expect(controller.searchQuery, 'Houdini — Dua Lipa');
    expect(controller.searchFilter, 'all');
    // The top bar shows the query even though it was not typed there.
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Houdini — Dua Lipa',
    );
  });

  testWidgets('Home shows the songs that play next', (tester) async {
    final controller = await pump(tester, const Size(1440, 900));
    expect(find.text('Tiếp theo'), findsNothing);
    final songs = [
      for (final name in ['Một', 'Hai', 'Ba'])
        TrackItem(
          id: name,
          title: 'Bài $name',
          artist: 'Ca sĩ',
          album: '',
          durationSecs: BigInt.from(200),
          pathOrUrl: name,
          source: TrackSource.local,
        ),
    ];
    await controller.playTrack(songs[1], queue: songs);
    await tester.pumpAndSettle();
    expect(find.text('Tiếp theo'), findsOneWidget);

    // Lặp tất cả thì quay về đầu hàng chờ.
    expect(controller.snapshot.repeatMode, 'all');
    expect(controller.upcomingQueueIndexes(), [2, 0]);
    expect(controller.upcomingQueueIndexes(1), [2]);
    await controller.cycleRepeatMode();
    expect(controller.snapshot.repeatMode, 'one');
    expect(controller.upcomingQueueIndexes(), [1]);
    await controller.cycleRepeatMode();
    expect(controller.upcomingQueueIndexes(), [2]);
    await controller.toggleShuffle();
    expect(controller.upcomingQueueIndexes(), isEmpty);
    await controller.toggleShuffle();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bài Ba').first);
    await tester.pumpAndSettle();
    expect(controller.snapshot.title, 'Bài Ba');
    expect(controller.upcomingQueueIndexes(), isEmpty);
  });

  testWidgets('picking a mood on Home only plays when asked', (tester) async {
    final controller = await pump(tester, const Size(1440, 900));
    await tester.tap(find.text('Ballad'));
    await tester.pumpAndSettle();

    expect(controller.selectedMood, 'Ballad');
    expect(controller.smartDjTracks, isNotEmpty);
    expect(controller.snapshot.hasTrack, isFalse);

    await tester.tap(find.text('Phát').first);
    await tester.pumpAndSettle();
    expect(controller.snapshot.hasTrack, isTrue);
    expect(find.text('Tạm dừng'), findsWidgets);
  });

  testWidgets('phone search browses genres, plays and clears', (tester) async {
    final controller = await pump(tester, const Size(390, 844));
    await tester.tap(find.text('Tìm kiếm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('K-Pop'));
    await tester.pumpAndSettle();

    expect(controller.searchQuery, contains('K-Pop'));
    final q = controller.searchQuery;
    expect(find.text('$q (Official Audio)'), findsOneWidget);
    await tester.tap(find.text('$q (320K Lossless Mix)'));
    await tester.pumpAndSettle();
    expect(controller.snapshot.title, '$q (320K Lossless Mix)');

    await tester.tap(find.byTooltip('Xóa từ khóa'));
    await tester.pumpAndSettle();
    expect(controller.searchQuery, isEmpty);
    expect(find.text('Hôm nay dò kênh nào'), findsOneWidget);
  });
}
