import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/widgets/vesper_rig.dart';

void main() {
  VesperRig rig() => VesperRig();
  void run(VesperRig r, double seconds) {
    for (var i = 0; i < seconds * 60; i++) {
      r.frame(1 / 60);
    }
  }

  test('she rises, greets and settles', () {
    final r = rig()..enter();
    expect(r.rise, 1);
    run(r, 0.3);
    expect(r.mood, VesperMood.surprised);
    run(r, 0.5);
    expect(r.line, isNotNull);
    run(r, 6);
    expect(r.rise.abs(), lessThan(0.01));
    expect(r.line, isNull);
    expect(r.mood, VesperMood.calm);
  });

  test('she poses once, then goes back to how she was', () {
    for (final still in [false, true]) {
      final r = rig()
        ..still = still
        ..tap(VesperZone.hat)
        ..pose();
      expect(r.line, isNull);
      run(r, 0.5);
      expect(r.mood, VesperMood.pose);
      expect(r.posing, 1);
      run(r, 1.8);
      expect(r.posing, 1);
      run(r, 1);
      expect(r.mood, VesperMood.calm);
      expect(r.posing, 0);
      run(r, 3);
      expect(r.posing, 0);
    }
  });

  test('she sleeps and wakes when told, and never dozes off on her own', () {
    final r = rig()..sleeping = false;
    run(r, 30);
    expect(r.mood, VesperMood.calm);
    r.sleeping = true;
    run(r, 1);
    expect(r.asleep, isTrue);
    r.greet();
    run(r, 0.5);
    expect(r.mood, VesperMood.wink);
    run(r, 6);
    expect(r.asleep, isTrue);
    r.sleeping = false;
    run(r, 1);
    expect(r.mood, VesperMood.calm);
  });

  test('she ponders while waiting, glances around and blinks', () {
    final r = rig()..thinking = true;
    run(r, 0.5);
    expect(r.pondering, 1);
    var closed = false;
    final glances = <bool>{};
    for (var i = 0; i < 8 * 60; i++) {
      final before = r.glancing;
      r.frame(1 / 60);
      closed |= r.lid >= 4;
      // Chỉ đổi hướng nhìn lúc mắt đang khép.
      if (r.glancing != before) expect(r.lid, greaterThanOrEqualTo(2));
      glances.add(r.glancing);
    }
    expect(closed, isTrue);
    expect(glances, {true, false});
    r
      ..thinking = false
      ..mumble();
    run(r, 0.3);
    expect(r.pondering, 0);
    run(r, 1);
    expect(r.glancing, isFalse);
  });

  test('with reduced motion she ponders without glancing', () {
    final r = rig()
      ..still = true
      ..thinking = true;
    for (var i = 0; i < 6 * 60; i++) {
      r.frame(1 / 60);
      expect(r.glancing, isFalse);
    }
    expect(r.pondering, 1);
  });

  test('every spot answers with its own line', () {
    final lines = <String?>{};
    for (final zone in VesperZone.values) {
      final r = rig()..tap(zone);
      lines.add(r.line);
      run(r, 0.3);
      expect(r.mood, isNot(VesperMood.calm));
    }
    expect(lines, hasLength(VesperZone.values.length));
    expect(lines, isNot(contains(null)));
  });

  test('five quick taps make her sulk, then she laughs', () {
    final r = rig();
    for (var i = 0; i < 5; i++) {
      r.tap(VesperZone.face);
      run(r, 0.2);
    }
    expect(r.mood, VesperMood.annoyed);
    run(r, 2.2);
    expect(r.mood, VesperMood.happy);
  });

  test('she dozes off when left alone and wakes on touch', () {
    final r = rig();
    run(r, 15);
    expect(r.asleep, isTrue);
    r.tap(VesperZone.face);
    expect(r.line, isNotNull);
    run(r, 0.3);
    expect(r.mood, VesperMood.surprised);
  });

  test('music keeps her awake and thinking wins over music', () {
    final r = rig()..dancing = true;
    run(r, 20);
    expect(r.mood, VesperMood.groove);
    r.thinking = true;
    run(r, 0.5);
    expect(r.mood, VesperMood.thinking);
    r
      ..thinking = false
      ..dancing = false;
    run(r, 0.5);
    expect(r.mood, VesperMood.calm);
  });
}
