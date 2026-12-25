import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

void main() {
  Future<List<String?>> families(
    WidgetTester tester,
    SpyIconSet set,
    IconData icon,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SpyIconTheme(set: set, child: Icon(icon)),
      ),
    );
    return tester
        .widgetList<RichText>(
          find.descendant(
            of: find.byIcon(icon),
            matching: find.byType(RichText),
          ),
        )
        .map((text) => text.text.style?.fontFamily)
        .toList();
  }

  testWidgets('Icons follow the chosen set', (tester) async {
    const icon = Icons.favorite_rounded;
    expect(await families(tester, SpyIconSet.solid, icon), ['SpyIconsSolid']);
    expect(await families(tester, SpyIconSet.pixel, icon), ['SpyIconsPixel']);
    expect(
      await families(tester, SpyIconSet.glass, icon),
      contains('SpyIconsGlass'),
    );
  });

  testWidgets('Icons outside the sets fall back to Material', (tester) async {
    expect(await families(tester, SpyIconSet.pixel, Icons.ac_unit), [
      'MaterialIcons',
    ]);
  });

  test('Unknown saved names fall back to the solid set', () {
    expect(SpyIconSet.fromName('pixel'), SpyIconSet.pixel);
    expect(SpyIconSet.fromName('gone'), SpyIconSet.solid);
    expect(SpyIconSet.fromName(null), SpyIconSet.solid);
  });
}
