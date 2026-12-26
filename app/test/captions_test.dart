import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/caption_button.dart';
import 'package:spytify_ferrum/widgets/theatre_screen.dart';

void main() {
  testWidgets('CC only lights up when captions are really showing', (
    tester,
  ) async {
    const size = Size(1280, 800);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false);
    addTearDown(c.dispose);

    for (final state in [...CaptionState.values, null]) {
      await tester.pumpWidget(
        MaterialApp(
          home: TheatreScreen(
            controller: c,
            layout: TheatreLayout(size, listOpen: false),
            listOpen: false,
            onToggleList: () {},
            captions: state,
            onToggleCaptions: () {},
            onHelp: () {},
          ),
        ),
      );
      if (state == null) {
        for (final other in CaptionState.values) {
          expect(find.byTooltip(other.tooltip), findsNothing);
        }
        continue;
      }
      final button = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(state.icon),
          matching: find.byType(IconButton),
        ),
      );
      expect(button.tooltip, state.tooltip);
      expect(
        button.color == c.palette.accent,
        state == CaptionState.on,
        reason: '$state',
      );
    }
    await tester.pumpWidget(const SizedBox());
  });
}
