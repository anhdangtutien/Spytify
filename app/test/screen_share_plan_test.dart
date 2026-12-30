import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spyjam/screen_share_dialog.dart';

AuthSessionDto _user(String id) =>
    AuthSessionDto(userId: id, email: '', displayName: id, authenticated: true);

Map<String, dynamic> _premium(DateTime until) => {
  'maxScreenShareResolution': '1080p',
  'maxScreenShareFps': 60,
  'premiumExpiresAt': until.toUtc().toIso8601String(),
};

void main() {
  FerrumController signedIn() {
    final c = FerrumController(rustReady: false)..authSession = _user('a');
    addTearDown(c.dispose);
    return c;
  }

  test('Free và chưa biết gói thì chỉ tới 720p, vẫn chọn được 60 hình', () {
    final c = signedIn();
    c.updateScreenShareConfig(resolution: '1080p', fps: 60);
    expect((c.screenShareResolution, c.screenShareFps), ('720p', 60));
    c.applyEntitlements('a', {
      'maxScreenShareResolution': '720p',
      'maxScreenShareFps': 60,
      'premiumExpiresAt': null,
    });
    expect(c.canShare1080p, isFalse);
  });

  test('Premium mở 1080p và chỉ cho đúng tài khoản đó', () {
    final c = signedIn();
    c.applyEntitlements(
      'a',
      _premium(DateTime.now().add(const Duration(days: 1))),
    );
    expect(c.screenShareResolution, '1080p');
    c.authSession = _user('b');
    expect(c.canShare1080p, isFalse);
  });

  test('Premium vừa hết hạn thì lần chia sẻ tiếp theo tự về 720p', () async {
    final c = signedIn();
    c.applyEntitlements(
      'a',
      _premium(DateTime.now().add(const Duration(milliseconds: 60))),
    );
    c.updateScreenShareConfig(resolution: '1080p', fps: 60);
    expect(c.screenShareResolution, '1080p');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    c.setScreenSharing(true);
    expect((c.screenShareResolution, c.screenShareFps), ('720p', 60));
  });

  testWidgets('bấm 1080p khi Free chỉ hiện gợi ý, không đổi lựa chọn', (
    tester,
  ) async {
    final c = signedIn();
    final picked = <String>[];
    Widget page(bool premium) => MaterialApp(
      home: Scaffold(
        body: ScreenShareQuality(
          palette: c.palette,
          resolution: '720p',
          fps: 30,
          canShare1080p: premium,
          maxFps: 60,
          onChanged: (resolution, fps) => picked.add('$resolution$fps'),
        ),
      ),
    );
    await tester.pumpWidget(page(false));
    await tester.tap(find.text('1080p Premium'));
    await tester.pump();
    expect(picked, isEmpty);
    expect(find.textContaining('720p.'), findsOneWidget);
    await tester.tap(find.text('60'));
    expect(picked, ['720p60']);
    await tester.pumpWidget(page(true));
    await tester.tap(find.text('1080p'));
    expect(picked.last, '1080p30');
  });
}
