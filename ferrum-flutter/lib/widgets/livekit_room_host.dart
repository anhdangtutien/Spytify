import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:webview_windows/webview_windows.dart';

/// Off-stage WebView2 LiveKit WebRTC audio/video bridge for SpyJam voice rooms.
class LiveKitRoomHost extends StatefulWidget {
  const LiveKitRoomHost({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<LiveKitRoomHost> createState() => _LiveKitRoomHostState();
}

class _LiveKitRoomHostState extends State<LiveKitRoomHost> {
  WebviewController? _webview;
  StreamSubscription<dynamic>? _webMsgSub;
  bool _ready = false;
  bool _initializing = false;
  String? _activeToken;
  bool? _lastMicMuted;
  bool? _lastDeafened;
  bool? _lastCameraEnabled;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (!kIsWeb && Platform.isWindows && widget.controller.rustReady) {
      unawaited(_initWebview());
    }
  }

  @override
  void didUpdateWidget(covariant LiveKitRoomHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _onControllerChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _webMsgSub?.cancel();
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  Future<void> _initWebview() async {
    if (_initializing || _ready || !mounted) return;
    _initializing = true;
    try {
      final wv = WebviewController();
      await wv.initialize();
      await wv.setBackgroundColor(Colors.transparent);
      if (!mounted) {
        await wv.dispose();
        return;
      }
      _webMsgSub = wv.webMessage.listen((msg) {
        try {
          Map<String, dynamic>? data;
          if (msg is String) {
            final decoded = jsonDecode(msg);
            if (decoded is Map) data = Map<String, dynamic>.from(decoded);
          } else if (msg is Map) {
            data = Map<String, dynamic>.from(msg);
          }
          if (data?['type'] == 'lkVideoCount') {
            final count = (data?['count'] as num?)?.toInt() ?? 0;
            widget.controller.setRemoteLivekitVideoActive(count > 0);
          }
        } catch (_) {}
      });
      setState(() {
        _webview = wv;
        _ready = true;
      });
      await _syncRoom();
    } catch (_) {
    } finally {
      _initializing = false;
    }
  }

  void _onControllerChanged() {
    if (!_ready || _webview == null) return;
    unawaited(_syncRoom());
  }

  Future<void> _syncRoom() async {
    final c = widget.controller;
    final wv = _webview;
    if (!_ready || wv == null) return;

    final serverUrl = c.livekitServerUrl;
    final token = c.livekitRoomToken;
    if (!c.inVoiceCall ||
        serverUrl == null ||
        serverUrl.isEmpty ||
        token == null ||
        token.isEmpty) {
      return;
    }

    if (_activeToken != token) {
      _activeToken = token;
      _lastMicMuted = c.micMuted;
      _lastDeafened = c.radioBotMuted;
      _lastCameraEnabled = c.cameraEnabled;
      try {
        final url = await YoutubeEmbedServer.instance.livekitRoomUrl(
          serverUrl: serverUrl,
          token: token,
          muted: c.micMuted,
        );
        if (!mounted || _activeToken != token) return;
        await wv.loadUrl(url);
      } catch (_) {}
      return;
    }

    if (_lastMicMuted != c.micMuted) {
      _lastMicMuted = c.micMuted;
      try {
        await wv.executeScript(
          'window.__ferrumLkSetMic && window.__ferrumLkSetMic(${c.micMuted ? 'true' : 'false'});',
        );
      } catch (_) {}
    }

    if (_lastDeafened != c.radioBotMuted) {
      _lastDeafened = c.radioBotMuted;
      try {
        await wv.executeScript(
          'window.__ferrumLkSetDeafen && window.__ferrumLkSetDeafen(${c.radioBotMuted ? 'true' : 'false'});',
        );
      } catch (_) {}
    }

    if (_lastCameraEnabled != c.cameraEnabled) {
      _lastCameraEnabled = c.cameraEnabled;
      try {
        await wv.executeScript(
          'window.__ferrumLkSetCamera && window.__ferrumLkSetCamera(${c.cameraEnabled ? 'true' : 'false'});',
        );
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final wv = _webview;
    if (!_ready || wv == null) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      bottom: 0,
      width: 1,
      height: 1,
      child: IgnorePointer(
        child: Opacity(opacity: 0.0, child: Webview(wv)),
      ),
    );
  }
}
