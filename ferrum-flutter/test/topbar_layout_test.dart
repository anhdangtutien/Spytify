import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

void main() {
  testWidgets('topbar search expands without moving home/search anchor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FerrumController(rustReady: false);
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();

    final home = find.byTooltip('Trang chủ Spytify');
    final homeBefore = tester.getCenter(home);
    expect(find.byKey(const ValueKey('expanded-search')), findsNothing);

    await tester.tap(find.byTooltip('Tìm kiếm (Bấm để mở)'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(controller.section, NavSection.search);
    expect(find.byKey(const ValueKey('expanded-search')), findsOneWidget);

    final homeAfter = tester.getCenter(home);
    expect(homeAfter.dx, moreOrLessEquals(homeBefore.dx, epsilon: 0.5));
    expect(homeAfter.dy, moreOrLessEquals(homeBefore.dy, epsilon: 0.5));

    final pill = tester.getRect(
      find.byKey(const ValueKey('expanded-search')),
    );
    expect(pill.center.dx, moreOrLessEquals(720 - 20, epsilon: 1.0));
  });
}
