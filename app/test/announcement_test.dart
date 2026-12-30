import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/src/rust/announcements.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/announcement_notice.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

AnnouncementDto _notice(
  String id, {
  String kind = 'info',
  String content = 'Nội dung',
  String? link,
}) => AnnouncementDto(
  id: id,
  title: 'Tin $id',
  content: content,
  kind: kind,
  actionUrl: link,
);

void main() {
  Future<FerrumController> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: c,
        builder: (_, _) => MaterialApp(
          theme: buildSpytifyThemeData(c.palette),
          home: Scaffold(
            body: Stack(
              children: [
                if (c.announcement != null) AnnouncementNotice(controller: c),
              ],
            ),
          ),
        ),
      ),
    );
    return c;
  }

  testWidgets('hiện lần lượt từng tin, đóng rồi thì không hiện lại', (
    tester,
  ) async {
    final c = await pump(tester, const Size(1200, 900));
    expect(find.byType(AnnouncementNotice), findsNothing);

    final plan = AnnouncementPlanDto(
      showing: [
        _notice('a', kind: 'alert'),
        _notice('b'),
      ],
    );
    c.applyAnnouncementPlan(plan);
    await tester.pumpAndSettle();
    expect(find.text('Tin a'), findsOneWidget);
    expect(find.text('Khẩn cấp'), findsOneWidget);
    expect(find.text('Xem chi tiết'), findsNothing);

    await tester.tap(find.text('Đã hiểu'));
    await tester.pumpAndSettle();
    expect(find.text('Tin b'), findsOneWidget);
    expect(find.text('Khẩn cấp'), findsNothing);

    await tester.tap(find.text('Đã hiểu'));
    c.applyAnnouncementPlan(plan);
    await tester.pumpAndSettle();
    expect(find.byType(AnnouncementNotice), findsNothing);
  });

  testWidgets('tin dài trên điện thoại vẫn bấm được nút', (tester) async {
    final c = await pump(tester, const Size(360, 640));
    c.applyAnnouncementPlan(
      AnnouncementPlanDto(
        showing: [
          _notice(
            'dai',
            content: 'Nội dung dài. ' * 280,
            link: 'https://spytify.stream/',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Xem chi tiết').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Đóng'));
    await tester.pump();
    expect(c.announcement, isNull);
  });

  testWidgets('Admin gỡ tin thì thẻ biến mất', (tester) async {
    final c = await pump(tester, const Size(1200, 900));
    c.applyAnnouncementPlan(AnnouncementPlanDto(showing: [_notice('a')]));
    await tester.pumpAndSettle();
    expect(find.byType(AnnouncementNotice), findsOneWidget);
    c.applyAnnouncementPlan(const AnnouncementPlanDto(showing: []));
    await tester.pump();
    expect(find.byType(AnnouncementNotice), findsNothing);
  });
}
