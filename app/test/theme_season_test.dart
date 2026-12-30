import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/src/rust/theme_schedule.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/theme_invite_notice.dart';

ThemePlanDto _plan({
  bool lunar = false,
  bool christmas = true,
  String? invite,
}) => ThemePlanDto(
  seasons: [
    ThemeSeasonDto(theme: 'lunar', open: lunar, inviteId: invite),
    ThemeSeasonDto(theme: 'christmas', open: christmas),
  ],
);

void main() {
  Future<FerrumController> pump(WidgetTester tester, {Size? size}) async {
    tester.view.physicalSize = size ?? const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: c,
        builder: (_, _) => MaterialApp(
          theme: buildSpytifyThemeData(c.palette),
          home: Scaffold(
            body: Stack(
              children: [
                SingleChildScrollView(
                  child: SpyAppearancePicker(controller: c),
                ),
                if (c.themeInvite != null) ThemeInviteNotice(controller: c),
              ],
            ),
          ),
        ),
      ),
    );
    return c;
  }

  testWidgets('theme Tết chỉ hiện khi đang mở, ai đang dùng thì vẫn giữ', (
    tester,
  ) async {
    final c = await pump(tester);
    expect(find.text('Tết'), findsNothing);
    expect(find.text('Giáng sinh'), findsOneWidget);

    c.applyThemePlan(_plan(lunar: true, christmas: false));
    await tester.pump();
    expect(find.text('Tết'), findsOneWidget);
    expect(find.text('Tết sáng'), findsOneWidget);
    expect(find.text('Giáng sinh'), findsNothing);

    c.setThemeMode(SpyThemeMode.lunar);
    c.applyThemePlan(_plan());
    await tester.pump();
    expect(c.themeMode, SpyThemeMode.lunar);
    expect(find.text('Tết sáng'), findsOneWidget);

    c.setThemeMode(SpyThemeMode.dark);
    await tester.pump();
    expect(find.text('Tết'), findsNothing);
  });

  testWidgets('lời mời đổi theme khi bấm Dùng thử, và chỉ hiện một lần', (
    tester,
  ) async {
    final c = await pump(tester, size: const Size(360, 800));
    c.setThemeMode(SpyThemeMode.light);
    c.applyThemePlan(_plan(lunar: true, invite: 'lunar:1'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(c.themeMode, SpyThemeMode.light);

    await tester.tap(find.text('Dùng thử'));
    await tester.pump();
    expect(c.themeMode, SpyThemeMode.lunarLight);
    c.setThemeMode(SpyThemeMode.light);
    await tester.pump();
    expect(find.byType(ThemeInviteNotice), findsNothing);

    c.applyThemePlan(_plan(lunar: true, invite: 'lunar:2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Để sau'));
    await tester.pump();
    expect(c.themeMode, SpyThemeMode.light);
    expect(find.byType(ThemeInviteNotice), findsNothing);
  });
}
