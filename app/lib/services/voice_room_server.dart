import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/services.dart';

/// Phục vụ trang thoại của phòng nghe cho trình duyệt nhúng, chỉ trong máy này.
///
/// Trang nhận từng khung hình màn hình qua `/screen`. Cổng này lộ nội dung màn
/// hình nên chỉ trang do chính server này tạo ra mới kết nối được.
class VoiceRoomServer {
  VoiceRoomServer({required this.captureFrame});

  /// Chụp một khung hình BMP của nguồn đang chia sẻ.
  final Future<Uint8List> Function() captureFrame;

  final String _key = List.generate(
    4,
    (_) => Random.secure().nextInt(1 << 32).toRadixString(36),
  ).join();
  HttpServer? _server;
  WebSocket? _control;
  int _fps = 30;
  Map<String, Object?> _config = const {};

  /// Tin từ tab trình duyệt, dùng thay cho trình duyệt nhúng của Windows.
  void Function(String message)? onMessage;

  /// Tab đã mở (`true`) hoặc đã đóng.
  void Function(bool open)? onTab;

  bool get tabOpen => _control != null;

  /// Gọi `spyRoom.<name>(argument)` trong tab, [argument] là JSON.
  void command(String name, String argument) =>
      _control?.add('{"name":"$name","argument":$argument}');

  set fps(int value) => _fps = value.clamp(1, 60);

  /// Mở phòng và trả về địa chỉ trang.
  Future<String> open({
    required String url,
    required String token,
    required bool mic,
    required bool deafened,
    required Map<String, Object> settings,
    bool inBrowser = false,
  }) async {
    _config = {
      'url': url,
      'token': token,
      'mic': mic,
      'deafened': deafened,
      'settings': settings,
      'key': _key,
      'inBrowser': inBrowser,
      'isMobile': Platform.isIOS || Platform.isAndroid,
    };
    return 'http://localhost:${await _listen()}/room?key=$_key';
  }

  /// Địa chỉ trang thử micro, loa và camera.
  Future<String> openDeviceTest() async =>
      'http://localhost:${await _listen()}/devices?key=$_key';

  Future<int> _listen() async {
    final running = _server;
    if (running != null) return running.port;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(_handle, onError: (_) {});
    return server.port;
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    onMessage = null;
    onTab = null;
    // Báo tab trình duyệt ngắt LiveKit trước khi đóng socket điều khiển.
    try {
      _control?.add('{"name":"leave","argument":null}');
    } catch (_) {}
    unawaited(_control?.close());
    _control = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      switch (req.uri.path) {
        case '/livekit-client.js' || '/devices.js':
          final script = await rootBundle.load('assets/voice${req.uri.path}');
          req.response.headers.contentType = ContentType(
            'text',
            'javascript',
            charset: 'utf-8',
          );
          req.response.add(Uint8List.sublistView(script));
        case '/devices' when _allowed(req):
          req.response.headers.contentType = ContentType.html;
          req.response.write(
            await rootBundle.loadString('assets/voice/devices.html'),
          );
        case '/room' when _allowed(req):
          final page = await rootBundle.loadString('assets/voice/room.html');
          // "<" trong tên hoặc token không được đóng thẻ script.
          final config = jsonEncode({
            ..._config,
            'you': tr('Bạn', 'You'),
            'sharing': tr('đang chia sẻ màn hình', 'is sharing the screen'),
            'text': {
              'title': tr('Phòng thoại Spytify', 'Spytify voice room'),
              'joining': tr('Đang vào phòng...', 'Joining the room...'),
              'joined': tr(
                'Bạn đang trong phòng. Cứ để tab này mở và điều khiển trong app Spytify.',
                "You're in the room. Keep this tab open and use the controls in Spytify.",
              ),
              'left': tr(
                'Đã rời phòng. Bạn đóng tab này được rồi.',
                'You left the room. You can close this tab.',
              ),
              'failed': tr(
                'Không vào được phòng. Rời phòng trong app rồi vào lại nhé.',
                "Couldn't join the room. Leave it in the app and join again.",
              ),
              'hear': tr('Bấm để nghe mọi người', 'Click to hear everyone'),
              'pick': tr('Chọn màn hình để chia sẻ', 'Choose what to share'),
              'leave': tr('Ngắt cuộc gọi', 'End call'),
            },
          }).replaceAll('<', r'\u003c');
          req.response.headers
            ..contentType = ContentType.html
            ..set(HttpHeaders.cacheControlHeader, 'no-store');
          req.response.write(page.replaceFirst('__CONFIG__', config));
        case '/screen' when _allowed(req) && _sameOrigin(req):
          await _serveFrames(await WebSocketTransformer.upgrade(req));
          return;
        case '/control' when _allowed(req) && _sameOrigin(req):
          _attachTab(await WebSocketTransformer.upgrade(req));
          return;
        default:
          req.response.statusCode = HttpStatus.notFound;
      }
      await req.response.close();
    } catch (_) {
      // Trang đóng giữa chừng.
    }
  }

  void _attachTab(WebSocket socket) {
    // Mở tab mới thì tab cũ tự rời phòng, không có hai micro cùng lúc.
    unawaited(_control?.close());
    _control = socket;
    socket.pingInterval = const Duration(seconds: 20);
    onTab?.call(true);
    socket.listen(
      (message) {
        if (_control == socket && message is String) onMessage?.call(message);
      },
      onDone: () {
        if (_control != socket) return;
        _control = null;
        onTab?.call(false);
      },
      onError: (_) {},
    );
  }

  bool _allowed(HttpRequest req) => req.uri.queryParameters['key'] == _key;

  bool _sameOrigin(HttpRequest req) =>
      req.headers.value('origin') == 'http://localhost:${_server?.port}';

  /// Trang xin từng khung hình, nên máy chậm thì tự giảm tốc độ thay vì dồn ứ.
  Future<void> _serveFrames(WebSocket socket) async {
    final clock = Stopwatch()..start();
    var due = Duration.zero;
    await for (final _ in socket) {
      final wait = due - clock.elapsed;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      due = clock.elapsed + Duration(microseconds: 1000000 ~/ _fps);
      try {
        socket.add(await captureFrame());
      } catch (e) {
        socket.add(e.toString().replaceFirst('Exception: ', ''));
        await socket.close();
        return;
      }
    }
  }
}
