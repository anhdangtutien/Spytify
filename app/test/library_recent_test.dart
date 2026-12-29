import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

TrackItem _track(int i) => TrackItem(
  id: 't$i',
  title: 'Song $i',
  artist: 'Artist $i',
  album: '',
  durationSecs: BigInt.from(200),
  pathOrUrl: 't$i',
  source: i.isEven ? TrackSource.youTube : TrackSource.soundCloud,
);

void main() {
  Future<FerrumController> open(WidgetTester tester, String locale) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1000);
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = locale;
    addTearDown(c.dispose);
    final now = DateTime.now();
    c.history = [for (var i = 0; i < 4; i++) _track(i)];
    c.historyTimes = {
      't0': now,
      't1': DateTime(now.year, now.month, now.day - 1, 20, 14),
      't2': now.subtract(const Duration(days: 40)),
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: c,
            builder: (_, _) => LibraryScreen(controller: c),
          ),
        ),
      ),
    );
    return c;
  }

  testWidgets('nghe gần đây chia theo ngày và lọc theo nguồn', (tester) async {
    final c = await open(tester, 'vi');
    c.setLibraryTab(1);
    await tester.pumpAndSettle();
    expect(find.text('Hôm nay'), findsOneWidget);
    expect(find.text('Vừa xong'), findsOneWidget);
    expect(find.text('20:14 hôm qua'), findsOneWidget);
    // Bài cũ và bài chưa có giờ nằm chung một nhóm.
    expect(find.text('Trước đó'), findsOneWidget);
    c.openRecentBucket('soundcloud');
    await tester.pumpAndSettle();
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Song 0'), findsNothing);
    expect(find.text('Hôm nay'), findsNothing);
  });

  testWidgets('kéo bài yêu thích thì báo đúng chỗ sẽ thả', (tester) async {
    final c = await open(tester, 'vi');
    c.favorites = [for (var i = 0; i < 4; i++) _track(i)];
    c.setLibraryTab(0);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(
      tester.getCenter(find.text('Song 0')),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Thả tay để đặt ở vị trí 1'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(0, 21));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Thả tay để đặt ở vị trí 3'), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-drop-hint')), findsNothing);
    expect([for (final t in c.favorites) t.id], ['t1', 't2', 't0', 't3']);
  });
}
