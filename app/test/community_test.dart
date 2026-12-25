import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/voice_settings.dart';
import 'package:spytify_ferrum/widgets/spyjam/create_channel_dialog.dart';

void main() {
  Future<FerrumController> openFriends(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    await tester.pumpAndSettle();
    controller
      ..setSection(NavSection.spyjam)
      ..spyMembers = const [
        SpyJamMember(id: '1', username: 'cao', displayName: 'Cáo Đêm'),
        SpyJamMember(id: '2', username: 'meo', displayName: 'Mèo Mun'),
      ];
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('received and sent friend requests stay apart', (tester) async {
    final controller = await openFriends(tester);
    controller.spyPendingRequestUsernames.add('cao');
    await controller.sendFriendRequest('meo');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lời mời 1'));
    await tester.pumpAndSettle();
    expect(find.text('Chấp nhận'), findsOneWidget);
    expect(find.text('Thu hồi'), findsOneWidget);

    await tester.tap(find.text('Chấp nhận'));
    await tester.pumpAndSettle();
    expect(controller.spyFriendUsernames, contains('cao'));
    expect(controller.spyFriendUsernames, isNot(contains('meo')));
  });

  testWidgets('community tab lists servers, not people', (tester) async {
    final controller = await openFriends(tester);
    controller.communities = const [
      SpyJamCommunity(id: 'lofi', name: 'Lofi mỗi tối', memberCount: 38),
    ];
    await tester.tap(find.text('Cộng đồng'));
    await tester.pumpAndSettle();
    expect(find.text('Lofi mỗi tối'), findsOneWidget);
    expect(find.text('Cáo Đêm'), findsNothing);

    await tester.tap(find.text('Xin vào'));
    await tester.pumpAndSettle();
    expect(controller.communities.single.requested, isTrue);
    expect(controller.spyServers.any((s) => s.id == 'lofi'), isFalse);
    expect(find.text('Hủy yêu cầu'), findsOneWidget);
  });

  testWidgets('one popup adds a channel or a room', (tester) async {
    final controller = await openFriends(tester);
    controller
      ..spyServers = const [
        SpyJamServerDto(id: 'a', name: 'Hội nghe đêm', iconText: 'HN'),
      ]
      ..activeServerId = 'a';
    final context = tester.element(find.byType(Scaffold).first);
    showCreateChannelDialog(context, controller, voice: true).ignore();
    await tester.pumpAndSettle();
    expect(find.text('Tạo phòng'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'đêm khuya');
    // Đổi ý giữa chừng vẫn giữ tên đã gõ.
    await tester.tap(find.text('Kênh chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo kênh'));
    await tester.pumpAndSettle();
    expect(controller.spyChannels.last.name, 'đêm khuya');
    expect(controller.spyChannels.last.kind, 'text');
  });

  test('voice settings survive a restart and bad data', () {
    const settings = VoiceSettings(
      micLabel: 'USB Mic',
      micVolume: 1.4,
      noiseSuppression: false,
    );
    final loaded = VoiceSettings.fromJson(settings.toJson());
    expect(loaded.toJson(), settings.toJson());
    expect(
      VoiceSettings.fromJson(const {'micVolume': 'x', 'micLabel': 3}).toJson(),
      const VoiceSettings().toJson(),
    );
  });
}
