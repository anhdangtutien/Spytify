import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

void main() {
  /// Số mảng rời nhau trong logo khi vẽ ở [side] điểm ảnh.
  Future<int> pieces(WidgetTester tester, int side) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: key,
          child: SpyIcon(
            'spytify_mark',
            size: side.toDouble(),
            color: Colors.white,
          ),
        ),
      ),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = (await tester.runAsync(() async {
      final image = await boundary.toImage();
      return image.toByteData(format: ui.ImageByteFormat.rawRgba);
    }))!;
    final on = {
      for (var i = 0; i < side * side; i++)
        if (bytes.getUint8(i * 4 + 3) > 100) i,
    };
    var found = 0;
    while (on.isNotEmpty) {
      found++;
      final queue = [on.first];
      on.remove(on.first);
      while (queue.isNotEmpty) {
        final at = queue.removeLast();
        for (final step in [-1, 1, -side, side]) {
          if (on.remove(at + step)) queue.add(at + step);
        }
      }
    }
    return found;
  }

  testWidgets('The coat tail breaks into pixels in the menu', (tester) async {
    for (final side in [26, 34, 44, 88]) {
      expect(await pieces(tester, side), greaterThan(8), reason: '$side px');
    }
  });

  testWidgets('Tiny marks keep a solid tail', (tester) async {
    expect(await pieces(tester, 15), lessThan(5));
  });
}
