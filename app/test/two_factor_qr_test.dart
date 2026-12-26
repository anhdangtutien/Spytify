import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/qr_code_view.dart';

/// Thay phần Rust, vì test không nạp thư viện native.
class _QrController extends FerrumController {
  _QrController({this.qr}) : super(rustReady: false);

  final (int, Uint8List)? qr;

  @override
  Future<void> generateTotp() async {
    await super.generateTotp();
    totpQr = qr;
    notifyListeners();
  }
}

Future<void> _turnOn(
  WidgetTester tester,
  FerrumController controller, {
  Size size = const Size(1440, 900),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  controller.locale = 'vi';
  await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
  await tester.pumpAndSettle();
  controller.setSection(NavSection.settings);
  await tester.pumpAndSettle();
  await tester.tap(
    find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.text('Tài khoản và bảo mật'),
        )
        .first,
  );
  await tester.pumpAndSettle();
  final button = find.text('Bật xác thực hai lớp');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  for (final size in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets('Setup shows a QR code and the key, width ${size.width}', (
      tester,
    ) async {
      final controller = _QrController(
        qr: (2, Uint8List.fromList([1, 0, 0, 1])),
      );
      await _turnOn(tester, controller, size: size);

      final qr = find.byType(QrCodeView);
      expect(qr, findsOneWidget);
      expect(tester.getSize(qr), const Size.square(240));
      expect(find.text('Hoặc nhập khóa này bằng tay'), findsOneWidget);
      expect(find.text(controller.totpSecret!), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Without a QR code the key can still be typed', (tester) async {
    final controller = _QrController();
    await _turnOn(tester, controller);
    expect(find.byType(QrCodeView), findsNothing);
    expect(find.text('Nhập khóa này vào app xác thực'), findsOneWidget);
    expect(find.text(controller.totpSecret!), findsOneWidget);
  });
}
