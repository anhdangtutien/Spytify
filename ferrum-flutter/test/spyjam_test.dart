import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

class _JamController extends FerrumController {
  _JamController() : super(rustReady: false);

  @override
  List<PeerPresenceState> get listeningFriends => [
    PeerPresenceState(
      id: 'u1',
      username: 'caodem',
      displayName: 'Cáo Đêm',
      status: 'online',
      lastSeen: DateTime(2026),
      listening: 'Houdini — Dua Lipa',
    ),
  ];
}

void main() {
  Future<_JamController> openSpyJam(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _JamController()
      ..spyJamLoaded = true
      ..activeServerId = 's1'
      ..activeChannelId = 'c1'
      ..spyServers = const [
        SpyJamServerDto(id: 's1', name: 'Hội Cú Đêm', iconText: 'HC'),
      ]
      ..spyChannels = const [
        SpyJamChannelDto(id: 'c1', serverId: 's1', name: 'sảnh', kind: 'text'),
      ]
      ..spyMembers = const [
        SpyJamMember(
          id: 'u1',
          username: 'caodem',
          displayName: 'Cáo Đêm',
          isOnline: true,
        ),
      ]
      ..spyMessages = [
        SpyJamMessageDto(
          id: 'm1',
          channelId: 'c1',
          senderName: 'Cáo Đêm',
          body: 'Bản tin tuần\n${List.filled(12, 'Một dòng tin.').join('\n')}',
          reactions: const [],
          sharedAlbumCount: 0,
          createdAt: '09:00',
        ),
      ];
    controller.spyFriendUsernames.add('caodem');
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    controller.setSection(NavSection.spyjam);
    await tester.pumpAndSettle();
    return controller;
  }

  for (final (label, size) in const [
    ('desktop', Size(1440, 900)),
    ('small window', Size(1040, 640)),
    ('phone', Size(390, 844)),
  ]) {
    testWidgets('Spy Jam community and friends work on $label', (tester) async {
      final controller = await openSpyJam(tester, size);

      expect(find.text('Hội Cú Đêm'), findsOneWidget);
      expect(find.text('Bản tin tuần'), findsOneWidget);
      await tester.ensureVisible(find.text('Xem đầy đủ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem đầy đủ'));
      await tester.pumpAndSettle();
      expect(find.text('Thu gọn'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('spyjam-toggle-friends')));
      await tester.pumpAndSettle();
      expect(find.text('Trực tuyến 1'), findsOneWidget);
      await tester.tap(find.text('Cáo Đêm').first);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Nhắn tin'),
        'Chào nhé',
      );
      await tester.tap(find.byTooltip('Gửi tin nhắn'));
      await tester.pumpAndSettle();
      expect(find.text('Chào nhé'), findsOneWidget);

      await tester.tap(find.text('Nghe cùng'));
      await tester.pumpAndSettle();
      expect(controller.snapshot.title, contains('Houdini'));

      await tester.tap(find.byTooltip('Đóng đoạn chat'));
      await tester.pumpAndSettle();
      expect(find.text('Chào nhé'), findsNothing);
    });
  }
}
