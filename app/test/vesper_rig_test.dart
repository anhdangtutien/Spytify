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
