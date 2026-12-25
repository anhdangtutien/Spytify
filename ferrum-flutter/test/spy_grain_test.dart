import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';

void main() {
  testWidgets('Sóng hạt chạy khi app hiện và dừng hẳn khi app ẩn', (
    tester,
  ) async {
    final controller = FerrumController(rustReady: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SpyGrainLogo(controller: controller, width: 200),
        ),
      ),
    );
    final paint = tester.renderObject<RenderCustomPaint>(
      find.descendant(
        of: find.byType(SpyGrainLogo),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(paint.debugNeedsPaint, isFalse);

    var frames = 0;
    void count() => frames++;
    paint.painter!.addListener(count);
    await tester.pump(const Duration(seconds: 1));
    expect(frames, 10);

    controller.isAppVisible = false;
    controller.toggleSidebar();
    await tester.pump(const Duration(seconds: 1));
    expect(frames, 10);
    paint.painter!.removeListener(count);
  });
}
