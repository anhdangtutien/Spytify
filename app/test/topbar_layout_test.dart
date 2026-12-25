import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/top_bar.dart';

void main() {
  testWidgets(
    'Ô tìm kiếm luôn hiện, Ctrl K đưa con trỏ vào mà không đổi trang',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();

      final search = find.byKey(const ValueKey('topbar-search'));
      final before = tester.getRect(search);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.descendant(of: search, matching: find.byType(TextField)),
      );
      expect(field.focusNode!.hasFocus, isTrue);
      expect(controller.section, NavSection.home);
      expect(tester.getRect(search), before);
    },
  );

  testWidgets('Khung app không tràn ở cửa sổ nhỏ nhất', (tester) async {
    tester.view.physicalSize = const Size(1040, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    controller.setPlayerBarOpen(true);
    await tester.pumpAndSettle();
    controller.toggleSidebar();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byType(SpyTopBar)).right, 1040);
    expect(find.byType(PlayerBar), findsOneWidget);
    expect(find.byTooltip('Thêm'), findsOneWidget);
  });
}
