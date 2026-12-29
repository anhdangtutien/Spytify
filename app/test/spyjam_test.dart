import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/widgets/spyjam/server_settings_dialog.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/voice_room.dart';

class _JamController extends FerrumController {
  _JamController() : super(rustReady: false) {
    locale = 'vi';
  }

  List<PeerPresenceState> peers = const [];

  @override
  List<PeerPresenceState> get onlinePeers => peers;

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
      ..spyJamShowFriends = false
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
      if (size.width < 600) {
        final firstTextChannel = controller.spyChannels.firstWhere(
          (ch) => ch.kind != 'voice',
        );
        await tester.tap(find.text(firstTextChannel.name).first);
        await tester.pumpAndSettle();
      }
      expect(find.text('Bản tin tuần'), findsOneWidget);
      await tester.ensureVisible(find.text('Xem đầy đủ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem đầy đủ'));
      await tester.pumpAndSettle();
      expect(find.text('Thu gọn'), findsOneWidget);
      if (size.width < 600) {
        await tester.tap(find.byTooltip('Danh sách phòng'));
        await tester.pumpAndSettle();
      }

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

      await tester.tap(find.text('Hàng chờ').last);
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

      await tester.tap(find.byTooltip('Bật mic'));
      controller.voiceDeviceFailed('mic', 'NotAllowedError');
      await tester.pumpAndSettle();
      expect(find.text('Đã tắt mic'), findsOneWidget);
      expect(find.textContaining('chưa ai nghe thấy bạn'), findsOneWidget);
      await tester.tap(find.byTooltip('Bật mic'));
      await tester.pumpAndSettle();
      expect(find.textContaining('chưa ai nghe thấy bạn'), findsNothing);

      await tester.tap(find.byTooltip('Xem YouTube cùng nhau'));
      await tester.pumpAndSettle();
      expect(find.text('Dán link YouTube để xem'), findsOneWidget);
      expect(find.byKey(const ValueKey('spyjam-watch-people')), findsOneWidget);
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
    expect(find.text('Tin ở kênh chữ'), findsNothing);
    await controller.sendSpyJamMessage('Tin trong phòng');
    await tester.pumpAndSettle();
    expect(find.textContaining('Tin trong phòng'), findsOneWidget);

    controller.setListeningRoomOpen(false);
    await tester.pumpAndSettle();
    expect(controller.activeChannelId, textChannel);
    expect(find.text('Tin ở kênh chữ'), findsOneWidget);
    expect(find.textContaining('Tin trong phòng'), findsNothing);

    await controller.openCurrentListeningRoom();
    await tester.pumpAndSettle();
    expect(find.textContaining('Tin trong phòng'), findsOneWidget);
    controller.toggleVoiceCall();
    await tester.pumpAndSettle();
    expect(controller.activeChannelId, textChannel);
  });

  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('managers can delete channels and rooms at $size', (
      tester,
    ) async {
      final controller = await openSpyJam(tester, size);
      Future<void> openMenu(String name) async {
        final menu = find.byTooltip('Tùy chọn cho $name');
        await tester.ensureVisible(menu);
        await tester.pumpAndSettle();
        await tester.tap(menu);
        await tester.pumpAndSettle();
      }

      // Kênh và phòng cuối cùng phải giữ lại.
      await openMenu('sảnh');
      expect(find.text('Xóa kênh'), findsNothing);
      expect(
        find.text('Máy chủ cần giữ ít nhất một kênh chat'),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      controller.spyChannels = [
        ...controller.spyChannels,
        const SpyJamChannelDto(
          id: 'c3',
          serverId: 's1',
          name: 'nháp',
          kind: 'text',
        ),
        const SpyJamChannelDto(
          id: 'c4',
          serverId: 's1',
          name: 'Phòng thử',
          kind: 'voice',
        ),
      ];
      await controller.selectChannel('c3');
      controller.toggleVoiceCall(roomName: 'Phòng thử', channelId: 'c4');
      await tester.pumpAndSettle();

      await openMenu('nháp');
      await tester.tap(find.text('Xóa kênh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(controller.spyChannels, hasLength(4));

      await openMenu('nháp');
      await tester.tap(find.text('Xóa kênh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa kênh'));
      await tester.pumpAndSettle();
      expect(controller.activeChannelId, 'c1');

      await openMenu('Phòng thử');
      await tester.tap(find.text('Xóa phòng'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa phòng'));
      await tester.pumpAndSettle();
      expect(controller.inVoiceCall, isFalse);
      expect(controller.spyChannels.map((ch) => ch.id), ['c1', 'c2']);
    });
  }

  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('managers can rename a room people are in at $size', (
      tester,
    ) async {
      final controller = await openSpyJam(tester, size);
      controller.spyChannels = [
        ...controller.spyChannels,
        const SpyJamChannelDto(
          id: 'c3',
          serverId: 's1',
          name: 'Phòng khuya',
          kind: 'voice',
        ),
      ];
      controller.toggleVoiceCall(roomName: 'Hầm Cú', channelId: 'c2');
      await tester.pumpAndSettle();

      final menu = find.byTooltip('Tùy chọn cho Hầm Cú');
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đổi tên phòng'));
      await tester.pumpAndSettle();

      Future<void> save(String name) async {
        await tester.enterText(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(TextField),
          ),
          name,
        );
        await tester.pump();
        await tester.tap(find.text('Lưu tên'));
        await tester.pumpAndSettle();
      }

      await save('phòng khuya');
      expect(find.text('Máy chủ đã có phòng tên "phòng khuya".'), findsOne);
      expect(controller.spyChannels[1].name, 'Hầm Cú');

      await save('  Tổ Cú  ');
      expect(find.byType(Dialog), findsNothing);
      expect(controller.spyChannels.map((ch) => (ch.id, ch.name)), [
        ('c1', 'sảnh'),
        ('c2', 'Tổ Cú'),
        ('c3', 'Phòng khuya'),
      ]);
      expect(controller.inVoiceCall, isTrue);
      expect(controller.voiceChannelId, 'c2');
      expect(controller.voiceRoomName, 'Tổ Cú');
      expect(find.byTooltip('Tùy chọn cho Tổ Cú'), findsOneWidget);
    });
  }

  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('rooms show who is in them at $size', (tester) async {
      final controller = await openSpyJam(tester, size);
      controller.peers = [
        for (final (id, name, room) in const [
          ('u1', 'Cáo Đêm', 'c2'),
          ('u2', 'Mèo Mun', 'c2'),
          ('u3', 'Sao Hôm', 'khác'),
        ])
          PeerPresenceState(
            id: id,
            username: id,
            displayName: name,
            status: 'online',
            lastSeen: DateTime(2026),
            roomKey: listeningRoomKey('s1', room),
          ),
      ];
      controller.setSpyPresenceStatus('dnd');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cáo Đêm'), findsOneWidget);
      expect(find.byTooltip('Mèo Mun'), findsOneWidget);
      expect(find.byTooltip('Sao Hôm'), findsNothing);

      controller.toggleVoiceCall(roomName: 'Hầm Cú', channelId: 'c2');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Khách'), findsOneWidget);

      // Đã nối thoại thì theo danh sách của phòng, không theo trạng thái cũ.
      controller.voiceRoom.value = const VoiceRoomState(
        connected: true,
        people: [
          VoicePerson(id: 'u2', name: 'Mèo Mun', micOn: true, speaking: false),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cáo Đêm'), findsNothing);
      expect(find.byTooltip('Mèo Mun'), findsOneWidget);

      controller.toggleVoiceCall();
      controller.peers = const [];
      controller.setSpyPresenceStatus('idle');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mèo Mun'), findsNothing);
      expect(find.byTooltip('Khách'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('a server can have several music bots at $size', (
      tester,
    ) async {
      final controller = await openSpyJam(tester, size);
      final serverId = controller.activeServerId!;
      unawaited(
        showSpyJamServerSettingsDialog(
          tester.element(find.byType(Scaffold).first),
          controller,
          serverId: serverId,
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(String label) async {
        await tester.ensureVisible(find.text(label).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      Future<void> addBot(String name) async {
        await tap('Thêm bot nhạc');
        await tester.enterText(find.byType(TextField).last, name);
        await tap('Thêm bot');
      }

      await addBot('Bot Lofi');
      // Id lấy theo mili giây, nên chờ một nhịp thật giữa hai bot.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await addBot('Bot Rap');
      expect(
        [
          for (final bot in controller.musicBotsOf(serverId))
            (bot.name, bot.prefix),
        ],
        [('Rhythm', '/'), ('Bot Lofi', '!'), ('Bot Rap', '.')],
      );
      expect(controller.musicBotCalledBy('!p Houdini')?.name, 'Bot Lofi');
      expect(controller.musicBotCalledBy('/p Houdini')?.name, 'Rhythm');
      expect(controller.musicBotCalledBy('Houdini'), isNull);

      // Bot nào được gọi thì bot đó phát.
      controller.toggleVoiceCall();
      await controller.sendSpyJamMessage('.p Houdini');
      await tester.pumpAndSettle();
      expect(controller.activeRadioBotName, 'Bot Rap');

      await tester.ensureVisible(find.text('Chỉnh').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chỉnh').last);
      await tester.pumpAndSettle();
      await tap('Xóa bot');
      await tap('Xóa bot');
      expect(controller.musicBotsOf(serverId).map((bot) => bot.name), [
        'Rhythm',
        'Bot Lofi',
      ]);
      expect(controller.activeRadioStreamUrl, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('messages can be edited, pinned and deleted at $size', (
      tester,
    ) async {
      final controller = await openSpyJam(tester, size);
      if (size.width < 600) {
        final firstTextChannel = controller.spyChannels.firstWhere(
          (ch) => ch.kind != 'voice',
        );
        await tester.tap(find.text(firstTextChannel.name).first);
        await tester.pumpAndSettle();
      }
      await controller.sendSpyJamMessage('Tin gốc');
      await tester.pumpAndSettle();
      Future<void> choose(String text, String item) async {
        final tile = find.ancestor(
          of: find.text(text),
          matching: find.byWidgetPredicate(
            (widget) => '${widget.runtimeType}' == '_MessageTile',
          ),
        );
        await tester.tap(
          find.descendant(
            of: tile,
            matching: find.byTooltip('Tùy chọn tin nhắn'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(item));
        await tester.pumpAndSettle();
      }

      final input = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.hintText?.startsWith('Nhắn #') ?? false),
      );
      await tester.enterText(input, 'đang gõ dở');
      await choose('Tin gốc', 'Sửa tin nhắn');
      expect(find.text('Đang sửa tin nhắn'), findsOneWidget);
      await tester.enterText(input, 'Tin đã sửa');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Tin gốc'), findsNothing);
      expect(find.text('(đã sửa)'), findsOneWidget);
      expect(find.text('đang gõ dở'), findsOneWidget);

      await choose('Tin đã sửa', 'Ghim tin nhắn');
      expect(controller.pinnedSpyMessages.single.body, 'Tin đã sửa');
      await choose('Tin đã sửa', 'Bỏ ghim tin nhắn');
      expect(controller.pinnedSpyMessages, isEmpty);

      await choose('Tin đã sửa', 'Xóa tin nhắn');
      await tester.tap(find.text('Xóa'));
      await tester.pumpAndSettle();
      expect(find.text('Tin đã sửa'), findsNothing);
      expect(controller.spyMessages, hasLength(1));
    });
  }

  testWidgets('song counts line up in the album picker', (tester) async {
    final controller = await openSpyJam(tester, const Size(1440, 900));
    controller.albums = [
      for (final (name, count) in const [('Gym', 14), ('Rigaloony Mashups', 6)])
        AlbumSummary(
          id: name,
          name: name,
          description: '',
          trackCount: count,
          createdAt: 0,
        ),
    ];
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.hintText?.startsWith('Nhắn #') ?? false),
      ),
      '/pa ',
    );
    await tester.pump();
    expect(
      tester.getTopRight(find.text('14 bài')).dx,
      tester.getTopRight(find.text('6 bài')).dx,
    );
  });

  testWidgets('the profile card stays inside the window', (tester) async {
    final controller = await openSpyJam(tester, const Size(1440, 640));
    controller
      ..spyMembers = [
        for (var i = 0; i < 9; i++)
          SpyJamMember(
            id: 'm$i',
            username: 'nguoi$i',
            displayName: 'Người $i',
            isOnline: false,
          ),
      ]
      ..setSpyPresenceStatus('idle');
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final last = [
      for (var i = 0; i < 9; i++)
        if (find.text('Người $i').hitTestable().evaluate().isNotEmpty) i,
    ].last;
    await mouse.moveTo(tester.getCenter(find.text('Người $last')));
    await tester.pumpAndSettle();
    expect(find.text('Bấm để xem'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('Bấm để xem')).dy, lessThan(632));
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

  testWidgets('phòng nghe đứng trước, kênh chat hiện tin cuối', (tester) async {
    await openSpyJam(tester, const Size(1440, 900));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cáo Đêm: Bản tin tuần'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Phòng nghe')).dy,
      lessThan(tester.getTopLeft(find.text('Kênh chat')).dy),
    );
  });

  testWidgets('kéo máy chủ thì báo sẽ đứng sau ai', (tester) async {
    final controller = await openSpyJam(tester, const Size(1440, 900));
    controller
      ..setSpyJamShowFriends(true)
      ..spyServers = const [
        SpyJamServerDto(id: 's1', name: 'Hội Cú Đêm', iconText: 'HC'),
        SpyJamServerDto(id: 's2', name: 'Lớp Cáo', iconText: 'LC'),
        SpyJamServerDto(id: 's3', name: 'Mèo Mun', iconText: 'MM'),
      ]
      ..setSpyJamShowFriends(false);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(tester.getCenter(find.text('HC')));
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Đặt sau Lớp Cáo'), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('spyjam-server-drop')), findsNothing);
    expect([for (final s in controller.spyServers) s.id], ['s2', 's1', 's3']);
  });
}
