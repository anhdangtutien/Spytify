import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/theater_modal.dart';

void main() {
  setUpAll(() async {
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

  for (final size in const [Size(390, 844), Size(1440, 900)]) {
    testWidgets('main pages switch to English at ${size.width.toInt()}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();
      controller.setLocale('en');

      controller.setSection(NavSection.search);
      await tester.pumpAndSettle();
      expect(find.text('Pick a channel for today'), findsOneWidget);

      controller.setLibraryTab(0);
      await tester.pumpAndSettle();
      expect(find.text('Liked songs'), findsWidgets);
      expect(find.text('Bài hát yêu thích'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the full player fits a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    showTheaterModal(tester.element(find.byType(Scaffold).first), controller);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Tách giọng'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
