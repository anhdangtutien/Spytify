import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/christmas_snow_overlay.dart';
import 'package:spytify_ferrum/widgets/lunar_blossom.dart';
import 'package:spytify_ferrum/widgets/lunar_petals_overlay.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance() + 0.05;
  final lb = b.computeLuminance() + 0.05;
  return la > lb ? la / lb : lb / la;
}

void main() {
  test('lunar modes pair up and stay readable', () {
    expect(SpyThemeMode.lunar.counterpart, SpyThemeMode.lunarLight);
    expect(SpyThemeMode.lunarLight.counterpart, SpyThemeMode.lunar);
    for (final mode in [SpyThemeMode.lunar, SpyThemeMode.lunarLight]) {
      final p = SpyPalette.of(mode, const Color(0xFFFF4163));
      expect(p.isLunar, isTrue);
      expect(p.isGlass, isFalse);
      for (final ground in [p.canvas, p.surface, p.surfaceElevated]) {
        for (final ink in [
          p.textPrimary,
          p.textSecondary,
          p.textMuted,
          p.danger,
        ]) {
          expect(
            _contrast(ink, ground),
            greaterThanOrEqualTo(4.5),
            reason: '$mode $ink trên $ground',
          );
        }
      }
    }
  });

  test('petals land, scatter when swept and never leave the pool', () {
    const size = Size(1440, 900);
    final petals = LunarPetals()..resize(size);
    addTearDown(petals.dispose);
    final landed = petals.petals.where((petal) => petal.landed).toList();
    expect(landed, isNotEmpty);

    final target = landed.first;
    petals.sweep(target.x + 1);
    expect(target.landed, isFalse);
    final before = target.y;
    petals.step(1 / 30);
    expect(target.y, lessThan(before));

    for (var i = 0; i < 3000; i++) {
      petals.step(1 / 30);
    }
    expect(petals.petals, hasLength(LunarPetals.countFor(1440)));
    expect(petals.petals.every((petal) => petal.y <= size.height), isTrue);

    petals.resize(const Size(390, 700));
    expect(petals.petals, hasLength(LunarPetals.countFor(390)));
    for (final petal in petals.petals.where((petal) => petal.landed)) {
      expect(petal.y, inInclusiveRange(690, 700));
    }
  });

  test('the branch is drawn at desktop and phone sizes', () {
    for (final size in const [Size(1440, 900), Size(390, 844)]) {
      for (final notched in [true, false]) {
        final field = LunarBlossomField.of(size, notched: notched);
        expect(field.batches, isNotEmpty);
      }
    }
  });

  testWidgets('the lunar background swaps snow for petals', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: c));
    await tester.pumpAndSettle();
    expect(find.byType(LunarBlossom), findsNothing);

    c
      ..setSection(NavSection.settings)
      ..setThemeMode(SpyThemeMode.lunar);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(LunarBlossom), findsOneWidget);
    expect(find.byType(LunarPetalsOverlay), findsOneWidget);
    expect(find.byType(ChristmasSnowOverlay), findsNothing);
    expect(find.text('Hiệu ứng cánh hoa'), findsOneWidget);
    expect(find.text('Hiệu ứng tuyết'), findsNothing);

    c.setSnowEnabled(false);
    await tester.pumpAndSettle();
    c.setThemeMode(SpyThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byType(LunarPetalsOverlay), findsNothing);
  });
}
