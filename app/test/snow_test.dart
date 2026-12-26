import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/widgets/christmas_snow_overlay.dart';

void main() {
  test('settled snow breaks in small pieces and grows back', () {
    final bank = SnowBank()..resize(1440);
    int broken() => bank.depth.where((depth) => depth < 1).length;

    bank.knock(700);
    expect(broken() * SnowBank.cell, inInclusiveRange(12, 48));
    expect(bank.depth[(700 / SnowBank.cell).round()], 0);
    expect(bank.depth.first, 1);
    expect(bank.depth.last, 1);
    expect(bank.crumbs, isNotEmpty);

    // Đổi bài chỉ rụng vài mảng, phần lớn tuyết vẫn còn.
    bank.shake();
    expect(broken(), lessThan(bank.depth.length ~/ 5));

    for (var i = 0; i < 400; i++) {
      bank.step(1 / 30);
    }
    expect(broken(), 0);
    expect(bank.crumbs, isEmpty);
  });

  test('knocking at the window edges stays in range', () {
    final bank = SnowBank()
      ..resize(390)
      ..knock(-30)
      ..knock(0)
      ..knock(390)
      ..knock(900);
    expect(bank.depth.first, lessThan(1));
  });
}
