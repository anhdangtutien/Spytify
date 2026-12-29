import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/glass_lens.dart';
import 'package:spytify_ferrum/widgets/liquid_backdrop.dart';
import 'package:spytify_ferrum/widgets/song_color_field.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';

ByteData _cover(List<Color> stripes) {
  final data = ByteData(64 * 64 * 4);
  for (var i = 0; i < 64 * 64; i++) {
    data.setUint32(
      i * 4,
      (stripes[i % 64 * stripes.length ~/ 64].toARGB32() << 8 | 0xFF) &
          0xFFFFFFFF,
    );
  }
  return data;
}

double _contrastWithWhite(Color c) => 1.05 / (c.computeLuminance() + 0.05);

void main() {
  test('nền theo bìa giữ sắc của ảnh và đủ tối cho chữ trắng', () {
    const covers = {
      'trắng': [Color(0xFFFFFFFF)],
      'đen': [Color(0xFF000000)],
      'xám': [Color(0xFF303030), Color(0xFFD0D0D0)],
      'vàng': [Color(0xFFFFF176), Color(0xFFFFEB3B)],
      'rực': [Color(0xFF00E5FF), Color(0xFFFF1744), Color(0xFF76FF03)],
    };
    for (final MapEntry(key: name, value: stripes) in covers.entries) {
      final colors = coverFieldColors(_cover(stripes));
      expect(colors, hasLength(5), reason: name);
      final px = paintColorField(colors, 96, 60);
      for (var i = 0; i < px.length; i += 4) {
        final c = Color.fromARGB(255, px[i], px[i + 1], px[i + 2]);
        expect(_contrastWithWhite(c), greaterThan(4.5), reason: name);
      }
    }
    final blue = coverFieldColors(_cover(const [Color(0xFF1144CC)])).first;
    expect(blue.b, greaterThan(blue.r));
  });

  Future<void> pumpGlass(
    WidgetTester tester,
    SpyThemeMode mode, {
    bool blur = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: 300,
          height: 60,
          child: SpyGlass(
            palette: SpyPalette.of(mode, const Color(0xFFFF4163)),
            blurEnabled: blur,
            child: const Text('kính'),
          ),
        ),
      ),
    ),
  );

  testWidgets('chỉ chế độ kính lỏng dùng thấu kính, máy yếu thì tắt', (
    tester,
  ) async {
    await pumpGlass(tester, SpyThemeMode.liquidGlass);
    expect(find.byType(GlassLens), findsOneWidget);
    await pumpGlass(tester, SpyThemeMode.liquidGlass, blur: false);
    expect(find.byType(GlassLens), findsNothing);
    expect(find.text('kính'), findsOneWidget);
    await pumpGlass(tester, SpyThemeMode.dark);
    expect(find.byType(GlassLens), findsNothing);
  });

  testWidgets('nền màu bài hát chỉ có ở chế độ kính lỏng', (tester) async {
    final c = FerrumController(rustReady: false);
    addTearDown(c.dispose);
    Future<void> pump(SpyThemeMode mode) {
      c.setThemeMode(mode);
      return tester.pumpWidget(
        MaterialApp(
          home: Stack(children: [LiquidBackdrop(key: UniqueKey(), controller: c)]),
        ),
      );
    }

    await pump(SpyThemeMode.dark);
    expect(find.byType(SongColorField), findsNothing);
    await pump(SpyThemeMode.liquidGlass);
    expect(find.byType(SongColorField), findsOneWidget);
  });
}
