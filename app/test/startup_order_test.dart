import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/updater.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_mark.dart';
import 'package:spytify_ferrum/widgets/update_prompt.dart';

/// Giả lập lần mở đầu tiên sau khi cập nhật, đúng lúc lại có bản mới hơn.
class _JustUpdated extends FerrumController {
  _JustUpdated() : super(rustReady: false);

  int recapShown = 0;

  @override
  bool get rustReady => true;

  @override
  bool shouldShowStartupOnboarding() => recapShown == 0;

  @override
  void markOnboardingSeenForCurrentVersion() => recapShown++;

  void finishLoading() {
    isBootstrapping = false;
    notifyListeners();
  }
}

void main() {
  testWidgets('opening screen, update prompt and recap never overlap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _JustUpdated()
      ..isBootstrapping = true
      ..updateInfo = const ReleaseInfoDto(
        tagName: 'v9.9.9',
        latestVersion: '9.9.9',
        currentVersion: '1.0.0',
        hasUpdate: true,
        mandatory: false,
        notes: '',
        releaseUrl: 'https://github.com/anhdangtutien/Spytify/releases',
      );
    final splash = find.byType(SpyMark);
    await tester.pumpWidget(SpytifyFerrumApp(controller: c));
    await tester.pump(const Duration(milliseconds: 600));
    c.finishLoading();
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.splashDone, isFalse);
    expect(splash, findsWidgets);
    expect(c.recapShown, 0);

    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.splashDone, isTrue);
    expect(find.byType(UpdatePrompt), findsOneWidget);
    expect(c.recapShown, 0);

    c.dismissUpdate();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(UpdatePrompt), findsNothing);
    expect(c.recapShown, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
