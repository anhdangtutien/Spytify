import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

class _JamController extends FerrumController {
  _JamController() : super(rustReady: false) {
    locale = 'vi';
  }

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
        SpyJamChannelDto(
          id: 'c2',
          serverId: 's1',
          name: 'Hầm Cú',
          kind: 'voice',
        ),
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

    testWidgets('Listening room works on $label', (tester) async {
      final controller = await openSpyJam(tester, size);
      final tracks = [
        for (final title in ['Bài một', 'Bài hai', 'Bài ba'])
          TrackItem(
            id: title,
            title: title,
            artist: 'Ca sĩ',
            album: '',
            durationSecs: BigInt.from(200),
            pathOrUrl: title,
            source: TrackSource.catalog,
          ),
      ];
      await controller.playTrack(tracks.first, queue: tracks);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Hầm Cú').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hầm Cú').first);
      await tester.pumpAndSettle();
      expect(controller.inListeningRoom, isTrue);
      expect(find.text('Bài một'), findsOneWidget);
      expect(find.byTooltip('Tạm dừng'), findsOneWidget);

      await tester.tap(find.text('Hàng chờ'));
      await tester.pumpAndSettle();
      expect(find.text('Bài hai'), findsOneWidget);
      await tester.tap(find.byTooltip('Bỏ khỏi hàng chờ').first);
      await tester.pumpAndSettle();
      expect(find.text('Bài hai'), findsNothing);
      expect(find.text('Bài ba'), findsOneWidget);

      await tester.tap(find.text('Lời'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('To tell you how I feel'));
      await tester.pumpAndSettle();
      expect(controller.snapshot.positionSec, 8);

      await tester.tap(find.byTooltip('Tắt mic'));
      await tester.pumpAndSettle();
      expect(find.text('Đã tắt mic'), findsOneWidget);

      await tester.tap(find.byTooltip('Xem YouTube cùng nhau'));
      await tester.pumpAndSettle();
      expect(find.text('Dán link YouTube để xem'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng xem chung'));
      await tester.pumpAndSettle();

      controller
        ..activeRadioStreamUrl = 'https://www.youtube.com/watch?v=jfKfPfyJRdk'
        ..activeRadioStreamTitle = 'Lofi đêm'
        ..activeRadioIsStation = true
        ..activeRadioVoiceRoomName = controller.voiceRoomName
        ..setRadioBotVolume(0.5);
      await tester.pumpAndSettle();
      expect(find.text('Lofi đêm'), findsOneWidget);
      await tester.tap(find.byTooltip('Tắt tiếng bot'));
      await tester.pumpAndSettle();
      expect(controller.radioBotMuted, isTrue);

      await tester.tap(find.byTooltip('Rời phòng'));
      await tester.pumpAndSettle();
      expect(controller.inVoiceCall, isFalse);
      expect(controller.inListeningRoom, isFalse);
      expect(find.byTooltip('Rời phòng'), findsNothing);
    });
  }

  testWidgets('each voice room keeps its own chat', (tester) async {
    final controller = await openSpyJam(tester, const Size(1440, 900));
    final textChannel = controller.activeChannelId;
    await controller.sendSpyJamMessage('Tin ở kênh chữ');

    await tester.tap(find.text('Hầm Cú').first);
    await tester.pumpAndSettle();
    expect(controller.activeChannelId, controller.voiceChannelId);
    expect(controller.activeChannelId, isNot(textChannel));
    expect(find.textContaining('Tin ở kênh chữ'), findsNothing);
    await controller.sendSpyJamMessage('Tin trong phòng');
    await tester.pumpAndSettle();
    expect(find.textContaining('Tin trong phòng'), findsOneWidget);

    controller.setListeningRoomOpen(false);
    await tester.pumpAndSettle();
    expect(controller.activeChannelId, textChannel);
    expect(find.textContaining('Tin ở kênh chữ'), findsOneWidget);
    expect(find.textContaining('Tin trong phòng'), findsNothing);

    await controller.openCurrentListeningRoom();
    await tester.pumpAndSettle();
    expect(find.textContaining('Tin trong phòng'), findsOneWidget);
    controller.toggleVoiceCall();
    await tester.pumpAndSettle();
    expect(controller.activeChannelId, textChannel);
  });

  testWidgets('bot commands can be picked with the keyboard', (tester) async {
    await openSpyJam(tester, const Size(1440, 900));
    final input = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          (widget.decoration?.hintText?.startsWith('Nhắn #') ?? false),
    );
    String typed() => tester.widget<TextField>(input).controller!.text;

    // Chữ hoa vẫn ra gợi ý; dòng đầu là /p, xuống hai lần là /pa.
    await tester.enterText(input, '/P');
    await tester.pump();
    expect(find.text('Lệnh Bot phòng thoại'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(typed(), '/pa ');
    expect(find.textContaining('Chọn album để phát'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.textContaining('Chọn album để phát'), findsNothing);

    // Đã gõ tên bài thì Enter gửi tin, không bị gợi ý chặn.
    await tester.enterText(input, '/p Houdini');
    await tester.pump();
    expect(find.text('Lệnh Bot phòng thoại'), findsNothing);
  });
}
