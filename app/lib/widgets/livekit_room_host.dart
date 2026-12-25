import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:spytify_ferrum/services/voice_room_server.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/voice_room.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:webview_windows/webview_windows.dart';

/// Trang thoại đang mở. Phòng nghe lấy nó để hiện camera và màn hình; những lúc
/// khác [LiveKitRoomHost] giữ nó chạy ngầm để vẫn nghe được tiếng.
final ValueNotifier<WebviewController?> _roomView = ValueNotifier(null);
final ValueNotifier<int> _stageCount = ValueNotifier(0);

/// Micro và camera chỉ cấp cho trang thoại chạy trong chính app này.
WebviewPermissionDecision allowVoiceDevices(
  String url,
  WebviewPermissionKind kind,
  bool _,
) {
  final local = Uri.tryParse(url)?.host == 'localhost';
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

  /// Giá trị đã gửi cho trang, để chỉ gửi lại khi đổi.
  final Map<String, String> _sent = {};

  FerrumController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_sync);
    c.voiceRoom.addListener(_sync);
    if (kIsWeb || !c.rustReady) return;
    if (Platform.isWindows) {
      unawaited(_open());
    } else if (Platform.isMacOS || Platform.isLinux) {
      scheduleMicrotask(
        () => c.voiceRoomFailed(
          tr(
            'Phòng thoại hiện chỉ có trên bản Windows.',
            'Voice rooms are only available on Windows for now.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    c.removeListener(_sync);
    c.voiceRoom.removeListener(_sync);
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

  void _onMessage(dynamic raw) {
    final data = raw is String ? jsonDecode(raw) : raw;
    if (data is! Map) return;
    switch (data['type']) {
      case 'state':
        c.voiceRoom.value = VoiceRoomState.fromJson(
          Map<String, dynamic>.from(data),
        );
      case 'error':
        c.voiceDeviceFailed('${data['kind']}', '${data['message']}');
    }
  }

  void _sync() {
    final view = _webview;
    final url = c.livekitServerUrl;
    final token = c.livekitRoomToken;
    if (view == null || url == null || token == null || !c.inVoiceCall) return;
    if (_token != token) {
      _token = token;
      _sent.clear();
      unawaited(_load(view, url, token));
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

  Future<void> _load(WebviewController view, String url, String token) async {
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
    );
    if (!mounted || _token != token) return;
    await view.loadUrl(page);
  }

  void _send(String name, String argument) {
    if (_sent[name] == argument) return;
    _sent[name] = argument;
    unawaited(_webview?.executeScript('spyRoom.$name($argument); null'));
  }

  @override
  Widget build(BuildContext context) {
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
        child: ValueListenableBuilder(
          valueListenable: _roomView,
          builder: (_, view, _) => view == null
              ? const SizedBox.expand()
              : Webview(view, permissionRequested: allowVoiceDevices),
        ),
      ),
    );
  }
}
