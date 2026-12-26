import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/src/rust/device_info.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

const _pc = DeviceInfoDto(
  os: 'Windows 11 Pro (build 26100)',
  model: '',
  cpu: 'AMD Ryzen 7 5800H',
  physicalCores: 8,
  logicalCores: 16,
  arch: 'x86_64',
  memoryMb: 16179,
);

void main() {
  testWidgets('Settings shows and copies the real device details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final controller = FerrumController(rustReady: false)
      ..locale = 'vi'
      ..deviceInfo = _pc;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SettingsScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trợ giúp').first);
    await tester.pumpAndSettle();

    const details =
        'Spytify $kSpytifyVersionLabel · Windows 11 Pro (build 26100)\n'
        'AMD Ryzen 7 5800H · 8 nhân, 16 luồng · x86_64\n'
        'RAM 15,8 GB';
    final note = find.text('$details\nGửi kèm khi báo lỗi.');
    await tester.ensureVisible(note);
    await tester.pumpAndSettle();
    final copy = find.text('Sao chép').last;
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(copied, details);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  test('A phone shows its model and skips what it cannot read', () {
    final controller = FerrumController(rustReady: false)
      ..locale = 'vi'
      ..deviceInfo = const DeviceInfoDto(
        os: 'iOS 18.1',
        model: 'iPhone17,5',
        cpu: '',
        physicalCores: 6,
        logicalCores: 6,
        arch: 'aarch64',
        memoryMb: 0,
      );
    expect(controller.systemInfoLines, [
      'Spytify $kSpytifyVersionLabel · iOS 18.1',
      'iPhone17,5',
      '6 nhân · aarch64',
    ]);
  });
}
