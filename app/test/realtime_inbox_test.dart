import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/src/rust/presence_identity.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/widgets/google_two_factor_dialog.dart';

const _topics = RealtimeTopics(
  inbox: 'hop_thu',
  presence: 'chung',
  refreshIn: Duration(hours: 1),
  certificate: 'giay',
  serverKey: 'khoa',
);

/// Giấy là mã người, chữ ký đúng là chữ ký trùng với giấy.
class _FakeSigner extends PresenceSigner {
  @override
  String sign(String body) => 'usr_toi';

  @override
  PresenceOwner? open(
    RealtimeTopics topics, {
    required String certificate,
    required String body,
    required String signature,
  }) => signature != certificate
      ? null
      : PresenceOwner(
          userId: certificate,
          username: 'an',
          displayName: 'An thật',
        );
}

String _state({String signature = 'usr_an', int offsetMs = 0, String? room}) =>
    _frame('chung', 'user_presence', {
      'certificate': 'usr_an',
      'signature': signature,
      'body': jsonEncode({
        'id': 'usr_khac',
        'display_name': 'Tên giả',
        'status': 'online',
        'ts': DateTime.now().millisecondsSinceEpoch + offsetMs,
        'room': ?room,
      }),
    });

String _frame(String topic, String event, Map<String, Object?> payload) =>
    jsonEncode({
      'topic': 'realtime:$topic',
      'event': 'broadcast',
      'payload': {'type': 'broadcast', 'event': event, 'payload': payload},
    });

void main() {
  late RealtimePresenceService service;
  late List<String> calls;
  late List<String> notices;

  setUp(() {
    calls = [];
    notices = [];
    service = RealtimePresenceService(signer: _FakeSigner())
      ..useTopicsForTest(_topics, 'usr_toi')
      ..onVoiceInviteReceived = ((invite) => calls.add(invite.fromName))
      ..onDirectMessage = notices.add;
  });

  const call = {'fromDisplayName': 'An', 'isDmCall': true, 'callId': 'c1'};

  test('chỉ nhận cuộc gọi và tin báo từ kênh riêng', () {
    service
      ..handleRawMessage(_frame('hop_thu', 'voice_call_invite', call))
      ..handleRawMessage(
        _frame('hop_thu', 'dm_message_notify', {'senderId': 'usr_an'}),
      );
    expect(calls, ['An']);
    expect(notices, ['usr_an']);
  });

  test('bỏ qua cuộc gọi và tin báo giả từ kênh chung', () {
    service
      ..handleRawMessage(
        _frame('chung', 'voice_call_invite', {
          ...call,
          'targetUserId': 'usr_toi',
        }),
      )
      ..handleRawMessage(
        _frame('chung', 'dm_message_notify', {
          'senderId': 'usr_an',
          'receiverId': 'usr_toi',
        }),
      );
    expect(calls, isEmpty);
    expect(notices, isEmpty);
  });

  test('gói đổi thì báo quyền mới, chỉ nghe từ kênh riêng', () {
    final plans = <Object?>[];
    service.onEntitlementsChanged = (data) => plans.add(data['isPremium']);
    const free = {
      'entitlements': {'isPremium': false},
    };
    service
      ..handleRawMessage(_frame('chung', 'entitlements_changed', free))
      ..handleRawMessage(_frame('hop_thu', 'entitlements_changed', const {}));
    expect(plans, isEmpty);
    service.handleRawMessage(_frame('hop_thu', 'entitlements_changed', free));
    expect(plans, [false]);
  });

  test('thu hồi Premium thì Vesper về bộ điệp viên ngay', () {
    final c = FerrumController(presence: service)
      ..authSession = const AuthSessionDto(
        userId: 'usr_toi',
        email: '',
        displayName: 'Tôi',
        authenticated: true,
      )
      ..applyEntitlements('usr_toi', {'isPremium': true})
      ..vesperOutfit = VesperOutfit.casual;
    addTearDown(c.dispose);
    expect(c.vesperOutfit, VesperOutfit.casual);
    service.handleRawMessage(
      _frame('hop_thu', 'entitlements_changed', {
        'entitlements': {'isPremium': false},
      }),
    );
    expect(c.vesperOutfit, VesperOutfit.spy);
    expect(c.canShare1080p, isFalse);
  });

  test('trạng thái mang mã và tên do máy chủ xác nhận', () {
    service.handleRawMessage(_state());
    expect(service.peerPresence('usr_an')?.displayName, 'An thật');
    expect(service.isOnline('usr_khac'), isFalse);
  });

  test('bỏ trạng thái sai chữ ký, quá cũ hoặc phát lại', () {
    service
      ..handleRawMessage(_state(signature: 'usr_gia'))
      ..handleRawMessage(_state(offsetMs: -200000));
    expect(service.isOnline('usr_an'), isFalse);
    var changes = 0;
    service.onPresenceChanged = () => changes++;
    final state = _state();
    service
      ..handleRawMessage(state)
      ..handleRawMessage(state);
    expect(changes, 1);
  });

  test('biết người khác vào và rời phòng nghe nào', () {
    final room = listeningRoomKey('s1', 'c2');
    expect(room, isNot(contains('s1')));
    expect(room, isNot(listeningRoomKey('s1', 'c3')));
    var changes = 0;
    service
      ..onPresenceChanged = (() => changes++)
      ..handleRawMessage(_state(room: room));
    expect(service.onlinePeers.single.roomKey, room);
    service.handleRawMessage(_state(offsetMs: 1000));
    expect(service.onlinePeers.single.roomKey, isNull);
    expect(changes, 2);
  });

  test('thiếu tên kênh thì không kết nối', () {
    expect(RealtimeTopics.fromJson(null), isNull);
    expect(RealtimeTopics.fromJson({'inbox': '', 'presence': 'x'}), isNull);
  });

  testWidgets('hộp nhập mã 2FA chỉ mở nút khi đủ 6 số', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = FerrumController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showGoogleTwoFactorDialog(context, controller),
            child: const Text('mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12345');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Enter your 2FA code'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    // Lõi chưa chạy trong test nên phải hiện lỗi, không được coi là đã đăng nhập.
    expect(find.text('Enter your 2FA code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
