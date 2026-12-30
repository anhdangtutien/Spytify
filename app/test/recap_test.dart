import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/playback_extras.dart';
import 'package:spytify_ferrum/src/rust/theme_schedule.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/lunar_petals_overlay.dart';
import 'package:spytify_ferrum/widgets/recap_modal.dart';

final _recap = RecapSummaryDto(
  totalPlays: 1412,
  estimatedMinutes: 4798,
  favoritesCount: 128,
  topArtists: const [RecapArtistDto(name: 'Vũ.', plays: 68)],
  topTracks: const [
    RecapTrackDto(id: 'a', title: 'Một Vạn Năm', artist: 'Vũ.', plays: 41),
  ],
  playsByHour: Uint32List.fromList([
    for (var hour = 0; hour < 24; hour++) hour == 23 ? 56 : hour,
  ]),
);

void main() {
  setUpAll(() async {
    // Font thử nghiệm mặc định rộng hơn font thật nên phải nạp font của app.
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

  Future<FerrumController> open(
    WidgetTester tester, {
    RecapSummaryDto? recap,
    Size size = const Size(1440, 900),
    bool fromSettings = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)
      ..locale = 'vi'
      ..recap = recap;
    await tester.pumpWidget(SpytifyFerrumApp(controller: c));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).first);
    fromSettings
        ? showListeningRecap(context, c)
        : showUpdateRecap(context, c, firstLaunch: true);
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).hitTestable());
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1440, 900), Size(390, 844), Size(360, 640)]) {
    testWidgets('update recap runs through at ${size.width}', (tester) async {
      final c = await open(tester, recap: _recap, size: size);
      expect(find.text('SPYTIFY VỪA CÓ\u00A0ÁO\u00A0MỚI'), findsOneWidget);
      await tap(tester, 'Tiếp');
      expect(find.text('VŨ.'), findsOneWidget);
      expect(find.text('41 lượt'), findsOneWidget);
      await tap(tester, 'Tiếp');
      expect(find.text('CÚ ĐÊM'), findsOneWidget);
      expect(find.text('1.412'), findsOneWidget);
      await tap(tester, 'Tiếp');
      await tap(tester, 'Trắng');
      expect(c.themeMode, SpyThemeMode.light);
      await tap(tester, 'Tiếp');
      await tester.ensureVisible(find.text('Spy Jam').last);
      await tester.tap(find.text('Spy Jam').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spy Jam').last);
      await tester.pumpAndSettle();
      expect(c.section, NavSection.spyjam);
      expect(find.text('Bắt đầu nghe'), findsNothing);
    });
  }

  testWidgets('picking the Tết theme dresses the whole recap', (tester) async {
    // Cánh hoa rơi không bao giờ dừng nên pumpAndSettle sẽ chờ mãi.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final c = (await open(tester, recap: _recap))
      ..applyThemePlan(
        const ThemePlanDto(
          seasons: [ThemeSeasonDto(theme: 'lunar', open: true)],
        ),
      );
    for (var i = 0; i < 3; i++) {
      await tap(tester, 'Tiếp');
    }
    await tap(tester, 'Tết');
    expect(c.themeMode, SpyThemeMode.lunar);
    expect(find.byType(LunarPetalsOverlay), findsWidgets);
    for (var i = 0; i < 3; i++) {
      await tap(tester, 'Quay lại');
    }
    expect(find.text('CHÚC MỪNG NĂM\u00A0MỚI'), findsOneWidget);
    await tap(tester, 'Tiếp');
    await tap(tester, 'Tiếp');
    expect(find.text('CÚ ĐÊM'), findsOneWidget);
  });

  testWidgets('a new install sees no empty numbers', (tester) async {
    await open(tester);
    expect(find.text('CHÀO MỪNG ĐẾN SPYTIFY'), findsOneWidget);
    await tap(tester, 'Tiếp');
    expect(find.text('CHỌN ÁO CHO\u00A0APP'), findsOneWidget);
    await tap(tester, 'Tiếp');
    await tap(tester, 'Bắt đầu nghe');
    expect(find.text('Bắt đầu nghe'), findsNothing);
  });

  testWidgets('the guide opens after the recap closes', (tester) async {
    await open(tester);
    await tap(tester, 'Tiếp');
    await tap(tester, 'Tiếp');
    await tap(tester, 'Xem hướng dẫn');
    expect(find.text('Bắt đầu nghe'), findsNothing);
    expect(find.text('Nghe nhạc'), findsWidgets);
  });

  testWidgets('settings opens only the listening pages', (tester) async {
    await open(tester, recap: _recap, fromSettings: true);
    expect(find.text('VŨ.'), findsOneWidget);
    await tap(tester, 'Tiếp');
    expect(find.text('Đóng'), findsOneWidget);
    expect(find.text('Xem hướng dẫn'), findsNothing);
  });

  testWidgets('the saved image is a PNG', (tester) async {
    final png = await tester.runAsync(
      () => renderRecapImage(
        _recap,
        SpyPalette.of(SpyThemeMode.dark, const Color(0xFFFF4163)),
      ),
    );
    expect(png!.sublist(1, 4), 'PNG'.codeUnits);
  });
}
