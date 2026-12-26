import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/livekit_room_host.dart';
import 'package:webview_windows/webview_windows.dart';

/// Off-stage WebView audio host for SpyJam Radio 24/24 DJ Bots.
///
/// Runs independently of the Rust tracktable audio engine so users can listen
/// to a Radio 24/24 room while also playing their own music on the tracktable,
/// mirroring Discord's voice channel experience.
class RadioBotAudioHost extends StatefulWidget {
  const RadioBotAudioHost({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<RadioBotAudioHost> createState() => _RadioBotAudioHostState();
}

class _RadioBotAudioHostState extends State<RadioBotAudioHost> {
  WebviewController? _webview;
  StreamSubscription<LoadingState>? _loadingSub;
  StreamSubscription<dynamic>? _webMsgSub;
  Timer? _audioRetryTimer;
  bool _webviewReady = false;
  bool _initializing = false;
  String? _activeVideoId;
  String? _tabUrl;
  String? _tabAudio;
  int? _lastVolPct;
  bool? _lastMuted;

  /// Máy phát trễ dần so với phòng khi mạng chậm, nên chỉnh lại định kỳ.
  late final Timer _syncTimer = Timer.periodic(
    const Duration(seconds: 10),
    (_) => _syncPosition(),
  );
  bool _loaded = false;
  DateTime? _endedStart;
  (DateTime?, bool)? _lastSync;

  @override
  void initState() {
    super.initState();
    _syncTimer;
    widget.controller.addListener(_onControllerChanged);
    if (!kIsWeb && Platform.isWindows) {
      unawaited(_initWebview());
    } else if (voiceRunsInBrowser) {
      voiceTab.addListener(_syncTab);
      widget.controller.voiceRoom.addListener(_syncTab);
      radioTabEvents.addListener(_onTabEvent);
      _syncTab();
    }
  }

  void _onTabEvent() {
    if (radioTabEvents.value?.type == 'radioReady') _onLoaded();
    if (radioTabEvents.value?.type == 'radioEnded') _onEnded();
  }

  /// macOS và Linux phát radio trong tab phòng thoại.
  Future<void> _syncTab() async {
    final c = widget.controller;
    final tab = voiceTab.value;
    if (tab == null || !tab.open || !c.voiceRoom.value.connected) {
      _activeVideoId = null;
      _tabUrl = null;
      _tabAudio = null;
      return;
    }
    final raw = c.activeRadioStreamUrl;
    final vid = raw == null ? null : YoutubeVideoResolver.extractVideoId(raw);
    if (vid != _activeVideoId) {
      _activeVideoId = vid;
      _loaded = false;
      final url = vid == null ? null : await _embedUrl(vid);
      if (!mounted || _activeVideoId != vid) return;
      _tabUrl = url;
      _tabAudio = null;
    }
    final audio = _tabUrl == null
        ? 'null'
        : jsonEncode({
            'url': _tabUrl,
            'volume': (c.radioBotVolume.clamp(0.0, 1.0) * 100).round(),
            'muted': c.radioBotMuted,
          });
    if (audio != _tabAudio) {
      _tabAudio = audio;
      tab.send('setRadio', audio);
    }
    _syncIfChanged();
  }

  void _onLoaded() {
    _loaded = true;
    widget.controller.radioBotLoaded();
    _syncPosition();
  }

  void _onEnded() {
    // Bài đã hết thì không tua nữa, kẻo báo hết bài lần nữa.
    _endedStart = widget.controller.activeRadioStartedAt;
    widget.controller.radioBotEnded();
  }

  void _syncIfChanged() {
    final c = widget.controller;
    if (!_loaded || !c.isRoomBotActive) return;
    // Cùng một video được gọi lại thì trang không tải lại.
    if (c.activeRadioStartedAt == null && !c.radioBotPaused) c.radioBotLoaded();
    if (_lastSync != (c.activeRadioStartedAt, c.radioBotPaused)) {
      _syncPosition();
    }
  }

  /// Đưa trình phát về đúng chỗ cả phòng đang nghe.
  void _syncPosition() {
    final c = widget.controller;
    if (!_loaded || !c.isRoomBotActive) return;
    final started = c.activeRadioStartedAt;
    if (started != null && started == _endedStart) return;
    _lastSync = (started, c.radioBotPaused);
    final playing = c.radioBotPlaying;
    // Trang bỏ qua vị trí 0, nên đầu bài là 10 mili giây.
    final position = math.max(0.01, c.radioBotPosition.inMilliseconds / 1000);
    if (voiceRunsInBrowser) {
      voiceTab.value?.send(
        'syncRadio',
        // Có giờ gửi để tab vừa tải lại vẫn nhận, dù vị trí không đổi.
        jsonEncode({
          'playing': playing,
          'position': position,
          'at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      return;
    }
    unawaited(
      _webview
          ?.executeScript(
            'window.__ferrumSync?.($playing, $position, true); null',
          )
          .catchError((_) {}),
    );
  }

  Future<String> _embedUrl(String vid) {
    final c = widget.controller;
    final startSec = c.activeRadioIsStation
        ? 0
        : c.radioBotPosition.inSeconds.clamp(0, 86400);
    return YoutubeEmbedServer.instance.embedUrl(
      videoId: vid,
      startSec: startSec,
      muted: false,
      showControls: false,
    );
  }

  @override
  void didUpdateWidget(covariant RadioBotAudioHost oldWidget) {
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
    if (voiceRunsInBrowser) {
      voiceTab.removeListener(_syncTab);
      widget.controller.voiceRoom.removeListener(_syncTab);
      if (voiceTab.value?.open ?? false) {
        voiceTab.value!.send('setRadio', 'null');
      }
    }
    _syncTimer.cancel();
    radioTabEvents.removeListener(_onTabEvent);
    _audioRetryTimer?.cancel();
    _loadingSub?.cancel();
    _webMsgSub?.cancel();
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  Future<void> _initWebview() async {
    if (_initializing || _webviewReady || !mounted) return;
    _initializing = true;
    try {
      final wv = WebviewController();
      await wv.initialize();
      await wv.setBackgroundColor(Colors.transparent);
      if (!mounted) {
        await wv.dispose();
        return;
      }
      _loadingSub = wv.loadingState.listen((state) {
        if (state == LoadingState.navigationCompleted) {
          unawaited(_applyAudio(force: true));
          _audioRetryTimer?.cancel();
          _audioRetryTimer = Timer(const Duration(milliseconds: 1500), () {
            if (mounted) unawaited(_applyAudio(force: true));
          });
        }
      });
      _webMsgSub = wv.webMessage.listen((msg) {
        try {
          Map<String, dynamic>? data;
          if (msg is String) {
            final decoded = jsonDecode(msg);
            if (decoded is Map) data = Map<String, dynamic>.from(decoded);
          } else if (msg is Map) {
            data = Map<String, dynamic>.from(msg);
          }
          if (data?['type'] == 'ready') _onLoaded();
          if (data?['type'] == 'ended') _onEnded();
        } catch (_) {}
      });
      setState(() {
        _webview = wv;
        _webviewReady = true;
      });
      await _syncStream();
    } catch (_) {
      // Keep host silent if WebView2 runtime is unavailable in headless/test env.
    } finally {
      _initializing = false;
    }
  }

  void _onControllerChanged() {
    if (voiceRunsInBrowser) {
      unawaited(_syncTab());
      return;
    }
    if (!_webviewReady || _webview == null) return;
    unawaited(_syncStream());
    unawaited(_applyAudio());
  }

  Future<void> _syncStream() async {
    final wv = _webview;
    if (wv == null || !_webviewReady || !mounted) return;
    final rawUrl = widget.controller.activeRadioStreamUrl;
    final vid = rawUrl == null
        ? null
        : YoutubeVideoResolver.extractVideoId(rawUrl);
    if (vid == _activeVideoId) {
      _syncIfChanged();
      return;
    }
    _activeVideoId = vid;
    _loaded = false;

    if (vid == null || vid.isEmpty) {
      try {
        await wv.loadStringContent(
          '<html><body style="margin:0;background:transparent"></body></html>',
        );
      } catch (_) {}
      return;
    }

    try {
      final url = await _embedUrl(vid);
      if (!mounted || _activeVideoId != vid) return;
      await wv.loadUrl(url);
      _lastVolPct = null;
      _lastMuted = null;
      unawaited(_applyAudio(force: true));
    } catch (_) {}
  }

  Future<void> _applyAudio({bool force = false}) async {
    final wv = _webview;
    if (wv == null || !_webviewReady || !mounted) return;
    final c = widget.controller;
    final volPct = (c.radioBotVolume.clamp(0.0, 1.0) * 100).round();
    final muted = c.radioBotMuted;
    if (!force && _lastVolPct == volPct && _lastMuted == muted) return;
    _lastVolPct = volPct;
    _lastMuted = muted;
    try {
      await wv.executeScript(
        'if (typeof window.__ferrumSetAudio === "function") { window.__ferrumSetAudio($volPct, $muted); }',
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final wv = _webview;
    return IgnorePointer(
      child: Opacity(
        opacity: 0.0,
        child: SizedBox(
          width: 1,
          height: 1,
          child: (_webviewReady && wv != null)
              ? Webview(wv)
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}
