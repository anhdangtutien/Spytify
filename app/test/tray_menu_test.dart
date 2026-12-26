import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/services/tray_menu.dart';
import 'package:spytify_ferrum/src/rust/tray_menu.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FerrumController c;
  late TrayMenu menu;

  setUp(() {
    c = FerrumController(rustReady: false)..locale = 'vi';
    menu = TrayMenu(c);
  });
  tearDown(() {
    c.dispose();
    spyLanguage = 'vi';
  });

  Future<void> tap(TrayActionDto action, {double volume = 0}) =>
      menu.handle(TrayEventDto(action: action, volume: volume));

  test('the Windows menu is used while the core is not loaded', () async {
    expect(await menu.open(), isFalse);
  });

  test('the sleep timer goes 15, 30, 60, end of song, off', () async {
    String label() => TrayMenu.stateOf(c).sleepLabel;
    final seen = [label()];
    for (var i = 0; i < 5; i++) {
      await tap(TrayActionDto.cycleSleep);
      seen.add(label());
    }
    expect(seen, [
      'Tắt',
      'Còn 15 phút',
      'Còn 30 phút',
      'Còn 60 phút',
      'Hết bài này',
      'Tắt',
    ]);
  });

  test(
    'settings opens the settings page and leaves the pinned player',
    () async {
      c.floatingMiniPlayer = true;
      await tap(TrayActionDto.settings);
      expect(c.section, NavSection.settings);
      expect(c.floatingMiniPlayer, isFalse);
    },
  );

  test('the menu shows the volume that was picked on it', () async {
    await tap(TrayActionDto.setVolume, volume: 0.25);
    expect(TrayMenu.stateOf(c).volume, closeTo(0.25, 0.001));
  });
}
