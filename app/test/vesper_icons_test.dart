import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/vesper_icons.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_icon_picker.dart';

void main() {
  test('catalog has 10 spy and 10 casual icons with unique codes & placeholders', () {
    expect(kVesperSpyIcons.length, 10);
    expect(kVesperCasualIcons.length, 10);
    expect(kVesperIcons.length, 20);
    expect(kVesperIconByCode.length, 20);
    expect(kVesperIconByPlaceholder.length, 20);
    expect(kVesperSpyIcons.every((i) => !i.premiumOnly), isTrue);
    expect(kVesperCasualIcons.every((i) => i.premiumOnly), isTrue);
  });

  test('wire encode/decode round-trips cleanly', () {
    const wire = 'Mình tới ngay :vesper_love: :vesper_casual_hi:';
    final draft = decodeVesperIconsToDraft(wire);
    expect(draft.contains(':vesper_'), isFalse);
    expect(encodeVesperIcons(draft), wire);
  });

  test('stickerOnlyVesperIcons detects 1 to 3 icons only', () {
    expect(stickerOnlyVesperIcons(':vesper_yay:')?.length, 1);
    expect(stickerOnlyVesperIcons(' :vesper_hi:  :vesper_love: ')?.length, 2);
    expect(
      stickerOnlyVesperIcons(':vesper_hi: :vesper_love: :vesper_yay:')?.length,
      3,
    );
    expect(
      stickerOnlyVesperIcons(
        ':vesper_hi: :vesper_love: :vesper_yay: :vesper_mad:',
      ),
      isNull,
    );
    expect(stickerOnlyVesperIcons('Tối nay nhé :vesper_music: 9 giờ'), isNull);
    expect(stickerOnlyVesperIcons('chỉ có chữ'), isNull);
  });

  test('VesperTextController inserts placeholder and encodes wireText', () {
    final ctrl = VesperTextController(text: 'Mình tới ngay');
    ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
    insertVesperIcon(ctrl, kVesperIconByCode['vesper_love']!);
    expect(ctrl.wireText, 'Mình tới ngay :vesper_love:');
    ctrl.setWireText('Ok chốt :vesper_hi:');
    expect(ctrl.wireText, 'Ok chốt :vesper_hi:');
    ctrl.dispose();
  });

  testWidgets('VesperIconPicker locks Casual for Free and unlocks for Premium', (
    tester,
  ) async {
    final palette = SpyPalette.of(SpyThemeMode.dark, const Color(0xFFFF4D79));
    final picked = <VesperIcon>[];

    // Free user at 320px narrow mobile width
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: VesperIconPicker(
              palette: palette,
              isPremium: false,
              compact: true,
              onPick: picked.add,
            ),
          ),
        ),
      ),
    );
    expect(find.text(tr('Điệp viên', 'Spy')), findsOneWidget);
    expect(find.text('Casual'), findsOneWidget);
    expect(find.text(tr('Dành cho Premium', 'Premium only')), findsOneWidget);

    // Tap first Spy icon -> picked
    await tester.tap(find.byType(Image).first);
    await tester.pump();
    expect(picked.length, 1);
    expect(picked.first.code, 'vesper_idle');

    // Tap first Casual icon -> locked, not picked
    await tester.tap(find.byType(Image).at(10));
    await tester.pump();
    expect(picked.length, 1);

    // Premium user -> Casual unlocked
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: VesperIconPicker(
              palette: palette,
              isPremium: true,
              onPick: picked.add,
            ),
          ),
        ),
      ),
    );
    expect(find.text(tr('Dành cho Premium', 'Premium only')), findsNothing);
    await tester.tap(find.byType(Image).at(10));
    await tester.pump();
    expect(picked.length, 2);
    expect(picked.last.code, 'vesper_casual_idle');
  });
}
