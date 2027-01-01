import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spyjam/create_server_dialog.dart';

Map<String, dynamic> _full({required bool premium}) => {
  'ok': false,
  'code': 'SERVER_LIMIT_REACHED',
  'owned': premium ? 5 : 2,
  'limit': premium ? 5 : 2,
  'isPremium': premium,
  'premiumLimit': 5,
};

/// Máy chủ giả: tài khoản Free đã tạo đủ 2 máy chủ.
class _FullController extends FerrumController {
  _FullController() : super(rustReady: false);

  @override
  Future<bool> createSpyJamServer({
    required String name,
    String description = '',
    String? iconPath,
    bool isPublic = false,
    List<({String name, String kind})>? channels,
  }) async {
    statusNotice = FerrumController.createServerError(_full(premium: false));
    return false;
  }
}

void main() {
  setUpAll(() async {
    // Font thử nghiệm mặc định rộng hơn font thật nên phải nạp font của app.
    for (final (family, file) in [
      (kSpyTextFont, 'BeVietnamPro-Regular'),
      (kSpyDisplayFont, 'Phudu-Bold'),
    ]) {
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });

  test('lời báo nói đúng giới hạn của từng gói', () {
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    expect(
      FerrumController.createServerError(_full(premium: false)),
      'Tài khoản Free tạo được tối đa 2 máy chủ, bạn đang có 2. Xóa bớt máy chủ cũ, hoặc lên Premium để tạo tối đa 5.',
    );
    final premium = FerrumController.createServerError(_full(premium: true));
    expect(premium, contains('tối đa 5 máy chủ'));
    expect(premium, isNot(contains('lên Premium')));
    // Admin đặt Premium không hơn Free thì đừng mời lên Premium.
    expect(
      FerrumController.createServerError({
        ..._full(premium: false),
        'premiumLimit': 2,
      }),
      isNot(contains('lên Premium')),
    );
    for (final other in [
      null,
      {'_httpError': true, 'status': 503, 'error': 'x'},
    ]) {
      expect(
        FerrumController.createServerError(other),
        contains('Kiểm tra mạng'),
      );
    }
  });

  testWidgets('hộp tạo máy chủ hiện lời báo và vẫn mở trên điện thoại', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(375, 667)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _FullController()..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).first);
    showCreateSpyJamServerDialog(context, controller);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('server-name')),
      'Hội nghe đêm',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo máy chủ').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('lên Premium để tạo tối đa 5'), findsOneWidget);
    expect(find.byKey(const ValueKey('server-name')), findsOneWidget);
  });
}
