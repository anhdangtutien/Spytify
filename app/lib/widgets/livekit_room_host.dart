import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/voice_room_server.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/voice_room.dart';
import 'package:spytify_ferrum/widgets/native_livekit_host.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:webview_windows/webview_windows.dart';

/// Trang thoại đang mở. Phòng nghe lấy nó để hiện camera và màn hình; những lúc
/// khác [LiveKitRoomHost] giữ nó chạy ngầm để vẫn nghe được tiếng.
final ValueNotifier<WebviewController?> _roomView = ValueNotifier(null);
final ValueNotifier<int> _stageCount = ValueNotifier(0);

/// Trình phát của bot trong tab phòng thoại vừa tải xong hoặc hết bài.
final ValueNotifier<({String type, DateTime at})?> radioTabEvents =
    ValueNotifier(null);

/// Micro và camera chỉ cấp cho trang thoại chạy trong chính app này.
WebviewPermissionDecision allowVoiceDevices(
  String url,
  WebviewPermissionKind kind,
  bool _,
) {
  final host = Uri.tryParse(url)?.host;
  final local = host == 'localhost' || host == '127.0.0.1';
  final device =
      kind == WebviewPermissionKind.microphone ||
      kind == WebviewPermissionKind.camera;
  return local && device
      ? WebviewPermissionDecision.allow
      : WebviewPermissionDecision.deny;
}

/// Nối phòng thoại và giữ kết nối khi người dùng chuyển sang trang khác.
class LiveKitRoomHost extends StatefulWidget {
  const LiveKitRoomHost({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<LiveKitRoomHost> createState() => _LiveKitRoomHostState();
}

class _LiveKitRoomHostState extends State<LiveKitRoomHost> {
  late final VoiceRoomServer _server = VoiceRoomServer(
    captureFrame: () => rust.captureScreenFrame(
      maxWidth: c.screenShareResolution == '720p' ? 1280 : 1920,
      sourceId: c.screenShareSourceId,
    ),
  );
  WebviewController? _webview;
  StreamSubscription<dynamic>? _messages;
  String? _token;

  /// Phòng mà tab trình duyệt đang mở.
  String? _pageToken;

  final bool _inBrowser = voiceRunsInBrowser;

  /// Giá trị đã gửi cho trang, để chỉ gửi lại khi đổi.
  final Map<String, String> _sent = {};

  FerrumController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    if (voiceRunsNative) return;
    c.addListener(_sync);
    c.voiceRoom.addListener(_sync);
    if (kIsWeb || !c.rustReady) return;
    if (Platform.isWindows || _inBrowser) c.sendToRoom = _sendToRoom;
    if (Platform.isWindows) {
      unawaited(_open());
    } else if (_inBrowser) {
      _server
        ..onMessage = _onMessage
        ..onTab = _onTab;
      scheduleMicrotask(() {
        if (!mounted) return;
        voiceTab.value = VoiceTab(open: false, show: _showTab, send: _send);
        _sync();
      });
    } else {
      scheduleMicrotask(
        () => c.voiceRoomFailed(
          tr(
            'Phòng thoại chưa có trên điện thoại.',
            "Voice rooms aren't available on phones yet.",
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    if (voiceRunsNative) {
      super.dispose();
      return;
    }
    c.removeListener(_sync);
    c.voiceRoom.removeListener(_sync);
    if (c.sendToRoom == _sendToRoom) c.sendToRoom = null;
    unawaited(_messages?.cancel());
    final view = _webview;
    _webview = null;
    if (view != null) {
      // Đang trong lúc gỡ cây widget nên chưa được báo cho phòng nghe ngay.
      scheduleMicrotask(() {
        if (_roomView.value == view) _roomView.value = null;
        unawaited(view.dispose());
      });
    }
    if (_inBrowser) scheduleMicrotask(() => voiceTab.value = null);
    unawaited(_server.close());
    super.dispose();
  }

  Future<void> _open() async {
    final view = WebviewController();
    try {
      await view.initialize();
      await view.setBackgroundColor(Colors.black);
      await view.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
    } catch (_) {
      c.voiceRoomFailed(
        tr(
          'Máy chưa có WebView2 nên chưa vào được phòng thoại.',
          "WebView2 is not installed, so voice rooms can't open.",
        ),
      );
      return;
    }
    if (!mounted) {
      await view.dispose();
      return;
    }
    _messages = view.webMessage.listen(_onMessage);
    setState(() => _webview = view);
    _roomView.value = view;
    _sync();
  }

  void _onTab(bool open) {
    if (!mounted) return;
    // Tab vừa mở hoặc vừa tải lại chưa biết các nút đang ở trạng thái nào.
    _sent.clear();
    if (!open) {
      c.voiceRoom.value = const VoiceRoomState();
      if (c.screenSharing) c.setScreenSharing(false);
    }
    voiceTab.value = VoiceTab(open: open, show: _showTab, send: _send);
  }

  void _showTab() {
    final url = c.livekitServerUrl;
    final token = c.livekitRoomToken;
    if (url != null && token != null) unawaited(_load(url, token));
  }

  void _onMessage(dynamic raw) {
    final data = raw is String ? jsonDecode(raw) : raw;
    if (data is! Map) return;
    switch (data['type']) {
      case 'state':
        c.voiceRoom.value = VoiceRoomState.fromJson(
          Map<String, dynamic>.from(data),
        );
        c.onVoiceRoomStateChanged();
      case 'error':
        c.voiceDeviceFailed('${data['kind']}', '${data['message']}');
      case 'shareEnded':
        if (c.screenSharing) c.setScreenSharing(false);
      case 'radioReady' || 'radioEnded':
        radioTabEvents.value = (type: '${data['type']}', at: DateTime.now());
      case 'joined':
        c.roomBotConnected();
      case 'reconnecting':
        c.onVoiceRoomReconnecting();
      case 'disconnected':
        c.onVoiceRoomDisconnected();
      case 'room':
        c.handleRoomMessage('${data['from']}', data['message']);
    }
  }

  void _sync() {
    final url = c.livekitServerUrl;
    final token = c.livekitRoomToken;
    if ((_webview == null && !_inBrowser) ||
        url == null ||
        token == null ||
        !c.inVoiceCall) {
      return;
    }
    if (_token != token) {
      _token = token;
      _sent.clear();
      unawaited(_load(url, token));
      return;
    }
    // Trang chỉ nhận lệnh sau khi đã vào phòng.
    if (!c.voiceRoom.value.connected) return;
    _server.fps = c.screenShareFps;
    _send('setSettings', jsonEncode(c.voiceSettings.toJson()));
    _send('setMic', '${!c.micMuted}');
    _send('setDeafened', '${c.voiceDeafened}');
    _send('setCamera', '${c.cameraEnabled}');
    _send(
      'setShare',
      c.screenSharing
          ? jsonEncode({
              'fps': c.screenShareFps,
              'height': c.screenShareResolution == '720p' ? 720 : 1080,
            })
          : 'null',
    );
    _send(
      'setPeers',
      jsonEncode({
        for (final id in {...c.peerVoiceVolumes.keys, ...c.mutedPeerIds})
          id: {'volume': c.peerVoiceVolumeFor(id), 'muted': c.isPeerMuted(id)},
      }),
    );
  }

  Future<void> _load(String url, String token) async {
    c.voiceRoom.value = const VoiceRoomState();
    final settings = c.voiceSettings.toJson();
    _sent
      ..['setSettings'] = jsonEncode(settings)
      ..['setMic'] = '${!c.micMuted}'
      ..['setDeafened'] = '${c.voiceDeafened}'
      ..['setCamera'] = 'false'
      ..['setShare'] = 'null'
      ..['setPeers'] = '{}';
    final page = await _server.open(
      url: url,
      token: token,
      mic: !c.micMuted,
      deafened: c.voiceDeafened,
      settings: settings,
      inBrowser: _inBrowser,
    );
    if (!mounted || _token != token) return;
    if (!_inBrowser) {
      await _webview?.loadUrl(page);
    } else if (_server.tabOpen && _pageToken != token) {
      _server.command('open', jsonEncode(page));
    } else {
      await Win32Bridge.openExternalUrl(page);
    }
    _pageToken = token;
  }

  void _send(String name, String argument) {
    if (_sent[name] == argument) return;
    _sent[name] = argument;
    _run(name, argument);
  }

  void _sendToRoom(Map<String, dynamic> message, {String? to}) {
    // Lúc trang chưa vào phòng thì thôi: vào xong nó báo 'joined'.
    if (!c.voiceRoom.value.connected) return;
    _run('tell', jsonEncode({'message': message, 'to': to}));
  }

  void _run(String name, String argument) {
    if (_inBrowser) {
      _server.command(name, argument);
      return;
    }
    unawaited(_webview?.executeScript('spyRoom.$name($argument); null'));
  }

  @override
  Widget build(BuildContext context) {
    if (voiceRunsNative) {
      return NativeLiveKitRoomHost(controller: widget.controller);
    }
    final view = _webview;
    if (view == null) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      bottom: 0,
      width: 1,
      height: 1,
      child: IgnorePointer(
        child: ValueListenableBuilder(
          valueListenable: _stageCount,
          builder: (_, stages, _) => stages > 0
              ? const SizedBox.shrink()
              : Opacity(
                  opacity: 0,
                  child: Webview(view, permissionRequested: allowVoiceDevices),
                ),
        ),
      ),
    );
  }
}

/// Tab trình duyệt đang chạy phòng thoại. `null` khi app có trình duyệt nhúng.
class VoiceTab {
  const VoiceTab({required this.open, required this.show, required this.send});

  final bool open;

  /// Mở tab, hoặc mở lại khi lỡ đóng.
  final VoidCallback show;

  /// Gọi một hàm của `spyRoom` trong trang, bỏ qua lần gọi giống lần trước.
  final void Function(String name, String argument) send;
}

final ValueNotifier<VoiceTab?> voiceTab = ValueNotifier(null);

/// iOS và Android chạy LiveKit native WebRTC trực tiếp trong app (không cần trình duyệt).
final bool voiceRunsNative = !kIsWeb && (Platform.isIOS || Platform.isAndroid);

/// macOS và Linux mở phòng thoại trong một tab của trình duyệt mặc định nối về
/// máy chủ cục bộ của app.
final bool voiceRunsInBrowser =
    !kIsWeb && (Platform.isMacOS || Platform.isLinux);

/// Thay cho khung hình khi phòng chạy trong tab trình duyệt.
class _VoiceTabCard extends StatelessWidget {
  const _VoiceTabCard();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: voiceTab,
    builder: (_, tab, _) => tab == null
        ? const SizedBox.expand()
        : Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tab.open
                        ? tr(
                            'Tiếng và hình của phòng ở trong trình duyệt. Cứ để tab đó mở.',
                            'Voice and video for this room are in your browser. Keep that tab open.',
                          )
                        : tr(
                            'Phòng thoại mở trong trình duyệt. Cho phép dùng micro khi trình duyệt hỏi.',
                            'The voice room opens in your browser. Allow the microphone when it asks.',
                          ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: tab.show,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(0, 48),
                    ),
                    child: Text(
                      tab.open
                          ? tr('Mở lại tab', 'Open the tab again')
                          : tr('Mở tab phòng thoại', 'Open the voice tab'),
                    ),
                  ),
                ],
              ),
            ),
          ),
  );
}

/// Camera và màn hình của mọi người trong phòng.
class VoiceRoomStage extends StatefulWidget {
  const VoiceRoomStage({super.key});

  @override
  State<VoiceRoomStage> createState() => _VoiceRoomStageState();
}

class _VoiceRoomStageState extends State<VoiceRoomStage> {
  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() => _stageCount.value++);
  }

  @override
  void dispose() {
    scheduleMicrotask(() => _stageCount.value--);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: ColoredBox(
        color: Colors.black,
        child: voiceRunsNative
            ? const NativeVoiceVideoGrid()
            : ValueListenableBuilder(
                valueListenable: _roomView,
                builder: (_, view, _) => view == null
                    ? const _VoiceTabCard()
                    : Webview(view, permissionRequested: allowVoiceDevices),
              ),
      ),
    );
  }
}
