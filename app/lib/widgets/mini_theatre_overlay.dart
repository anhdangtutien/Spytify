import 'dart:async';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/platform/external_video.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:webview_windows/webview_windows.dart';

enum _TheatreCorner { bottomRight, bottomLeft, topRight, topLeft }

class MiniTheatreOverlay extends StatefulWidget {
  const MiniTheatreOverlay({
    super.key,
    required this.controller,
    required this.playerBarHeight,
    this.hidden = false,
  });

  final FerrumController controller;
  final double playerBarHeight;
  final bool hidden;

  @override
  State<MiniTheatreOverlay> createState() => _MiniTheatreOverlayState();
}

class _MiniTheatreOverlayState extends State<MiniTheatreOverlay> {
  _TheatreCorner _corner = _TheatreCorner.bottomRight;
  Offset? _dragOffset;

  WebviewController? _webview;
  bool _webviewReady = false;
  Timer? _syncTimer;
  StreamSubscription<dynamic>? _webMsgSub;
  String? _activeMediaKey;
  bool _loadedAsLive = false;
  bool _loadingIframe = false;
  bool _captionsEnabled = false;
  DateTime _lastSeekSync = DateTime.fromMillisecondsSinceEpoch(0);
  String _videoStatus = tr('Chưa khởi tạo iframe', 'Iframe not started');

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (_supportsWebview) {
      _initWebview();
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(const Color(0xFF000000));
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      if (!mounted) {
        unawaited(wv.dispose());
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
          onCloseOverlay: widget.controller.closeMiniTheatre,
          onReady: () {
            if (!mounted) return;
            final key = _activeMediaKey ?? '';
            setState(() {
              _loadingIframe = false;
              _videoStatus = key.startsWith('local:')
                  ? tr(
                      'Đang phát video MP4 cục bộ đồng bộ',
                      'Playing local MP4 in sync',
                    )
                  : tr(
                      'Đang phát YouTube đồng bộ (${key.replaceFirst('yt:', '')})',
                      'Playing YouTube in sync (${key.replaceFirst('yt:', '')})',
                    );
            });
            unawaited(_syncIframePlayback(forceSeek: true));
          },
          onError: (code) {
            if (!mounted) return;
            setState(() {
              _loadingIframe = false;
              _videoStatus = tr(
                'YouTube báo lỗi phát ($code) — video có thể tắt nhúng',
                'YouTube reported a playback error ($code). The video may not allow embedding',
              );
            });
          },
        );
      });
      setState(() {
        _webviewReady = true;
        _videoStatus = tr(
          'WebView2 Iframe đã sẵn sàng',
          'WebView2 iframe ready',
        );
      });
      _syncTimer = Timer.periodic(
        const Duration(milliseconds: 600),
        (_) => _syncIframePlayback(),
      );
      _maybeLoadActiveMedia();
    } catch (e) {
      if (mounted) {
        setState(() {
          _videoStatus = tr(
            'Không khởi tạo được WebView2: $e',
            "Couldn't start WebView2: $e",
          );
        });
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _syncTimer?.cancel();
    _webMsgSub?.cancel();
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (!_supportsWebview || !_webviewReady || !mounted) return;
    _maybeLoadActiveMedia();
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
    final isLive = vid != null && widget.controller.isLiveStream;
    final nextKey = vid != null
        ? 'yt:$vid'
        : (localVideo != null ? 'local:$localVideo' : null);

    if (nextKey == _activeMediaKey && _loadedAsLive == isLive) return;

    _activeMediaKey = nextKey;
    _loadedAsLive = isLive;
    final wv = _webview;
    if (wv == null || !_webviewReady) return;

    if (nextKey == null) {
      if (mounted) {
        setState(() {
          _loadingIframe = false;
          _videoStatus = tr(
            'Đang phát ảnh bìa (không có video)',
            'Showing the cover (no video)',
          );
        });
      }
      try {
        await wv.loadStringContent(
          '<html><body style="margin:0;background:#000"></body></html>',
        );
      } catch (_) {}
      return;
    }

    final startSec = isLive
        ? 0
        : widget.controller.snapshot.positionSec.floor().clamp(0, 86400);

    if (localVideo != null) {
      if (mounted) {
        setState(() {
          _loadingIframe = true;
          _videoStatus = tr(
            'Đang nạp video MP4 cục bộ...',
            'Loading local MP4...',
          );
        });
      }
      try {
        final url = await YoutubeEmbedServer.instance.localVideoEmbedUrl(
          filePath: localVideo,
          startSec: startSec,
          muted: true,
          showControls: false,
        );
        if (!mounted || _activeMediaKey != nextKey) return;
        await wv.loadUrl(url);
        if (!mounted || _activeMediaKey != nextKey) return;
        setState(() {
          _loadingIframe = false;
          _videoStatus = tr(
            'Đang phát video MP4 cục bộ đồng bộ',
            'Playing local MP4 in sync',
          );
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loadingIframe = false;
          _videoStatus = tr(
            'Lỗi tải video MP4: $e',
            "Couldn't load the MP4: $e",
          );
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _loadingIframe = true;
        _videoStatus = isLive
            ? tr(
                'Đang phát YouTube Live ($vid)...',
                'Playing YouTube Live ($vid)...',
              )
            : tr(
                'Đang nạp YouTube iframe ($vid)...',
                'Loading YouTube iframe ($vid)...',
              );
      });
    }

    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid!,
        startSec: startSec,
        muted: !isLive,
        showControls: false,
        captions: _captionsEnabled,
      );
      if (!mounted || _activeMediaKey != nextKey) return;
      await wv.loadUrl(url);
      if (!mounted || _activeMediaKey != nextKey) return;
      setState(() {
        _loadingIframe = false;
        _videoStatus = isLive
            ? tr(
                'Đang phát trực tiếp YouTube ($vid)',
                'Playing YouTube live ($vid)',
              )
            : tr(
                'Đang phát YouTube đồng bộ ($vid)',
                'Playing YouTube in sync ($vid)',
              );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingIframe = false;
        _videoStatus = tr('Lỗi tải iframe: $e', "Couldn't load the iframe: $e");
      });
    }
  }

  Future<void> _syncIframePlayback({bool forceSeek = false}) async {
    final wv = _webview;
    if (wv == null || !_webviewReady || _activeMediaKey == null || !mounted) {
      return;
    }
    final snap = widget.controller.snapshot;
    final isLive = widget.controller.isLiveStream;
    final targetPos = isLive ? 0.0 : snap.positionSec;
    final shouldPlay = snap.isPlaying;
    final now = DateTime.now();
    final allowSeek =
        !isLive &&
        (forceSeek || now.difference(_lastSeekSync).inMilliseconds >= 2200);

    final volPct = (snap.volume * 100).round().clamp(0, 100);
    final isMuted = snap.volume <= 0.001;
    final js =
        'window.__ferrumSync && window.__ferrumSync(${shouldPlay ? 'true' : 'false'}, ${targetPos.toStringAsFixed(2)}, ${allowSeek ? 'true' : 'false'});'
        '${isLive ? ' window.__ferrumSetAudio && window.__ferrumSetAudio($volPct, ${isMuted ? 'true' : 'false'});' : ''}';
    if (allowSeek) _lastSeekSync = now;
    try {
      await wv.executeScript(js);
    } catch (_) {}
  }

  Future<void> _toggleCaptions() async {
    final next = !_captionsEnabled;
    setState(() => _captionsEnabled = next);
    final wv = _webview;
    if (wv != null && _webviewReady) {
      try {
        await wv.executeScript(
          'window.__ferrumSetCaptions && window.__ferrumSetCaptions(${next ? 'true' : 'false'});',
        );
      } catch (_) {}
    }
  }

  void _cycleCorner() {
    const vals = _TheatreCorner.values;
    setState(() {
      _corner = vals[(vals.indexOf(_corner) + 1) % vals.length];
      _dragOffset = null;
    });
  }

  Offset _clampPosition(
    Offset candidate,
    Size screenSize,
    double width,
    double height,
  ) {
    final maxX = (screenSize.width - width - 8.0).clamp(8.0, double.infinity);
    final maxY = (screenSize.height - widget.playerBarHeight - height - 8.0)
        .clamp(44.0, double.infinity);
    return Offset(
      candidate.dx.clamp(8.0, maxX),
      candidate.dy.clamp(44.0, maxY),
    );
  }

  Offset _defaultOrigin(Size screenSize, double width, double height) {
    final bottomY = screenSize.height - widget.playerBarHeight - height - 12.0;
    const topY = 52.0;
    const edgeX = 18.0;
    final rightX = screenSize.width - width - edgeX;

    final raw = switch (_corner) {
      _TheatreCorner.bottomRight => Offset(rightX, bottomY),
      _TheatreCorner.bottomLeft => Offset(edgeX, bottomY),
      _TheatreCorner.topRight => Offset(rightX, topY),
      _TheatreCorner.topLeft => const Offset(edgeX, topY),
    };
    return _clampPosition(raw, screenSize, width, height);
  }

  void _onDragUpdate(
    Offset delta,
    Size screenSize,
    double width,
    double height,
  ) {
    final base = _dragOffset ?? _defaultOrigin(screenSize, width, height);
    setState(() {
      _dragOffset = _clampPosition(base + delta, screenSize, width, height);
    });
  }

  void _onDragEndSnapCorner(Size screenSize, double width, double height) {
    final current = _dragOffset ?? _defaultOrigin(screenSize, width, height);
    final centerX = current.dx + width / 2;
    final centerY = current.dy + height / 2;
    final isLeft = centerX < screenSize.width / 2;
    final isTop = centerY < (screenSize.height - widget.playerBarHeight) / 2;
    final snapped = switch ((isTop, isLeft)) {
      (true, true) => _TheatreCorner.topLeft,
      (true, false) => _TheatreCorner.topRight,
      (false, true) => _TheatreCorner.bottomLeft,
      (false, false) => _TheatreCorner.bottomRight,
    };
    setState(() {
      _corner = snapped;
      _dragOffset = null;
    });
  }

  String _sourceLabel(String raw) {
    return switch (raw.toLowerCase()) {
      'youtube' => 'YOUTUBE',
      'audius' => 'AUDIUS',
      'soundcloud' => 'SOUNDCLOUD',
      'local' => 'LOSSLESS',
      'catalog' => 'SPYTIFY',
      _ => raw.isEmpty ? 'MEDIA' : raw.toUpperCase(),
    };
  }

  String _fmt(int secs) {
    final s = secs < 0 ? 0 : secs;
    final m = s ~/ 60;
    final rem = s % 60;
    return '$m:${rem.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hidden) {
      final wv = _webview;
      if (!_webviewReady || wv == null || _activeMediaKey == null) {
        return const SizedBox.shrink();
      }
      return Positioned(
        left: 0,
        bottom: 0,
        width: 1,
        height: 1,
        child: IgnorePointer(child: Opacity(opacity: 0.0, child: Webview(wv))),
      );
    }

    final c = widget.controller;
    final p = c.palette;
    final s = c.snapshot;
    final size = c.miniTheatreSize;
    final dur = s.durationSec.toInt();
    final pos = s.positionSec.clamp(0.0, dur > 0 ? dur.toDouble() : 1.0);
    final screenSize = MediaQuery.sizeOf(context);
    final width = size == MiniTheatreSize.small ? 360.0 : 560.0;
    final height = size == MiniTheatreSize.small ? 238.0 : 350.0;

    final card = _TheatreCardContent(
      controller: c,
      palette: p,
      size: size,
      sourceRaw: s.source,
      sourceLabel: _sourceLabel(s.source),
      dur: dur,
      pos: pos,
      fmt: _fmt,
      onCycleCorner: _cycleCorner,
      onHeaderDrag: (delta) => _onDragUpdate(delta, screenSize, width, height),
      onHeaderDragEnd: () => _onDragEndSnapCorner(screenSize, width, height),
      webviewController: _webview,
      onWatchInBrowser: _supportsWebview || _currentYouTubeVideoId() == null
          ? null
          : () => openVideoInBrowser(
              c,
              _currentYouTubeVideoId()!,
              startSec: c.isLiveStream ? 0 : s.positionSec.floor(),
            ),
      showWebview: _webviewReady && _webview != null && _activeMediaKey != null,
      loadingIframe: _loadingIframe,
      videoStatus: _videoStatus,
      captionsEnabled: _captionsEnabled,
      onToggleCaptions: _toggleCaptions,
    );

    if (size == MiniTheatreSize.fullscreen) {
      return Positioned(
        top: 48,
        left: 0,
        right: 0,
        bottom: widget.playerBarHeight,
        child: card,
      );
    }

    final isSnapping = _dragOffset == null;
    final origin = _clampPosition(
      _dragOffset ?? _defaultOrigin(screenSize, width, height),
      screenSize,
      width,
      height,
    );

    return AnimatedPositioned(
      duration: isSnapping ? const Duration(milliseconds: 180) : Duration.zero,
      curve: Curves.easeOutCubic,
      left: origin.dx,
      top: origin.dy,
      width: width,
      height: height,
      child: card,
    );
  }
}

class _TheatreCardContent extends StatefulWidget {
  const _TheatreCardContent({
    required this.controller,
    required this.palette,
    required this.size,
    required this.sourceRaw,
    required this.sourceLabel,
    required this.dur,
    required this.pos,
    required this.fmt,
    required this.onCycleCorner,
    required this.onHeaderDrag,
    required this.onHeaderDragEnd,
    required this.showWebview,
    required this.loadingIframe,
    required this.videoStatus,
    required this.captionsEnabled,
    required this.onToggleCaptions,
    this.webviewController,
    this.onWatchInBrowser,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final MiniTheatreSize size;
  final String sourceRaw;
  final String sourceLabel;
  final int dur;
  final double pos;
  final String Function(int) fmt;
  final VoidCallback onCycleCorner;
  final ValueChanged<Offset> onHeaderDrag;
  final VoidCallback onHeaderDragEnd;
  final WebviewController? webviewController;

  /// Có khi máy không có trình duyệt nhúng và bài này có video.
  final VoidCallback? onWatchInBrowser;
  final bool showWebview;
  final bool loadingIframe;
  final String videoStatus;
  final bool captionsEnabled;
  final VoidCallback onToggleCaptions;

  @override
  State<_TheatreCardContent> createState() => _TheatreCardContentState();
}

class _TheatreCardContentState extends State<_TheatreCardContent> {
  bool _hovering = false;
  Offset? _doubleTapPos;
  String? _seekBadge;
  Timer? _seekBadgeTimer;

  @override
  void dispose() {
    _seekBadgeTimer?.cancel();
    super.dispose();
  }

  void _triggerArtworkDoubleTap(double width) {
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

  Widget _buildMediaCanvas(
    SpyPalette p,
    dynamic s, {
    double fallbackIconSize = 40,
  }) {
    final wv = widget.webviewController;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.black),
          if (widget.showWebview && wv != null)
            Webview(wv)
          else
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: !s.hasTrack ? null : widget.controller.togglePause,
              onDoubleTapDown: (d) => _doubleTapPos = d.localPosition,
              onDoubleTap: () => _triggerArtworkDoubleTap(constraints.maxWidth),
              child: SpyCoverImage(
                url: s.coverArt,
                assetPath: refArtFor(s.title) ?? refArtFor(s.artist),
                fit: BoxFit.cover,
                fallback: Center(
                  child: SpyIcon(
                    'music',
                    size: fallbackIconSize,
                    color: p.textMuted,
                  ),
                ),
              ),
            ),
          if (widget.onWatchInBrowser != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Center(
                child: FilledButton(
                  onPressed: widget.onWatchInBrowser,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size(0, 44),
                  ),
                  child: Text(
                    tr('Xem trong trình duyệt', 'Watch in your browser'),
                  ),
                ),
              ),
            ),
          if (_seekBadge != null)
            Positioned(
              top: 0,
              bottom: 0,
              left: _seekBadge == '-5s' ? 24 : null,
              right: _seekBadge == '+5s' ? 24 : null,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Text(
                    _seekBadge!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          if (widget.loadingIframe)
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: p.accent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      tr('Đang tải YouTube...', 'Loading YouTube...'),
                      style: TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showHelpDialog(BuildContext context, SpyPalette p) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.help_outline_rounded, size: 18, color: p.accent),
            const SizedBox(width: 8),
            Text(
              tr('Hướng dẫn sử dụng Mini Theatre', 'How to use Mini Theatre'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _helpRow(
                p,
                tr('Kéo tiêu đề / Nút lưới', 'Drag the title / Grid button'),
                tr(
                  'Di chuyển tự do và tự hít 4 góc màn hình',
                  'Move it freely or snap it to a corner',
                ),
              ),
              _helpRow(
                p,
                tr('Nút phóng to (⤢)', 'Expand button (⤢)'),
                tr(
                  'Đổi 3 chế độ: Nhỏ → Trung bình → Toàn màn hình',
                  'Switch between 3 sizes: Small → Medium → Full screen',
                ),
              ),
              _helpRow(
                p,
                tr(
                  'Đúp chuột nửa trái / phím ←',
                  'Double-click the left half / ← key',
                ),
                tr('Lùi nhanh 5 giây', 'Back 5 seconds'),
              ),
              _helpRow(
                p,
                tr(
                  'Đúp chuột nửa phải / phím →',
                  'Double-click the right half / → key',
                ),
                tr('Tua tới nhanh 5 giây', 'Forward 5 seconds'),
              ),
              _helpRow(
                p,
                tr('Phím Space', 'Space key'),
                tr('Phát / Tạm dừng bài hát', 'Play / pause'),
              ),
              _helpRow(
                p,
                tr('Phím Esc', 'Esc key'),
                tr('Đóng cửa sổ Mini Theatre', 'Close Mini Theatre'),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: Text(
                  tr(
                    'Trạng thái: ${widget.videoStatus}',
                    'Status: ${widget.videoStatus}',
                  ),
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
            ),
            child: Text(tr('Đã hiểu', 'Got it')),
          ),
        ],
      ),
    );
  }

  Widget _helpRow(SpyPalette p, String keyLabel, String desc) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 175,
            child: Text(
              keyLabel,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              desc,
              style: TextStyle(fontSize: 13, color: p.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final s = c.snapshot;
    final isFullscreen = widget.size == MiniTheatreSize.fullscreen;
    final isLossless = widget.sourceRaw.toLowerCase() == 'local';
    final badgeColor = isLossless ? p.success : p.accent;

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: p.surfaceElevated,
          borderRadius: isFullscreen
              ? BorderRadius.zero
              : BorderRadius.circular(14),
          border: isFullscreen ? null : Border.all(color: p.borderStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.72),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: isFullscreen
                    ? (_) => Win32Bridge.dragWindow()
                    : null,
                onDoubleTap: isFullscreen
                    ? () => Win32Bridge.toggleMaximizeWindow()
                    : null,
                onPanUpdate: isFullscreen
                    ? null
                    : (d) => widget.onHeaderDrag(d.delta),
                onPanEnd: isFullscreen ? null : (_) => widget.onHeaderDragEnd(),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.fromLTRB(8, 0, 6, 0),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    border: Border(bottom: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(
                              Icons.drag_indicator_rounded,
                              size: 14,
                              color: p.textMuted,
                            ),
                            const SizedBox(width: 4),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: p.success,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (widget.size != MiniTheatreSize.small) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: badgeColor.withValues(alpha: 0.42),
                                  ),
                                ),
                                child: Text(
                                  widget.sourceLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: badgeColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                s.hasTrack
                                    ? s.title
                                    : tr(
                                        'Chưa phát bài hát',
                                        'Nothing playing',
                                      ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.sourceRaw.toLowerCase() == 'youtube')
                        IconButton(
                          tooltip: widget.captionsEnabled
                              ? tr('Tắt phụ đề (CC)', 'Turn captions off (CC)')
                              : tr('Bật phụ đề (CC)', 'Turn captions on (CC)'),
                          onPressed: widget.onToggleCaptions,
                          iconSize: 18,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(32, 32),
                            padding: EdgeInsets.zero,
                          ),
                          color: widget.captionsEnabled
                              ? p.accent
                              : p.textMuted,
                          icon: Icon(
                            widget.captionsEnabled
                                ? Icons.closed_caption_rounded
                                : Icons.closed_caption_off_rounded,
                          ),
                        ),
                      IconButton(
                        tooltip: tr('Hướng dẫn sử dụng', 'How to use'),
                        onPressed: () => _showHelpDialog(context, p),
                        iconSize: 18,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(32, 32),
                          padding: EdgeInsets.zero,
                        ),
                        color: p.textMuted,
                        icon: const Icon(Icons.help_outline_rounded),
                      ),
                      if (!isFullscreen)
                        IconButton(
                          tooltip: tr('Đổi góc hiển thị', 'Change corner'),
                          onPressed: widget.onCycleCorner,
                          iconSize: 18,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(32, 32),
                            padding: EdgeInsets.zero,
                          ),
                          color: p.textSecondary,
                          icon: const Icon(Icons.grid_view_rounded),
                        ),
                      IconButton(
                        tooltip: tr(
                          'Phóng to / Thu nhỏ (3 chế độ)',
                          'Expand / shrink (3 sizes)',
                        ),
                        onPressed: c.cycleMiniTheatreSize,
                        iconSize: 18,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(32, 32),
                          padding: EdgeInsets.zero,
                        ),
                        color: p.textSecondary,
                        icon: Icon(
                          isFullscreen
                              ? Icons.close_fullscreen_rounded
                              : Icons.open_in_full_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Đóng', 'Close'),
                        onPressed: c.closeMiniTheatre,
                        iconSize: 18,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(32, 32),
                          padding: EdgeInsets.zero,
                        ),
                        color: p.textMuted,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: isFullscreen
                  ? Container(
                      color: Colors.black,
                      child: _buildMediaCanvas(p, s, fallbackIconSize: 56),
                    )
                  : MouseRegion(
                      onEnter: (_) => setState(() => _hovering = true),
                      onExit: (_) => setState(() => _hovering = false),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildMediaCanvas(p, s),
                          if (!widget.showWebview && _hovering)
                            IgnorePointer(
                              child: Container(
                                color: Colors.black.withValues(alpha: 0.35),
                                alignment: Alignment.center,
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.25,
                                      ),
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    s.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 24,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
