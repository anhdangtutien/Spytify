import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:webview_windows/webview_windows.dart';

enum _TheatreCorner { bottomRight, bottomLeft, topRight, topLeft }

class MiniTheatreOverlay extends StatefulWidget {
  const MiniTheatreOverlay({
    super.key,
    required this.controller,
    required this.playerBarHeight,
  });

  final FerrumController controller;
  final double playerBarHeight;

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
  String? _activeVideoId;
  bool _loadedAsLive = false;
  bool _loadingIframe = false;
  bool _captionsEnabled = false;
  DateTime _lastSeekSync = DateTime.fromMillisecondsSinceEpoch(0);
  String _videoStatus = 'Chưa khởi tạo iframe';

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
            setState(() {
              _loadingIframe = false;
              _videoStatus = 'Đang phát YouTube đồng bộ (${_activeVideoId ?? ''})';
            });
          },
          onError: (code) {
            if (!mounted) return;
            setState(() {
              _loadingIframe = false;
              _videoStatus =
                  'YouTube báo lỗi phát ($code) — video có thể tắt nhúng';
            });
          },
        );
      });
      setState(() {
        _webviewReady = true;
        _videoStatus = 'WebView2 Iframe đã sẵn sàng';
      });
      _syncTimer = Timer.periodic(
        const Duration(milliseconds: 600),
        (_) => _syncIframePlayback(),
      );
      _maybeLoadActiveYouTubeIframe();
    } catch (e) {
      if (mounted) {
        setState(() {
          _videoStatus = 'Không khởi tạo được WebView2: $e';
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
    _maybeLoadActiveYouTubeIframe();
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

  Future<void> _maybeLoadActiveYouTubeIframe() async {
    final vid = _currentYouTubeVideoId();
    final isLive = widget.controller.isLiveStream;
    if (vid == _activeVideoId && _loadedAsLive == isLive) return;

    _activeVideoId = vid;
    _loadedAsLive = isLive;
    final wv = _webview;
    if (wv == null || !_webviewReady) return;

    if (vid == null) {
      if (mounted) {
        setState(() {
          _loadingIframe = false;
          _videoStatus = 'Đang phát ảnh bìa (không phải nguồn YouTube)';
        });
      }
      try {
        await wv.loadStringContent(
          '<html><body style="margin:0;background:#000"></body></html>',
        );
      } catch (_) {}
      return;
    }

    if (mounted) {
      setState(() {
        _loadingIframe = true;
        _videoStatus = isLive
            ? 'Đang phát YouTube Live ($vid)...'
            : 'Đang nạp YouTube iframe ($vid)...';
      });
    }

    final startSec = isLive
        ? 0
        : widget.controller.snapshot.positionSec.floor().clamp(0, 86400);
    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid,
        startSec: startSec,
        muted: !isLive,
        showControls: isLive,
        captions: _captionsEnabled,
      );
      if (!mounted || _activeVideoId != vid) return;
      await wv.loadUrl(url);
      if (!mounted || _activeVideoId != vid) return;
      setState(() {
        _loadingIframe = false;
        _videoStatus = isLive
            ? 'Đang phát trực tiếp YouTube ($vid)'
            : 'Đang phát YouTube đồng bộ ($vid)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingIframe = false;
        _videoStatus = 'Lỗi tải iframe: $e';
      });
    }
  }

  Future<void> _syncIframePlayback() async {
    final wv = _webview;
    if (wv == null || !_webviewReady || _activeVideoId == null || !mounted) {
      return;
    }
    final snap = widget.controller.snapshot;
    final isLive = widget.controller.isLiveStream;
    final targetPos = isLive ? 0.0 : snap.positionSec;
    final shouldPlay = snap.isPlaying;
    final now = DateTime.now();
    final allowSeek =
        !isLive && now.difference(_lastSeekSync).inMilliseconds >= 2200;

    final js =
        'window.__ferrumSync && window.__ferrumSync(${shouldPlay ? 'true' : 'false'}, ${targetPos.toStringAsFixed(2)}, ${allowSeek ? 'true' : 'false'});';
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
      showWebview: _webviewReady && _webview != null && _activeVideoId != null,
      loadingIframe: _loadingIframe,
      videoStatus: _videoStatus,
      captionsEnabled: _captionsEnabled,
      onToggleCaptions: _toggleCaptions,
    );

    if (size == MiniTheatreSize.fullscreen) {
      return Positioned(top: 48, left: 0, right: 0, bottom: 0, child: card);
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
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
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
                  const Text(
                    'Đang tải YouTube...',
                    style: TextStyle(fontSize: 10, color: Colors.white70),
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
        backgroundColor: p.dialogSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.borderStrong),
        ),
        title: Row(
          children: [
            Icon(Icons.help_outline_rounded, size: 18, color: p.accent),
            const SizedBox(width: 8),
            Text(
              'Hướng dẫn sử dụng Mini Theatre',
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
                'Kéo tiêu đề / Nút lưới',
                'Di chuyển tự do và tự hít 4 góc màn hình',
              ),
              _helpRow(
                p,
                'Nút phóng to (⤢)',
                'Đổi 3 chế độ: Nhỏ → Trung bình → Toàn màn hình',
              ),
              _helpRow(
                p,
                'Đúp chuột nửa trái / phím ←',
                'Lùi nhanh 5 giây',
              ),
              _helpRow(
                p,
                'Đúp chuột nửa phải / phím →',
                'Tua tới nhanh 5 giây',
              ),
              _helpRow(
                p,
                'Phím Space',
                'Phát / Tạm dừng bài hát',
              ),
              _helpRow(
                p,
                'Phím Esc',
                'Đóng cửa sổ Mini Theatre',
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
                  'Trạng thái: ${widget.videoStatus}',
                  style: TextStyle(fontSize: 11.5, color: p.textSecondary),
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
            child: const Text('Đã hiểu'),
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
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              desc,
              style: TextStyle(fontSize: 12, color: p.textSecondary),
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
          color: p.isLight ? p.surface : const Color(0xFF0A0A0D),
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
            Container(
              height: 36,
              padding: const EdgeInsets.fromLTRB(8, 0, 6, 0),
              decoration: BoxDecoration(
                color: p.isLight ? p.chrome : const Color(0xFF0D0D11),
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: MouseRegion(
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
                        onPanEnd: isFullscreen
                            ? null
                            : (_) => widget.onHeaderDragEnd(),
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
                                    fontSize: 9,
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
                                s.hasTrack ? s.title : 'Chưa phát bài hát',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (widget.sourceRaw.toLowerCase() == 'youtube')
                    IconButton(
                      tooltip: widget.captionsEnabled
                          ? 'Tắt phụ đề (CC)'
                          : 'Bật phụ đề (CC)',
                      onPressed: widget.onToggleCaptions,
                      iconSize: 15,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(24, 24),
                        padding: EdgeInsets.zero,
                      ),
                      color: widget.captionsEnabled ? p.accent : p.textMuted,
                      icon: Icon(
                        widget.captionsEnabled
                            ? Icons.closed_caption_rounded
                            : Icons.closed_caption_off_rounded,
                      ),
                    ),
                  IconButton(
                    tooltip: 'Hướng dẫn sử dụng',
                    onPressed: () => _showHelpDialog(context, p),
                    iconSize: 14,
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(24, 24),
                      padding: EdgeInsets.zero,
                    ),
                    color: p.textMuted,
                    icon: const Icon(Icons.help_outline_rounded),
                  ),
                  if (!isFullscreen)
                    IconButton(
                      tooltip: 'Đổi góc hiển thị',
                      onPressed: widget.onCycleCorner,
                      iconSize: 14,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(24, 24),
                        padding: EdgeInsets.zero,
                      ),
                      color: p.textSecondary,
                      icon: const Icon(Icons.grid_view_rounded),
                    ),
                  IconButton(
                    tooltip: 'Phóng to / Thu nhỏ (3 chế độ)',
                    onPressed: c.cycleMiniTheatreSize,
                    iconSize: 14,
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(24, 24),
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
                    tooltip: 'Đóng',
                    onPressed: c.closeMiniTheatre,
                    iconSize: 15,
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(24, 24),
                      padding: EdgeInsets.zero,
                    ),
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: isFullscreen
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Container(
                            color: Colors.black,
                            child: _buildMediaCanvas(
                              p,
                              s,
                              fallbackIconSize: 56,
                            ),
                          ),
                        ),
                        Container(
                          height: 54,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: p.isLight
                                ? p.chrome
                                : const Color(0xFF0C0C10),
                            border: Border(top: BorderSide(color: p.border)),
                          ),
                          child: Row(
                            children: [
                              _TransportButtons(controller: c, palette: p),
                              const SizedBox(width: 14),
                              Text(
                                widget.fmt(widget.pos.round()),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textMuted,
                                ),
                              ),
                              Expanded(
                                child: Slider(
                                  min: 0,
                                  max: widget.dur > 0
                                      ? widget.dur.toDouble()
                                      : 1.0,
                                  value: widget.dur > 0 ? widget.pos : 0.0,
                                  onChanged: widget.dur > 0
                                      ? (v) => c.seekTo(v.round())
                                      : null,
                                ),
                              ),
                              Text(
                                widget.fmt(widget.dur),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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

class _TransportButtons extends StatelessWidget {
  const _TransportButtons({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final s = c.snapshot;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Bài trước',
          onPressed: s.queueLen > 1 ? c.prevTrack : null,
          iconSize: 18,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          padding: EdgeInsets.zero,
          color: s.queueLen > 1 ? p.textPrimary : p.textMuted,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        const SizedBox(width: 4),
        InkWell(
          onTap: s.hasTrack ? c.togglePause : null,
          customBorder: const CircleBorder(),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Icon(
              s.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 18,
              color: p.onAccent,
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Bài tiếp',
          onPressed: s.queueLen > 1 ? c.nextTrack : null,
          iconSize: 18,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          padding: EdgeInsets.zero,
          color: s.queueLen > 1 ? p.textPrimary : p.textMuted,
          icon: const Icon(Icons.skip_next_rounded),
        ),
      ],
    );
  }
}
