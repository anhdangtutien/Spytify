import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/src/rust/updater.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/update_prompt.dart';

void main() {
  testWidgets('có bản mới thì báo, bấm Để sau thì ẩn', (tester) async {
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    expect(c.updatePromptVisible, isFalse);
    c.updateInfo = ReleaseInfoDto(
      tagName: 'v2.1.0',
      latestVersion: '2.1.0',
      currentVersion: '2.0.0',
      hasUpdate: true,
      mandatory: false,
      notes: 'Sửa lỗi phòng thoại.\n' * 40,
      releaseUrl: 'https://github.com/anhdangtutien/Spytify/releases',
    );
    expect(c.updatePromptVisible, isTrue);

    tester.view.physicalSize = const Size(700, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: c,
            builder: (_, _) => c.updatePromptVisible
                ? UpdatePrompt(controller: c)
                : const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Để sau'));
    await tester.pump();
    expect(find.byType(UpdatePrompt), findsNothing);
  });
}
