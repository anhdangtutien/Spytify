import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/platform/external_video.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/karaoke_controls.dart';
import 'package:spytify_ferrum/widgets/karaoke_lyrics.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/window_controls.dart';
import 'package:webview_windows/webview_windows.dart';

/// Karaoke phủ kín cửa sổ: lời thật lớn, bìa hạt pixel hoặc video bên phải.
///
/// Màn này trong suốt để sóng nền của app hiện phía sau.
class KaraokeOverlay extends StatefulWidget {
  const KaraokeOverlay({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<KaraokeOverlay> createState() => _KaraokeOverlayState();
}

class _KaraokeOverlayState extends State<KaraokeOverlay> {
  double _offsetSec = 0.0;
  bool _videoOn = false;

  /// Chỉ mở trình duyệt nhúng khi đang bật video, vì nó tốn nhiều RAM.
  WebviewController? _webview;
  bool _webviewReady = false;
  bool _webviewFailed = false;
  bool _loadingIframe = false;
  bool _embedFailed = false;
  String? _activeMediaKey;
  Timer? _syncTimer;
  StreamSubscription<dynamic>? _webMsgSub;
  DateTime _lastSeekSync = DateTime.fromMillisecondsSinceEpoch(0);
  Offset? _doubleTapPos;
  String? _seekBadge;
  Timer? _seekBadgeTimer;
  late String _trackId = widget.controller.snapshot.trackId;

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  bool get _hasVideo =>
      _currentYouTubeVideoId() != null ||
      (_supportsWebview && widget.controller.currentLocalVideoPath() != null);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _seekBadgeTimer?.cancel();
    _stopWebview();
    super.dispose();
  }

  void _toggleVideo() {
    if (!_supportsWebview) {
      final vid = _currentYouTubeVideoId();
      if (vid == null) return;
      final c = widget.controller;
      unawaited(
        openVideoInBrowser(c, vid, startSec: c.snapshot.positionSec.floor()),
      );
      return;
    }
    setState(() {
      _videoOn = !_videoOn;
      _webviewFailed = false;
    });
    _syncWebview();
  }

  /// Mở, đổi video hoặc đóng trình duyệt nhúng cho khớp với bài đang phát.
  void _syncWebview() {
    if (!_videoOn || !_hasVideo) {
      _stopWebview();
    } else if (_webview == null) {
      if (_supportsWebview && !_webviewFailed) unawaited(_startWebview());
    } else if (_webviewReady) {
      unawaited(_maybeLoadActiveMedia());
    }
  }

  void _stopWebview() {
    _syncTimer?.cancel();
    _webMsgSub?.cancel();
    final wv = _webview;
    // Chưa mở xong thì _startWebview tự đóng khi thấy mình bị thay.
    if (wv != null && _webviewReady) unawaited(wv.dispose());
    _webview = null;
    _webviewReady = false;
    _loadingIframe = false;
    _embedFailed = false;
    _activeMediaKey = null;
  }

  Future<void> _startWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(Colors.black);
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
    } catch (_) {
      if (mounted && _webview == wv) {
        setState(() {
          _webview = null;
          _webviewFailed = true;
        });
      }
      return;
    }
    if (!mounted || _webview != wv) {
      await wv.dispose();
      return;
    }
    _webMsgSub = wv.webMessage.listen((msg) {
      YoutubeEmbedServer.dispatchWebMessage(
        msg,
        onSeekDelta: widget.controller.seekRelative,
        onTogglePause: () {
          if (widget.controller.snapshot.hasTrack) {
            widget.controller.togglePause();
          }
        },
        onCloseOverlay: widget.controller.closeKaraokeOverlay,
        onReady: () => _setEmbedState(failed: false),
        onError: (_) => _setEmbedState(failed: true),
      );
    });
    _syncTimer = Timer.periodic(
      const Duration(milliseconds: 600),
      (_) => _syncIframePlayback(),
    );
    setState(() => _webviewReady = true);
    await _maybeLoadActiveMedia();
  }

  void _setEmbedState({required bool failed}) {
    if (!mounted) return;
    setState(() {
      _loadingIframe = false;
      _embedFailed = failed;
    });
  }

  void _seekByDoubleTap(double width) {
    final c = widget.controller;
    if (!c.snapshot.hasTrack) return;
    final dx = _doubleTapPos?.dx ?? (width / 2);
    final delta = dx < width / 2 ? -5 : 5;
    c.seekRelative(delta);
    _seekBadgeTimer?.cancel();
    setState(() => _seekBadge = delta < 0 ? '-5s' : '+5s');
    _seekBadgeTimer = Timer(const Duration(milliseconds: 550), () {
      if (mounted) setState(() => _seekBadge = null);
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final id = widget.controller.snapshot.trackId;
    if (id != _trackId) {
      _trackId = id;
      _offsetSec = 0;
    }
    if (_videoOn) _syncWebview();
  }

  String? _currentYouTubeVideoId() {
    final c = widget.controller;
    final s = c.snapshot;
    if (!s.hasTrack || s.source.toLowerCase() != 'youtube') return null;

    final fromTrackId = YoutubeVideoResolver.extractVideoId(s.trackId);
    if (fromTrackId != null) return fromTrackId;

    for (final t in c.queue) {
      if (t.id == s.trackId) {
        final fromPath = YoutubeVideoResolver.extractVideoId(t.pathOrUrl);
        if (fromPath != null) return fromPath;
      }
    }

    final cover = s.coverArt;
    if (cover != null && cover.isNotEmpty) {
      final fromCover = YoutubeVideoResolver.extractVideoId(cover);
      if (fromCover != null) return fromCover;
    }
    return null;
  }

  Future<void> _maybeLoadActiveMedia() async {
    final vid = _currentYouTubeVideoId();
    final localVideo = vid == null
        ? widget.controller.currentLocalVideoPath()
        : null;
    final nextKey = vid != null
        ? 'yt:$vid'
        : (localVideo != null ? 'local:$localVideo' : null);
    if (nextKey == _activeMediaKey) return;

    _activeMediaKey = nextKey;
    final wv = _webview;
    if (wv == null || !_webviewReady) return;

    if (nextKey == null) return;

    if (mounted) {
      setState(() {
        _loadingIframe = true;
        _embedFailed = false;
      });
    }

    final startSec = widget.controller.snapshot.positionSec.floor().clamp(
      0,
      86400,
    );
    try {
      final url = localVideo != null
          ? await YoutubeEmbedServer.instance.localVideoEmbedUrl(
              filePath: localVideo,
              startSec: startSec,
            )
          : await YoutubeEmbedServer.instance.embedUrl(
              videoId: vid!,
              startSec: startSec,
            );
      if (!mounted || _activeMediaKey != nextKey) return;
      await wv.loadUrl(url);
      if (!mounted || _activeMediaKey != nextKey) return;
      setState(() => _loadingIframe = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingIframe = false);
    }
  }

  Future<void> _syncIframePlayback() async {
    final wv = _webview;
    if (wv == null || !_webviewReady || _activeMediaKey == null || !mounted) {
      return;
    }
    final snap = widget.controller.snapshot;
    if (snap.isLoading) return;
    final targetPos = snap.positionSec;
    final shouldPlay = snap.isPlaying;
    final now = DateTime.now();
    final allowSeek = now.difference(_lastSeekSync).inMilliseconds >= 2200;

    final js =
        'window.__ferrumSync && window.__ferrumSync(${shouldPlay ? 'true' : 'false'}, ${targetPos.toStringAsFixed(2)}, ${allowSeek ? 'true' : 'false'}, ${snap.speed.toStringAsFixed(2)});';
    if (allowSeek) _lastSeekSync = now;
    try {
      await wv.executeScript(js);
    } catch (_) {}
  }

  Widget _buildMedia({required bool video, required double width}) {
    final c = widget.controller;
    final p = c.palette;
    final s = c.snapshot;
    final wv = _webview;
    final assetPath = refArtFor(s.title) ?? refArtFor(s.artist);
    final playing =
        _webviewReady && _activeMediaKey != null && !_embedFailed && wv != null;
    if (video && playing) {
      return _videoFrame(width, [Webview(wv), if (_loadingIframe) _loading()]);
    }
    final cover = video
        ? _videoFrame(width, [
            SpyArt(palette: p, url: s.coverArt, label: s.title, radius: 0),
            if (_loadingIframe || (wv != null && !_embedFailed)) _loading(),
          ])
        : SpyGrainCover(
            controller: c,
            url: s.coverArt,
            assetPath: assetPath,
            size: width,
          );
    final badge = _seekBadge;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: s.hasTrack ? c.togglePause : null,
      onDoubleTapDown: (d) => _doubleTapPos = d.localPosition,
      onDoubleTap: () => _seekByDoubleTap(width),
      child: Stack(
        alignment: badge == '-5s'
            ? Alignment.centerLeft
            : Alignment.centerRight,
        children: [
          cover,
          if (badge != null)
            Container(
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: ShapeDecoration(
                color: p.textPrimary,
                shape: const StadiumBorder(),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.canvas,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _videoFrame(double width, List<Widget> children) => Container(
    width: width,
    height: width * 9 / 16,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.black,
      borderRadius: BorderRadius.circular(28),
    ),
    child: Stack(fit: StackFit.expand, children: children),
  );

  Widget _loading() => const Center(
    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
  );

  Widget _buildHeader() {
    final c = widget.controller;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: Win32Bridge.drawsWindowFrame
          ? (_) => Win32Bridge.dragWindow()
          : null,
      onDoubleTap: Win32Bridge.drawsWindowFrame ? toggleWindowMaximized : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        child: Row(
          children: [
            KaraokeBackButton(
              controller: c,
              tooltip: tr('Đóng karaoke', 'Close karaoke'),
              onTap: c.closeKaraokeOverlay,
            ),
            const SizedBox(width: 14),
            Expanded(child: KaraokeTitle(controller: c)),
            if (Win32Bridge.drawsWindowFrame) const SizedBox(width: 14),
            if (Win32Bridge.drawsWindowFrame)
              SpyGlass(
                palette: c.palette,
                blurEnabled: !c.profile.lowPowerEffects,
                radius: ShellMetrics.topBarHeight / 2,
                rim: 6,
                child: Material(
                  type: MaterialType.transparency,
                  child: SpyWindowControls(controller: c),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBar({required bool video, required bool compact}) {
    final c = widget.controller;
    final p = c.palette;
    final canSkip = c.snapshot.queueLen > 1;
    return SizedBox(
      height: ShellMetrics.playerHeight,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: ShellMetrics.playerHeight / 2,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Bài trước', 'Previous'),
                  icon: Icons.skip_previous_rounded,
                  onTap: canSkip ? c.prevTrack : null,
                ),
                const SizedBox(width: 6),
                KaraokePlayButton(controller: c),
                const SizedBox(width: 6),
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Bài tiếp', 'Next'),
                  icon: Icons.skip_next_rounded,
                  onTap: canSkip ? c.nextTrack : null,
                ),
                const SizedBox(width: 14),
                Expanded(child: KaraokeProgress(controller: c)),
                const SizedBox(width: 10),
                KaraokeVolumeButton(controller: c),
                const SizedBox(width: 6),
                KaraokeVocalToggle(
                  controller: c,
                  label: tr('Tách giọng ca sĩ', 'Remove vocals'),
                  showLabel: !compact,
                ),
                const SizedBox(width: 10),
                KaraokeOffsetStepper(
                  palette: p,
                  value: _offsetSec,
                  onChanged: (v) => setState(() => _offsetSec = v),
                ),
                const SizedBox(width: 10),
                KaraokeToggle(
                  palette: p,
                  label: 'Video',
                  icon: Icons.smart_display_outlined,
                  selected: video,
                  showLabel: !compact,
                  tooltip: _hasVideo
                      ? (_supportsWebview
                            ? null
                            : tr(
                                'Xem trong trình duyệt',
                                'Watch in your browser',
                              ))
                      : tr('Bài này không có video', 'This song has no video'),
                  onTap: _hasVideo ? _toggleVideo : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final video = _videoOn && _hasVideo;
          final scale = math
              .min(box.maxWidth / 1440, box.maxHeight / 900)
              .clamp(0.6, 1.35);
          // Cửa sổ hẹp thì ưu tiên lời, bìa và video không quá 45% bề ngang.
          final media = math.min(
            (video ? 640 : 448) * scale,
            box.maxWidth * 0.45,
          );
          return Material(
            type: MaterialType.transparency,
            child: BackdropGroup(
              child: Column(
                children: [
                  _buildHeader(),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 72 * scale),
                      child: Row(
                        children: [
                          Expanded(
                            child: KaraokeLyrics(
                              controller: widget.controller,
                              offsetSec: _offsetSec,
                              lineSize: (video ? 68 : 92) * scale,
                              sideSize: (video ? 30 : 36) * scale,
                            ),
                          ),
                          SizedBox(width: 56 * scale),
                          _buildMedia(video: video, width: media),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                    child: _buildBar(
                      video: video,
                      compact: box.maxWidth < 1180,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
