import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';

void main() {
  test('Tên giao diện của bản cũ được gộp vào Đen và Trắng', () {
    expect(SpyThemeMode.fromName('liquidGlassDark'), SpyThemeMode.dark);
    expect(SpyThemeMode.fromName('liquidGlassLight'), SpyThemeMode.light);
    expect(SpyThemeMode.fromName('khong-co'), SpyThemeMode.dark);
    for (final mode in SpyThemeMode.values) {
      expect(SpyThemeMode.fromName(mode.name), mode);
    }
  });

  test('Màu nhấn đọc lại được từ id đã lưu', () {
    for (final preset in kSpyAccentPresets) {
      expect(SpyAccentPreset.fromId(preset.id).id, preset.id);
    }
    final custom = SpyAccentPreset.custom(const Color(0xFF0A7BCD));
    expect(custom.id, '#0A7BCD');
    expect(SpyAccentPreset.fromId(custom.id).color, custom.color);
    expect(SpyAccentPreset.fromId('#xyz').id, 'rose');
    expect(SpyAccentPreset.fromId('').id, 'rose');
  });

  test('Màu nhấn trùng màu nền vẫn nhìn thấy được', () {
    final white = SpyAccentPreset.custom(const Color(0xFFFFFFFF));
    final black = SpyAccentPreset.custom(const Color(0xFF000000));
    expect(white.resolve(isLight: true), isNot(white.color));
    expect(black.resolve(isLight: false), isNot(black.color));
    expect(white.resolve(isLight: false), white.color);
  });

  testWidgets('Bảng chọn màu xem trước ngay, Hủy thì trở về màu cũ', (
    tester,
  ) async {
    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) => MaterialApp(
          theme: buildSpytifyThemeData(controller.palette),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SpyAppearancePicker(controller: controller),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Màu tự chọn'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '#00aa55');
    await tester.pump();
    expect(controller.accentPreset.id, '#00AA55');
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(controller.accentPreset.id, 'rose');

    await tester.tap(find.byTooltip('Màu tự chọn'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '#00aa55');
    await tester.tap(find.text('Xong'));
    await tester.pumpAndSettle();
    expect(controller.accentPreset.id, '#00AA55');
  });
}
