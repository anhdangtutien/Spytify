import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/listening_waves.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/spy_wave_fields.dart';
import 'package:spytify_ferrum/widgets/wave_picker.dart';

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('waves');
    file = File('${dir.path}/waves.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Phát nhạc liên tục trong [length], báo trạng thái mỗi giây.
  SpyWave? play(ListeningWaves waves, Duration length, {int from = 0}) {
    SpyWave? unlocked;
    for (var s = 0; s <= length.inSeconds; s++) {
      unlocked =
          waves.tick(playing: true, now: Duration(seconds: from + s)) ??
          unlocked;
    }
    return unlocked;
  }

  test('Chỉ đếm lúc nhạc đang phát, bỏ qua lúc máy ngủ', () {
    final waves = ListeningWaves(null);
    play(waves, const Duration(minutes: 1));
    expect(waves.listened, const Duration(minutes: 1));
    waves.tick(playing: false, now: const Duration(seconds: 61));
    waves.tick(playing: false, now: const Duration(seconds: 62));
    expect(waves.listened, const Duration(seconds: 61));
    waves.tick(playing: true, now: const Duration(seconds: 63));
    waves.tick(playing: true, now: const Duration(hours: 5));
    expect(waves.listened, const Duration(seconds: 61));
  });

  test('Đủ 30 phút thì mở Mưa đêm đúng một lần và nhớ sau khi mở lại app', () {
    final waves = ListeningWaves(file)..load();
    expect(waves.next, SpyWave.rain);
    expect(play(waves, const Duration(minutes: 29)), isNull);
    expect(play(waves, const Duration(minutes: 1), from: 1740), SpyWave.rain);
    expect(play(waves, const Duration(minutes: 1), from: 1800), isNull);
    waves
      ..selected = SpyWave.rain
      ..save();

    final again = ListeningWaves(file)..load();
    expect(again.minutes, 31);
    expect(again.selected, SpyWave.rain);
    expect(again.next, SpyWave.ripple);
  });

  test('Lịch sử cũ chỉ được cộng một lần', () {
    final waves = ListeningWaves(file)
      ..countHistory(const [])
      ..countHistory(const [Duration(minutes: 4), Duration(hours: 3)]);
    expect(waves.minutes, 14);
    waves.countHistory(const [Duration(minutes: 4)]);
    final again = ListeningWaves(file)
      ..load()
      ..countHistory(const [Duration(minutes: 4)]);
    expect(again.minutes, 14);

    // Người dùng mới: lịch sử chính là các bài vừa được đếm.
    final fresh = ListeningWaves(null);
    play(fresh, const Duration(minutes: 5));
    fresh.countHistory(const [Duration(minutes: 5)]);
    expect(fresh.minutes, 5);
  });

  test('File hỏng thì bắt đầu lại, không báo lỗi', () {
    file.writeAsStringSync('{hỏng');
    expect((ListeningWaves(file)..load()).listened, Duration.zero);
    file.writeAsStringSync('{"wave":"galaxy","listenedSeconds":60}');
    expect((ListeningWaves(file)..load()).selected, SpyWave.ribbon);
  });

  test('Mỗi kiểu sóng đều có hình, chuyển động và nhịp theo bass', () {
    for (final wave in SpyWave.values) {
      final field = SpyWaveField.of(wave, 960, 600, 6)..update(2, 0);
      final first = field.values.toList();
      expect(first.every((v) => v.isFinite && v >= 0), isTrue, reason: '$wave');
      final filled = first.where((v) => v > 0.36).length / first.length;
      expect(filled, inInclusiveRange(0.03, 0.8), reason: '$wave');
      field.update(2.5, 0);
      expect(field.values, isNot(first), reason: '$wave');
      field.update(2, 1);
      expect(field.values, isNot(first), reason: '$wave');
    }
  });

  for (final size in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets('Xem thử kiểu đang khóa, dùng kiểu đã mở ở $size', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      final controller = FerrumController(rustReady: false)..locale = 'vi';
      controller.waves.listened = const Duration(minutes: 70);
      controller.unlockedWave = SpyWave.ripple;
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => MaterialApp(
            theme: buildSpytifyThemeData(controller.palette),
            home: Scaffold(
              body: Stack(
                children: [
                  SingleChildScrollView(
                    child: SpyAppearancePicker(controller: controller),
                  ),
                  if (controller.unlockedWave != null)
                    WaveUnlockNotice(controller: controller),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã mở Gợn nước'), findsOneWidget);
      await tester.tap(find.text('Dùng ngay'));
      await tester.pumpAndSettle();
      expect(controller.waves.selected, SpyWave.ripple);
      expect(find.text('Đã mở Gợn nước'), findsNothing);

      await tester.ensureVisible(find.byType(SpyWaveTile));
      await tester.tap(find.byType(SpyWaveTile));
      await tester.pumpAndSettle();
      expect(find.text('Còn 50 phút để mở Cột nhạc'), findsWidgets);

      await tester.ensureVisible(find.text('Thiên hà'));
      await tester.tap(find.text('Thiên hà'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Đang xem thử Thiên hà'), findsOneWidget);
      expect(controller.waves.selected, SpyWave.ripple);

      await tester.ensureVisible(find.text('Mưa đêm'));
      await tester.tap(find.text('Mưa đêm'));
      await tester.pumpAndSettle();
      expect(controller.waves.selected, SpyWave.rain);
    });
  }
}
