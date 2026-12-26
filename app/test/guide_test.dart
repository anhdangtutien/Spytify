import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/guide_steps.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';

final _track = TrackItem(
  id: 't1',
  title: 'Midnight Echo',
  artist: 'Spytify Artist',
  album: 'Ferrum',
  durationSecs: BigInt.from(210),
  pathOrUrl: 't1',
  source: TrackSource.catalog,
);

void main() {
  setUpAll(() async {
    // Font thử nghiệm mặc định rộng hơn font thật nên phải nạp font của app.
    for (final (family, files) in [
      (kSpyTextFont, ['BeVietnamPro-Regular', 'BeVietnamPro-Bold']),
      (kSpyDisplayFont, ['Phudu-Bold']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
      }
      await loader.load();
    }
  });

  Future<FerrumController> open(
    WidgetTester tester,
    Size size, {
    bool music = true,
    bool whatsNew = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: c));
    await tester.pumpAndSettle();
    if (music) {
      await c.playTrack(_track, queue: [_track]);
      await tester.pumpAndSettle();
    }
    showOnboardingModal(
      tester.element(find.byType(Scaffold).first),
      c,
      whatsNew: whatsNew,
    );
    await settle(tester);
    return c;
  }

  Future<void> tapSpot(WidgetTester tester, TourSpot spot) async {
    final rect = TourTarget.rectOf(spot);
    expect(rect, isNotNull, reason: '$spot không có trên màn hình');
    // Nút đầu tiên trong vùng sáng, ví dụ trái tim trong nhóm ba nút.
    await tester.tapAt(rect!.topLeft + const Offset(18, 18));
    await settle(tester);
  }

  for (final (name, size) in [
    ('Máy tính', const Size(1440, 900)),
    ('Cửa sổ nhỏ', const Size(1000, 700)),
    ('Điện thoại', const Size(390, 844)),
  ]) {
    testWidgets('$name: đi hết các chặng bằng cách bấm thật', (tester) async {
      final phone = size.width < 760;
      final c = await open(tester, size);
      final total = [
        for (final chapter in guideChapters(c, phone: phone)) ...chapter.steps,
      ].length;

      for (final chapter in guideChapters(c, phone: phone)) {
        await tester.tap(
          find.text(c.guideDone.isEmpty ? 'Bắt đầu' : 'Học tiếp'),
        );
        await settle(tester);
        for (final (index, planned) in chapter.steps.indexed) {
          final step = guideChapters(c, phone: phone)
              .expand((chapter) => chapter.steps)
              .firstWhere((step) => step.id == planned.id);
          expect(find.text(step.title), findsWidgets);
          if (step.already == null) {
            switch (step.spot) {
              case TourSpot.search when !phone:
                await tapSpot(tester, step.spot);
                await tester.enterText(find.byType(TextField).first, 'echo');
                await tester.testTextInput.receiveAction(
                  TextInputAction.search,
                );
              case TourSpot.library when !phone:
                await tapSpot(tester, step.spot);
                await tester.tap(find.text('Album của bạn').last);
              case TourSpot.rooms:
                // Chưa đăng nhập nên chưa có phòng nào để chiếu.
                break;
              default:
                await tapSpot(tester, step.spot);
            }
            await settle(tester);
            expect(c.guideDone, contains(step.id));
          }
          await tester.tap(
            find.text(index == chapter.steps.length - 1 ? 'Hoàn tất' : 'Tiếp'),
          );
          await settle(tester);
          expect(tester.takeException(), isNull);
        }
      }
      expect(c.guideDone, hasLength(total));
      expect(find.text('Làm lại từ đầu'), findsOneWidget);
    });
  }

  testWidgets('Bấm ra ngoài chỗ sáng thì app không nhận', (tester) async {
    final c = await open(tester, const Size(1440, 900));
    await tester.tap(find.text('Spy Jam').last);
    await settle(tester);
    expect(find.text('Gặp bạn bè'), findsOneWidget);
    await tester.tapAt(TourTarget.rectOf(TourSpot.appearance)!.center);
    await settle(tester);
    expect(find.text('Xong.'), findsNothing);
    expect(c.section, NavSection.home);
  });

  testWidgets('Bỏ qua không tính là xong, thoát thì trả lại app', (
    tester,
  ) async {
    final c = await open(tester, const Size(1440, 900), whatsNew: true);
    expect(find.text('Đổi kiểu sóng'), findsOneWidget);
    await tester.tap(find.text('Bỏ qua'));
    await settle(tester);
    expect(find.text('Giữ lại bài hay'), findsOneWidget);
    expect(c.guideDone, isEmpty);
    await tester.tap(find.byTooltip('Thoát hướng dẫn'));
    await settle(tester);
    expect(find.text('Giữ lại bài hay'), findsNothing);
    await tester.tapAt(TourTarget.rectOf(TourSpot.spyJam)!.center);
    await settle(tester);
    expect(c.section, NavSection.spyjam);
  });

  testWidgets('Chưa có nhạc thì chỉ cách làm nút hiện ra', (tester) async {
    await open(tester, const Size(1440, 900), music: false, whatsNew: true);
    await tester.tap(find.text('Bỏ qua'));
    await settle(tester);
    expect(find.text('Bật một bài nhạc là nút này hiện ra.'), findsOneWidget);
    expect(find.text('Tiếp'), findsOneWidget);
  });
}

/// Hướng dẫn đo lại vị trí đều đặn, nên chờ theo thời gian thay vì chờ yên.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
