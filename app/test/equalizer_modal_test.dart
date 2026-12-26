import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';

void main() {
  Future<FerrumController> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> showEq(WidgetTester tester, FerrumController controller) async {
    showEqualizerModal(tester.element(find.byType(Scaffold).first), controller);
    await tester.pumpAndSettle();
  }

  testWidgets('the dialog shows the preset that is in use when reopened', (
    tester,
  ) async {
    final controller = await open(tester);
    await showEq(tester, controller);
    expect(find.text('Cân bằng (Flat)'), findsOneWidget);
    await tester.tap(find.text('Rock'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();
    await showEq(tester, controller);
    expect(find.text('Rock'), findsNWidgets(2));
    expect(find.text('Cân bằng (Flat)'), findsNothing);
  });

  testWidgets('bass boost turns the EQ on and keeps the other bands', (
    tester,
  ) async {
    final controller = await open(tester);
    final gains = [0.0, 0.0, 0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0];
    await controller.setEq10Bands(
      enabled: false,
      gains: gains,
      vocalCut: false,
    );
    await showEq(tester, controller);
    expect(find.text('Tùy chỉnh'), findsOneWidget);
    final bass = find.byType(Slider).last;
    await tester.ensureVisible(bass);
    await tester.drag(bass, const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(controller.snapshot.eqEnabled, isTrue);
    expect(controller.snapshot.eqBands.take(3), everyElement(greaterThan(1)));
    expect(controller.snapshot.eqBands.skip(3), gains.skip(3));
  });

  testWidgets('live streams say that the EQ does not apply', (tester) async {
    final controller = await open(tester);
    controller.isLiveStream = true;
    await showEq(tester, controller);
    expect(find.text('Không áp dụng'), findsOneWidget);
    expect(find.textContaining('Đang phát trực tiếp nên'), findsOneWidget);
  });
}
