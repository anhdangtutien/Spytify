import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/services/voice_room_server.dart';

/// Tab trình duyệt của phòng thoại trên macOS và Linux.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late VoiceRoomServer server;
  late Uri page;

  Future<WebSocket> connect({String? key, String? origin}) => WebSocket.connect(
    'ws://localhost:${page.port}/control?key=${key ?? page.queryParameters['key']}',
    headers: {'origin': origin ?? 'http://localhost:${page.port}'},
  );

  setUp(() async {
    HttpOverrides.global = null;
    server = VoiceRoomServer(captureFrame: () => throw StateError('unused'));
    page = Uri.parse(
      await server.open(
        url: 'ws://127.0.0.1:1',
        token: 't',
        mic: true,
        deafened: false,
        settings: const {},
        inBrowser: true,
      ),
    );
  });
  tearDown(() => server.close());

  test('app gửi lệnh cho tab và nhận trạng thái', () async {
    final tabs = <bool>[];
    final messages = <String>[];
    server
      ..onTab = tabs.add
      ..onMessage = messages.add;
    final tab = await connect();
    final commands = tab.asBroadcastStream();
    final first = commands.first;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    server.command('setMic', 'false');
    expect(jsonDecode(await first as String), {
      'name': 'setMic',
      'argument': false,
    });
    tab.add('{"type":"state"}');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(messages, ['{"type":"state"}']);

    // Rời phòng thì tab bị ngắt, để tự tắt micro.
    final closed = commands.drain<void>();
    await server.close();
    await closed.timeout(const Duration(seconds: 5));
    expect(tabs, [true]);
  });

  test('trang web khác không điều khiển được phòng', () async {
    await expectLater(connect(key: 'sai'), throwsA(isA<WebSocketException>()));
    await expectLater(
      connect(origin: 'https://example.com'),
      throwsA(isA<WebSocketException>()),
    );
    expect(server.tabOpen, isFalse);
  });
}
