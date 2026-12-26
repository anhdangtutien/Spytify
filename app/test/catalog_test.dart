import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/catalog.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

TrackItem _track(String title, String artist, String album) => TrackItem(
  id: title,
  title: title,
  artist: artist,
  album: album,
  durationSecs: BigInt.from(180),
  pathOrUrl: title,
  source: TrackSource.catalog,
);

CatalogAlbumDto _album(String id, String title, String artist, int tracks) =>
    CatalogAlbumDto(
      id: id,
      title: title,
      artist: artist,
      releaseYear: 2026,
      description: '',
      trackCount: tracks,
    );

class _CatalogController extends FerrumController {
  _CatalogController() : super(rustReady: false);

  @override
  Future<void> loadCatalog() async {
    catalogOverview = CatalogOverviewDto(
      artistsCount: 2,
      albums: [
        _album('a1', 'Tín hiệu', 'tyrise', 2),
        _album('a2', 'Bản nháp', 'anhdangditu', 1),
      ],
      tracks: [
        _track('Sóng ngắn', 'tyrise', 'Tín hiệu'),
        // Bài hát chung, và album ghi bằng id.
        _track('Gần sáng', 'tyrise, anhdangditu', 'a1'),
        _track('Thử giọng', 'Khách mời', 'Bản nháp'),
      ],
    );
    notifyListeners();
  }
}

void main() {
  Future<_CatalogController> open(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final controller = _CatalogController()..locale = 'vi';
    addTearDown(controller.dispose);
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    await controller.loadCatalog();
    controller.setSection(NavSection.catalog);
    await tester.pumpAndSettle();
    return controller;
  }

  for (final (name, size) in [
    ('desktop', const Size(1440, 900)),
    ('small window', const Size(980, 640)),
    ('phone', const Size(390, 844)),
  ]) {
    testWidgets('picks an artist, then opens an album on $name', (
      tester,
    ) async {
      final controller = await open(tester, size);
      expect(find.text('Thử giọng', skipOffstage: false), findsOneWidget);

      await tester.tap(find.text('tyrise').first);
      await tester.pumpAndSettle();
      // Bài chung vẫn tính cho nghệ sĩ có album chứa nó.
      expect(find.textContaining('1 album, 2 bài'), findsAtLeastNWidgets(1));
      expect(find.text('Thử giọng', skipOffstage: false), findsNothing);

      await tester.ensureVisible(find.text('Tín hiệu').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tín hiệu').first);
      await tester.pumpAndSettle();
      expect(controller.selectedCatalogAlbumId, 'a1');
      expect(find.text('Gần sáng', skipOffstage: false), findsOneWidget);
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      expect(controller.selectedCatalogAlbumId, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('searches by album name', (tester) async {
    await open(tester, const Size(1440, 900));
    await tester.enterText(
      find.widgetWithText(TextField, 'Tìm bài, album'),
      'tín hiệu',
    );
    await tester.pumpAndSettle();
    expect(find.text('Gần sáng', skipOffstage: false), findsOneWidget);
    expect(find.text('Thử giọng', skipOffstage: false), findsNothing);
  });

  testWidgets('keeps what was typed when sending fails', (tester) async {
    await open(tester, const Size(1440, 900));
    await tester.tap(find.text('Đăng ký Artist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(2), 'Mây Đêm');
    await tester.pump();
    await tester.tap(find.text('Gửi hồ sơ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vui lòng đăng nhập Spytify'), findsOneWidget);
    expect(find.text('Mây Đêm'), findsNWidgets(2));
  });
}
