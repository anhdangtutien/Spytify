import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/widgets/vesper_casual.dart';
import 'package:spytify_ferrum/widgets/vesper_figure.dart';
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

/// Ảnh động giả: mỗi động tác sáu mươi khung trong hai giây rưỡi.
class _Reel implements ui.Codec {
  @override
  int get frameCount => 60;
  @override
  int get repetitionCount => -1;
  @override
  void dispose() {}
  @override
  Future<ui.FrameInfo> getNextFrame() async => _Still();
}

class _Still implements ui.FrameInfo {
  @override
  final Duration duration = const Duration(microseconds: 41667);
  @override
  late final ui.Image image = () {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    return recorder.endRecording().toImageSync(1, 1);
  }();
}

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

  test('the casual player follows what vesper is doing', () async {
    final rig = VesperRig()..outfit = VesperOutfit.casual;
    final player = VesperCasual((_) async => _Reel());
    addTearDown(player.dispose);
    Future<void> run(double seconds) async {
      for (var i = 0; i < seconds * 60; i++) {
        rig.frame(1 / 60);
        player.frame(rig, 1 / 60);
        await pumpEventQueue(times: 12);
      }
    }

    // Vào là chào, xong thì đứng chờ.
    expect(player.action, 'greeting');
    await run(3);
    expect(player.action, 'idle');

    player.play('tap_hat');
    await run(1);
    expect(player.action, 'tap_hat');
    await run(2);
    expect(player.action, 'idle');

    // Nghĩ thì cắt ngang động tác đang dở.
    player.play('tap_hat');
    rig.thinking = true;
    await run(0.1);
    expect(player.action, 'thinking');
    rig.thinking = false;
    rig.dancing = true;
    await run(0.1);
    expect(player.action, 'music');

    rig.dancing = false;
    await run(20);
    expect(player.action, 'doze');
    // Đang ngủ mà bị chạm thì giật mình dậy trước.
    rig.tap(VesperZone.hat);
    player.play('tap_hat');
    await run(0.5);
    expect(player.action, 'wake');
    await run(3);
    expect(player.action, 'idle');
  });

  test('a missing clip does not get vesper stuck', () async {
    final rig = VesperRig()..outfit = VesperOutfit.casual;
    final player = VesperCasual(
      (action) async => action == 'tap_bag' ? throw StateError('') : _Reel(),
    )..play('tap_bag');
    addTearDown(player.dispose);
    for (var i = 0; i < 10; i++) {
      player.frame(rig, 1 / 60);
      await pumpEventQueue();
    }
    expect(player.action, 'idle');
  });

  test('every casual action ships as a readable clip', () async {
    for (final action in VesperCasual.actions) {
      final codec = await ui.instantiateImageCodec(
        File('${VesperCasual.folder}/$action.webp').readAsBytesSync(),
      );
      final frame = await codec.getNextFrame();
      expect(codec.frameCount, greaterThan(20), reason: action);
      expect(frame.duration, greaterThan(Duration.zero), reason: action);
      expect(
        frame.image.width / frame.image.height,
        closeTo(608 / 1280, 0.01),
        reason: action,
      );
      frame.image.dispose();
      codec.dispose();
    }
  });

  test('poking her belly or legs in casual gets a refusal', () {
    final rig = VesperRig()
      ..outfit = VesperOutfit.casual
      ..tap(VesperZone.shorts);
    expect(rig.sulking, isTrue);
    final line = rig.line;
    // Đang dỗi thì chọc thêm cũng không đổi câu.
    rig.tap(VesperZone.shorts);
    expect(rig.line, line);
    for (var i = 0; i < 60 * 5; i++) {
      rig.frame(1 / 60);
    }
    expect(rig.sulking, isFalse);
  });

  // Toạ độ trong ảnh gốc của bộ casual.
  for (final (name, at, refuses) in const [
    ('belly', Offset(365, 535), true),
    ('thigh', Offset(330, 760), true),
    ('hoodie', Offset(365, 420), false),
    ('beside the legs', Offset(240, 760), null),
  ]) {
    testWidgets('tapping $name in casual', (tester) async {
      const size = Size(420, 560);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: size,
              child: const VesperFigure(
                outfit: VesperOutfit.casual,
                fullBody: true,
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 2)),
      );
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      final scale = (size.height - 42) / 1208;
      final origin = Offset(size.width * 0.62 - 365 * scale, 42 - 48 * scale);
      await tester.tapAt(
        tester.getTopLeft(find.byType(VesperFigure)) + origin + at * scale,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.textContaining(RegExp('đừng chọc|no poking')),
        refuses == true ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining(RegExp('Hoodie|hoodie')),
        refuses == false ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('every spot has its own casual line', () {
    final lines = <String?>{};
    for (final zone in VesperZone.values) {
      final rig = VesperRig()
        ..outfit = VesperOutfit.casual
        ..tap(zone);
      lines.add(rig.line);
    }
    expect(lines, hasLength(VesperZone.values.length));
    expect(lines, isNot(contains(null)));
  });
}
