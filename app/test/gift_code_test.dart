import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

AuthSessionDto _user(String id) => AuthSessionDto(
  userId: id,
  email: 'an@x.vn',
  displayName: 'An',
  authenticated: true,
);

Map<String, dynamic> _premium(String? until) => {
  'isPremium': true,
  'maxScreenShareResolution': '1080p',
  'maxScreenShareFps': 60,
  'premiumExpiresAt': until,
};

/// Máy chủ giả: chỉ mã SPY-AAAA-BBBB-CCCC là đúng.
class _GiftController extends FerrumController {
  _GiftController() : super(rustReady: false) {
    authSession = _user('a');
  }

  @override
  Future<String?> redeemGiftCode(
    String raw, {
    Future<Map<String, dynamic>?> Function(Map<String, dynamic>)? post,
  }) => super.redeemGiftCode(
    raw,
    post: (payload) async => payload['code'] == 'SPY-AAAA-BBBB-CCCC'
        ? {'ok': true, 'entitlements': _premium('2099-03-05T05:07:00Z')}
        : {'_httpError': true, 'status': 400, 'error': 'Mã đã hết hạn.'},
  );
}

void main() {
  test('mã được làm sạch trước khi gửi, đổi xong thì có Premium ngay', () async {
    final c = FerrumController(rustReady: false)..authSession = _user('a');
    addTearDown(c.dispose);
    expect(c.plan, isNull);
    Map<String, dynamic>? sent;
    final error = await c.redeemGiftCode(
      ' spy-aaaa–bbbb-cccc\n',
      post: (payload) async {
        sent = payload;
        return {'ok': true, 'entitlements': _premium(null)};
      },
    );
    expect(error, isNull);
    expect(sent, {'action': 'redeem_gift_code', 'code': 'SPY-AAAA-BBBB-CCCC'});
    expect(c.plan, (premium: true, until: null));
    expect(c.canShare1080p, isTrue);
    c.authSession = _user('b');
    expect(c.plan, isNull);
  });

  test('Premium hết hạn trong lúc mở app thì hiện là Free', () {
    final c = FerrumController(rustReady: false)..authSession = _user('a');
    addTearDown(c.dispose);
    c.applyEntitlements('a', _premium('2020-01-01T00:00:00Z'));
    expect(c.plan, (premium: false, until: null));
  });

  test('mỗi lỗi có lời báo riêng, mã sai dạng thì không gửi đi', () async {
    final c = FerrumController(rustReady: false)
      ..locale = 'en'
      ..authSession = _user('a');
    addTearDown(c.dispose);
    var asked = 0;
    Future<String?> redeem(Map<String, dynamic>? answer, [String? code]) =>
        c.redeemGiftCode(
          code ?? 'SPY-1234',
          post: (_) async {
            asked++;
            return answer;
          },
        );
    Map<String, dynamic> fail(int status, String error) => {
      '_httpError': true,
      'status': status,
      'error': error,
    };
    expect(await redeem(null, 'a b!'), contains("isn't valid"));
    expect(asked, 0);
    // Đúng các câu trong GIFT_CODE_ERRORS của website/api/account.js.
    for (final (error, shown) in [
      ('Mã không đúng hoặc đã bị thu hồi.', "isn't valid"),
      ('Mã đã hết hạn.', 'expired'),
      ('Mã đã hết lượt dùng.', 'used up'),
      ('Tài khoản này đã dùng mã đó rồi.', 'already used'),
      ('Tài khoản đã có Premium vĩnh viễn.', 'for life'),
    ]) {
      expect(await redeem(fail(400, error)), contains(shown));
    }
    expect(await redeem(fail(429, 'Too many requests')), contains('10 minutes'));
    expect(await redeem(fail(401, 'x')), contains('Sign in'));
    expect(await redeem(null), contains('connection'));
    expect(c.plan, isNull);
  });

  for (final (name, size) in [
    ('máy tính', const Size(1440, 900)),
    ('điện thoại', const Size(390, 844)),
    ('điện thoại nhỏ', const Size(320, 640)),
  ]) {
    testWidgets('nhập giftcode trong Cài đặt trên $name', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final c = _GiftController()..locale = 'vi';
      addTearDown(c.dispose);
      await tester.pumpWidget(SpytifyFerrumApp(controller: c));
      await tester.pumpAndSettle();
      c.setSection(NavSection.settings);
      await tester.pumpAndSettle();
      c.applyEntitlements('a', {'isPremium': false});
      final row = find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.text('Tài khoản và bảo mật'),
      );
      await tester.ensureVisible(row.first);
      await tester.tap(row.first);
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, 'SPY-XXXX-XXXX-XXXX');
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      expect(find.text('Đang dùng gói Free'), findsOneWidget);

      await tester.enterText(field, 'SPY-SAI-MA');
      await tester.tap(find.text('Đổi mã'));
      await tester.pumpAndSettle();
      expect(find.text('Mã đã hết hạn.'), findsOneWidget);

      await tester.enterText(field, 'spy-aaaa-bbbb-cccc');
      await tester.pump();
      expect(find.text('Mã đã hết hạn.'), findsNothing);
      await tester.tap(find.text('Đổi mã'));
      await tester.pumpAndSettle();
      expect(find.text('Đang dùng Premium'), findsOneWidget);
      expect(find.textContaining('/2099.'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
