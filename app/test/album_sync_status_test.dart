import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

void main() {
  setUpAll(() async {
    // Font thử nghiệm mặc định rộng hơn font thật nên phải nạp font của app.
    for (final (family, files) in [
      (kSpyTextFont, ['BeVietnamPro-Regular', 'BeVietnamPro-Bold']),
      (kSpyDisplayFont, ['Phudu-Bold']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
      }
      await loader.load();
    }
  });

  for (final (compact, width) in [(true, 360.0), (false, 1280.0)]) {
    testWidgets('album page says when albums are loading at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = FerrumController(rustReady: false)
        ..locale = 'vi'
        ..libraryTab = 3;
      addTearDown(c.dispose);
      Future<void> show() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LibraryScreen(
                key: UniqueKey(),
                controller: c,
                compact: compact,
              ),
            ),
          ),
        );
        await tester.pump();
      }

      c.albumsSyncing = true;
      await show();
      expect(find.text('Đang tải album của bạn…'), findsWidgets);
      expect(find.textContaining('Bạn chưa có album nào'), findsNothing);

      c
        ..albumsSyncing = false
        ..albumSyncFailed = true;
      await show();
      expect(find.textContaining('App sẽ tự thử lại'), findsWidgets);
      expect(find.text('Thử lại'), findsWidgets);

      c.albumSyncFailed = false;
      await show();
      expect(find.textContaining('Bạn chưa có album nào'), findsOneWidget);
    });
  }
}
