import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';

void main() {
  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('a new album takes songs from any source at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();
      showCreateAlbumDialog(
        tester.element(find.byType(Scaffold).first),
        controller,
      );
      await tester.pumpAndSettle();
      expect(find.text('Thêm ảnh bìa'), findsOneWidget);

      final fields = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      // Tìm trên một nguồn, đổi nguồn vẫn giữ các bài đã chọn.
      await tap(find.text('SoundCloud').first);
      await tester.enterText(fields.last, 'Houdini');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tap(find.byType(Checkbox));
      await tap(find.text('Audius').first);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tap(find.byType(Checkbox));
      expect(find.text('Đã chọn 2 bài'), findsOneWidget);

      await tester.enterText(fields.first, 'Đêm nay');
      await tester.pumpAndSettle();
      await tap(find.text('Tạo album'));
      expect(find.byType(Dialog), findsNothing);
      expect(controller.albums.single.name, 'Đêm nay');
      expect(controller.selectedAlbumTracks.map((track) => track.source), [
        TrackSource.soundCloud,
        TrackSource.audius,
      ]);
      expect(tester.takeException(), isNull);
    });
  }
}
