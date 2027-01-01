import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/widgets/vesper_casual.dart';
import 'package:spytify_ferrum/widgets/vesper_rig.dart';
import 'package:spytify_ferrum/widgets/vesper_wardrobe.dart';

FerrumController _signedIn(String id) => FerrumController(rustReady: false)
  ..locale = 'vi'
  ..authSession = AuthSessionDto(
    userId: id,
    email: '',
    displayName: id,
    authenticated: true,
  );

void _plan(
  FerrumController c,
  String id, {
  bool premium = true,
  String? until,
}) =>
    c.applyEntitlements(id, {'isPremium': premium, 'premiumExpiresAt': until});

/// Bảng tối thiểu: mỗi động tác hai giây rưỡi, cùng một hình.
VesperCasual _player() => VesperCasual(
  VesperCasualMotion.parse(
    jsonEncode({
      'heads': [
        [1, 0, 0, 0, 1, 0],
      ],
      'actions': {
        for (final name in [
          'idle',
          'thinking',
          'music',
          'talking',
          'greeting',
          'sleep',
          'wake',
          'tap_hat',
        ])
          name: List.filled(60, {'k': 0}),
      },
    }),
  ),
  image: (_) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    return recorder.endRecording().toImageSync(1, 1);
  },
);

void main() {
  test(
    'only premium can change outfit, and it goes back when premium ends',
    () {
      final c = _signedIn('a');
      addTearDown(c.dispose);
      c.vesperOutfit = VesperOutfit.casual;
      expect(c.vesperOutfit, VesperOutfit.spy);

      _plan(c, 'a', until: '2999-01-01T00:00:00Z');
      c.vesperOutfit = VesperOutfit.casual;
      expect(c.vesperOutfit, VesperOutfit.casual);

      _plan(c, 'a', until: '2020-01-01T00:00:00Z');
      expect(c.vesperOutfit, VesperOutfit.spy);
      _plan(c, 'a', premium: false);
      expect(c.vesperOutfit, VesperOutfit.spy);

      // Có Premium lại thì mặc lại bộ đã chọn.
      _plan(c, 'a');
      expect(c.vesperOutfit, VesperOutfit.casual);
    },
  );

  for (final premium in [true, false]) {
    testWidgets('wardrobe with premium: $premium', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final c = _signedIn('a');
      addTearDown(c.dispose);
      _plan(c, 'a', premium: premium);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showVesperWardrobe(context, c),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        find.text('Dành cho Premium'),
        premium ? findsNothing : findsOneWidget,
      );
      await tester.tap(find.text('Casual'));
      await tester.pumpAndSettle();
      expect(c.vesperOutfit, premium ? VesperOutfit.casual : VesperOutfit.spy);
      expect(tester.takeException(), isNull);
    });
  }

  test('the casual player follows what vesper is doing', () {
    final rig = VesperRig()..outfit = VesperOutfit.casual;
    final player = _player();
    addTearDown(player.dispose);
    void run(double seconds) {
      for (var i = 0; i < seconds * 60; i++) {
        rig.frame(1 / 60);
        player.frame(rig, 1 / 60);
      }
    }

    player.play('tap_hat');
    run(1);
    expect(player.action, 'tap_hat');
    run(2);
    expect(player.action, 'idle');

    // Nghĩ thì cắt ngang động tác đang dở.
    player.play('tap_hat');
    rig.thinking = true;
    run(0.1);
    expect(player.action, 'thinking');
    rig.thinking = false;
    rig.dancing = true;
    run(0.1);
    expect(player.action, 'music');

    rig.dancing = false;
    run(20);
    expect(player.action, 'sleep');
    // Đang ngủ mà bị chạm thì giật mình dậy trước.
    rig.tap(VesperZone.hat);
    player.play('tap_hat');
    run(0.5);
    expect(player.action, 'wake');
    run(3);
    expect(player.action, 'idle');
  });

  test('every spot has its own casual line', () {
    final lines = <String?>{};
    for (final zone in VesperZone.values) {
      if (zone == VesperZone.shorts) continue;
      final rig = VesperRig()
        ..outfit = VesperOutfit.casual
        ..tap(zone);
      lines.add(rig.line);
    }
    expect(lines, hasLength(VesperZone.values.length - 1));
    expect(lines, isNot(contains(null)));
  });
}
