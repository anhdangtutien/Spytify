import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/spy_mentions.dart';

const _fox = SpyJamMember(
  id: 'u1',
  username: 'caodem',
  displayName: 'Cáo Đêm',
  roleLabel: 'MOD',
  isOnline: true,
);
const _owl = SpyJamMember(id: 'u2', username: 'cu.meo', displayName: 'Cú Mèo');
const _me = SpyJamMember(id: 'me', username: 'triet', displayName: 'Triết');
const _members = [_owl, _fox, _me];

class _Controller extends FerrumController {
  _Controller() : super(rustReady: false) {
    locale = 'vi';
  }

  String? clipboard;
  final uploads = <String>[];
  bool uploadWorks = true;

  @override
  Future<String?> clipboardImagePath() async => clipboard;

  @override
  Future<String?> uploadImageToR2({
    required String folder,
    required String scope,
    required String filePath,
  }) async {
    uploads.add(filePath);
    uploadError = 'Chưa tải lên được.';
    return uploadWorks ? 'https://cdn.spytify.stream/chat/a.png' : null;
  }
}

SpyJamMessageDto _message(String id, String body, {String sender = 'u1'}) =>
    SpyJamMessageDto(
      id: id,
      channelId: 'c1',
      senderName: 'Cáo Đêm',
      senderId: sender,
      body: body,
      reactions: const [],
      sharedAlbumCount: 0,
      createdAt: '09:00',
    );

void main() {
  test('chỉ tính tên có thật và @everyone khi được phép', () {
    String cut(String text, {bool everyone = false}) => [
      for (final m in findSpyMentions(text, _members, everyone: everyone))
        text.substring(m.start, m.end),
    ].join('|');

    expect(cut('chào @CaoDem, @cu.meo. và @ai_do'), '@CaoDem|@cu.meo');
    expect(cut('thư gửi a@caodem'), '');
    expect(cut('@everyone ơi'), '');
    expect(cut('@everyone, @triet', everyone: true), '@everyone|@triet');
    expect(cut('@everyones', everyone: true), '');
  });

  test('gợi ý theo phần đang gõ trước con trỏ, không cần dấu', () {
    expect(spyMentionBeingTyped('hi @ca nhé', 6), (start: 3, query: 'ca'));
    expect(spyMentionBeingTyped('hi @ca nhé', 10), null);
    expect(spyMentionBeingTyped('a@ca', 4), null);
    expect(spyMentionMatches('cao', _members), [_fox]);
    expect(spyMentionMatches('c', _members), [_fox, _owl]);
    expect(spyMentionMatches('meo', _members), [_owl]);
  });

  Future<_Controller> open(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final controller = _Controller()
      ..spyJamLoaded = true
      ..spyJamShowFriends = false
      ..authSession = const AuthSessionDto(
        userId: 'me',
        email: '',
        displayName: 'Triết',
        authenticated: true,
      )
      ..activeServerId = 's1'
      ..activeChannelId = 'c1'
      ..spyServers = const [
        SpyJamServerDto(id: 's1', name: 'Hội Cú Đêm', iconText: 'HC'),
      ]
      ..spyChannels = const [
        SpyJamChannelDto(id: 'c1', serverId: 's1', name: 'sảnh', kind: 'text'),
      ]
      ..spyMembers = _members
      ..spyMessages = [
        _message('m1', '@everyone tối nay nghe nhạc nhé'),
        _message('m2', '@triet chọn bài với @cu.meo đi'),
        _message('m3', 'ok @cu.meo', sender: 'u9'),
      ];
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    controller.setSection(NavSection.spyjam);
    await tester.pumpAndSettle();
    if (size.width < 600) {
      await tester.tap(find.text('sảnh').first);
      await tester.pumpAndSettle();
    }
    return controller;
  }

  final input = find.byWidgetPredicate(
    (w) =>
        w is TextField &&
        (w.decoration?.hintText?.startsWith('Nhắn #') ?? false),
  );
  String typed(WidgetTester tester) =>
      tester.widget<TextField>(input).controller!.text;

  for (final size in const [Size(1440, 900), Size(390, 844)]) {
    testWidgets('gõ @ thì chọn được người để nhắc ở $size', (tester) async {
      final c = await open(tester, size: size);

      await tester.enterText(input, 'chào @');
      await tester.pumpAndSettle();
      expect(find.text('Nhắc tên'), findsOneWidget);
      expect(find.text('Nhắc cả máy chủ'), findsOneWidget);
      expect(find.text('@caodem'), findsOneWidget);
      expect(find.text('@triet'), findsNothing);

      await tester.enterText(input, 'chào @cu');
      await tester.pumpAndSettle();
      await tester.tap(find.text('@cu.meo'));
      await tester.pumpAndSettle();
      expect(typed(tester), 'chào @cu.meo ');
      expect(find.text('Nhắc tên'), findsNothing);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(c.spyMessages.last.body, 'chào @cu.meo');
      expect(tester.takeException(), null);
    });
  }

  testWidgets('chọn người bằng phím, Esc thì đóng gợi ý', (tester) async {
    await open(tester);
    await tester.enterText(input, '@c');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(typed(tester), '@cu.meo ');

    await tester.enterText(input, '@c');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Nhắc tên'), findsNothing);
    expect(typed(tester), '@c');
  });

  testWidgets('tin nhắc mình được nhận ra, tin của mình thì không', (
    tester,
  ) async {
    final c = await open(tester);
    bool pings(String body, {String sender = 'u1'}) =>
        c.spyMessageMentionsMe(_message('x', body, sender: sender), 's1');
    expect(pings('@triet ơi'), true);
    expect(pings('@everyone ơi'), true);
    expect(pings('@caodem ơi'), false);
    expect(pings('@triet ơi', sender: 'me'), false);
    expect(find.text('@Triết'), findsOneWidget);
    expect(find.text('@Cú Mèo'), findsNWidgets(2));
  });

  testWidgets('bị nhắc lúc đang ở trang khác thì máy chủ có số @', (
    tester,
  ) async {
    final c = await open(tester);
    c
      ..spyPresenceStatus = 'dnd'
      ..inVoiceCall = true;
    await c.selectChannel('c1');
    void arrive(String id, String body, {String? clientId}) =>
        c.handleRoomMessage('u1', {
          'type': 'chatDelta',
          'chatKey': 's1::c1',
          'delta': {
            'op': 'add',
            'id': id,
            'clientId': ?clientId,
            'channelId': 'c1',
            'senderName': 'Cáo Đêm',
            'body': body,
          },
        });

    arrive('a1', '@triet đang xem nên không đếm');
    expect(c.mentionCountForServer('s1'), 0);

    c.setSection(NavSection.home);
    arrive('a2', 'tin thường');
    arrive('opt_3', '@triet vào phòng đi');
    arrive('a3', '@triet vào phòng đi', clientId: 'opt_3');
    expect(c.mentionCountForServer('s1'), 1);
    expect(c.unreadCountForServer('s1'), 1);

    c.setSection(NavSection.spyjam);
    expect(c.mentionCountForServer('s1'), 0);
    await tester.pumpAndSettle();
  });

  testWidgets('dán ảnh thì xem trước, bấm gửi mới gửi cùng chữ', (
    tester,
  ) async {
    final c = await open(tester);
    final before = c.spyMessages.length;
    final folder = Directory.systemTemp.createTempSync('spytify_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    final picture = File('${folder.path}/mau.png');
    await tester.runAsync(
      () => picture.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        ),
      ),
    );
    c.clipboard = picture.path;

    final modifier = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    Future<void> paste() async {
      await tester.tap(input);
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    await paste();
    expect(find.text('Ảnh sẽ gửi cùng tin nhắn'), findsOneWidget);
    expect(c.uploads, isEmpty);
    await tester.tap(find.byTooltip('Bỏ ảnh'));
    await tester.pumpAndSettle();
    expect(find.text('Ảnh sẽ gửi cùng tin nhắn'), findsNothing);

    await paste();
    await tester.enterText(input, 'xem này');
    c.uploadWorks = false;
    await tester.tap(find.byTooltip('Gửi tin nhắn'));
    await tester.pumpAndSettle();
    expect(c.spyMessages.length, before);
    expect(find.text('Chưa tải lên được.'), findsOneWidget);
    expect(typed(tester), 'xem này');

    c.uploadWorks = true;
    await tester.tap(find.byTooltip('Gửi tin nhắn'));
    await tester.pumpAndSettle();
    expect(c.spyMessages.length, before + 1);
    expect(c.spyMessages.last.body, 'xem này');
    expect(c.spyMessages.last.imageUrl, contains('cdn.spytify.stream'));
    expect(find.text('Ảnh sẽ gửi cùng tin nhắn'), findsNothing);
    expect(typed(tester), '');
  });
}
