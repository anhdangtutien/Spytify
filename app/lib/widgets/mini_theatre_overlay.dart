import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:spytify_ferrum/platform/external_video.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/audio_engine.dart'
    show PlaybackSnapshot;
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/caption_button.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/theatre_screen.dart';
import 'package:webview_windows/webview_windows.dart';

/// Vành kính và hàng nút của cửa sổ video nhỏ.
const double kTheatreRim = 6;
const double kTheatreBarHeight = 50;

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
  Size? _lastScreen;

  /// Danh sách bài ẩn sẵn để video to nhất có thể.
  bool _listOpen = false;

  WebviewController? _webview;
  bool _webviewReady = false;
  Timer? _syncTimer;
  StreamSubscription<dynamic>? _webMsgSub;
  String? _activeMediaKey;
  bool _loadedAsLive = false;
  bool _loadingIframe = false;

  /// Người dùng đang bật CC, giữ nguyên khi sang bài khác.
  bool _captionsWanted = false;
  CaptionState _captions = CaptionState.off;

  /// Các câu phụ đề của bài đang chiếu, dạng JSON. Null khi chưa tải.
  String? _captionCues;
  bool _pageReady = false;
  bool _captionNotice = false;
  Timer? _captionNoticeTimer;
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
            _pageReady = true;
            unawaited(_pushCaptions());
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
    _captionNoticeTimer?.cancel();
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
    _pageReady = false;
    _captionCues = null;
    _captionNotice = false;
    _captions = CaptionState.off;
    if (_captionsWanted && vid != null && !isLive) {
      unawaited(_loadCaptions(vid));
    }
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
        'window.__ferrumSync && window.__ferrumSync(${shouldPlay ? 'true' : 'false'}, ${targetPos.toStringAsFixed(2)}, ${allowSeek ? 'true' : 'false'}, ${isLive ? 1 : snap.speed.toStringAsFixed(2)});'
        '${isLive ? ' window.__ferrumSetAudio && window.__ferrumSetAudio($volPct, ${isMuted ? 'true' : 'false'});' : ''}';
    if (allowSeek) _lastSeekSync = now;
    try {
      await wv.executeScript(js);
    } catch (_) {}
  }

  Future<void> _toggleCaptions() async {
    final vid = _currentYouTubeVideoId();
    if (vid == null) return;
    if (_captions == CaptionState.on || _captions == CaptionState.loading) {
      setState(() {
        _captionsWanted = false;
        _captions = CaptionState.off;
      });
      await _pushCaptions();
      return;
    }
    _captionsWanted = true;
    if (_captionCues != null) {
      setState(() => _captions = CaptionState.on);
      await _pushCaptions();
      return;
    }
    await _loadCaptions(vid);
    if (!mounted || vid != _currentYouTubeVideoId()) return;
    if (_captions == CaptionState.none || _captions == CaptionState.failed) {
      _captionNoticeTimer?.cancel();
      setState(() => _captionNotice = true);
      _captionNoticeTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _captionNotice = false);
      });
    }
  }

  Future<void> _loadCaptions(String vid) async {
    final key = _activeMediaKey;
    setState(() {
      _captions = CaptionState.loading;
      _captionNotice = false;
    });
    String? cues;
    var next = CaptionState.none;
    try {
      final lines = await rust.youtubeCaptions(videoId: vid);
      if (lines.isNotEmpty) {
        next = CaptionState.on;
        cues = jsonEncode([
          for (final l in lines)
            {'start': l.startSec, 'end': l.endSec, 'text': l.text},
        ]);
      }
    } catch (_) {
      next = CaptionState.failed;
    }
    // Đã sang bài khác thì bỏ kết quả này.
    if (!mounted || key != _activeMediaKey) return;
    _captionCues = cues;
    if (_captions != CaptionState.loading) return;
    setState(() => _captions = next);
    await _pushCaptions();
  }

  /// Đưa phụ đề vào trang video. Trang chưa sẵn sàng thì `onReady` sẽ gọi lại.
  Future<void> _pushCaptions() async {
    final wv = _webview;
    if (wv == null || !_pageReady) return;
    final cues = _captions == CaptionState.on ? _captionCues : null;
    try {
      await wv.executeScript(
        'window.__ferrumSetCaptions && window.__ferrumSetCaptions($cues);',
      );
    } catch (_) {}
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
    final full = c.theatreFillsWindow;
    final screenSize = MediaQuery.sizeOf(context);
    final width = size == MiniTheatreSize.small ? 360.0 : 560.0;
    // Phần video bên trong khung kính luôn đúng 16:9.
    final height =
        (width - kTheatreRim * 2) * 9 / 16 +
        kTheatreBarHeight +
        kTheatreRim * 2;
    final youTubeId = _currentYouTubeVideoId();
    // Chỉ có phụ đề khi video chiếu ngay trong app, và phát trực tiếp thì không.
    final captions = _supportsWebview && youTubeId != null && !c.isLiveStream
        ? _captions
        : null;
    final layout = TheatreLayout(screenSize, listOpen: _listOpen);

    final card = _TheatreCardContent(
      controller: c,
      palette: p,
      size: size,
      onCycleCorner: _cycleCorner,
      onDrag: (delta) => _onDragUpdate(delta, screenSize, width, height),
      onDragEnd: () => _onDragEndSnapCorner(screenSize, width, height),
      webviewController: _webview,
      onWatchInBrowser: _supportsWebview || youTubeId == null
          ? null
          : () => openVideoInBrowser(
              c,
              youTubeId,
              startSec: c.isLiveStream ? 0 : s.positionSec.floor(),
            ),
      showWebview: _webviewReady && _webview != null && _activeMediaKey != null,
      loadingIframe: _loadingIframe,
      videoStatus: _videoStatus,
      captions: captions,
      captionNotice: _captionNotice,
      onToggleCaptions: _toggleCaptions,
    );

    final Rect rect;
    if (full) {
      rect = layout.video;
    } else {
      rect =
          _clampPosition(
            _dragOffset ?? _defaultOrigin(screenSize, width, height),
            screenSize,
            width,
            height,
          ) &
          Size(width, height);
    }
    // Đổi cỡ, mở danh sách hay hít góc thì trượt tới chỗ mới; đang kéo hoặc
    // đang chỉnh cỡ cửa sổ thì bám theo ngay.
    final resizing = _lastScreen != null && _lastScreen != screenSize;
    _lastScreen = screenSize;
    final still =
        resizing ||
        (!full && _dragOffset != null) ||
        MediaQuery.disableAnimationsOf(context);
    return Positioned.fill(
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: Duration(milliseconds: still ? 0 : 300),
              child: full
                  ? TheatreScreen(
                      controller: c,
                      layout: layout,
                      listOpen: _listOpen,
                      onToggleList: () =>
                          setState(() => _listOpen = !_listOpen),
                      captions: captions,
                      onToggleCaptions: _toggleCaptions,
                      onHelp: () => showTheatreHelp(context, p, _videoStatus),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          AnimatedPositioned.fromRect(
            duration: Duration(milliseconds: still ? 0 : 360),
            curve: Curves.easeInOutCubic,
            rect: rect,
            child: card,
          ),
        ],
      ),
    );
  }
}

class _TheatreCardContent extends StatefulWidget {
  const _TheatreCardContent({
    required this.controller,
    required this.palette,
    required this.size,
    required this.onCycleCorner,
    required this.onDrag,
    required this.onDragEnd,
    required this.showWebview,
    required this.loadingIframe,
    required this.videoStatus,
    required this.captions,
    required this.captionNotice,
    required this.onToggleCaptions,
    this.webviewController,
    this.onWatchInBrowser,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final MiniTheatreSize size;
  final VoidCallback onCycleCorner;
  final ValueChanged<Offset> onDrag;
  final VoidCallback onDragEnd;
  final WebviewController? webviewController;

  /// Có khi máy không có trình duyệt nhúng và bài này có video.
  final VoidCallback? onWatchInBrowser;
  final bool showWebview;
  final bool loadingIframe;
  final String videoStatus;
  final CaptionState? captions;

  /// Vừa bấm CC mà không có phụ đề để hiện.
  final bool captionNotice;
  final VoidCallback onToggleCaptions;

  @override
  State<_TheatreCardContent> createState() => _TheatreCardContentState();
}

class _TheatreCardContentState extends State<_TheatreCardContent> {
  final GlobalKey _videoKey = GlobalKey();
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

  Widget _buildMediaCanvas(SpyPalette p, PlaybackSnapshot s) {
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
                  child: SpyIcon('music', size: 56, color: p.textMuted),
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
          if (widget.captionNotice)
            Positioned(
              left: 12,
              right: 12,
              bottom: 16,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.captions?.tooltip ?? '',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, color: Colors.white),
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
                      style: TextStyle(fontSize: 14, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Hình đang chiếu cùng lớp phủ khi rê chuột. Giữ một khóa để đổi giữa cửa sổ
  /// nhỏ và toàn cửa sổ mà video không phải dựng lại.
  Widget _buildVideo(SpyPalette p, {required double radius}) {
    final s = widget.controller.snapshot;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: KeyedSubtree(
        key: _videoKey,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildMediaCanvas(p, s),
              if (!widget.showWebview && _hovering)
                IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.35),
                    child: Icon(
                      s.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 44,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    if (widget.size == MiniTheatreSize.fullscreen) {
      return _buildVideo(p, radius: 28);
    }
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 28,
      rim: kTheatreRim,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _buildVideo(p, radius: 28 - kTheatreRim)),
            SizedBox(height: kTheatreBarHeight, child: _buildBar(p)),
          ],
        ),
      ),
    );
  }

  Widget _buildBar(SpyPalette p) {
    final c = widget.controller;
    final s = c.snapshot;
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => widget.onDrag(d.delta),
        onPanEnd: (_) => widget.onDragEnd(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              _barButton(
                tooltip: tr('Phóng to toàn cửa sổ', 'Fill the window'),
                icon: Icons.open_in_full_rounded,
                color: p.textPrimary,
                onTap: () => c.setMiniTheatreSize(MiniTheatreSize.fullscreen),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  s.hasTrack
                      ? s.title
                      : tr('Chưa phát bài hát', 'Nothing playing'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (widget.captions case final state?)
                _barButton(
                  tooltip: state.tooltip,
                  icon: state.icon,
                  color: state.color(p),
                  onTap: widget.onToggleCaptions,
                ),
              Builder(
                builder: (anchor) => _barButton(
                  tooltip: tr('Tùy chọn cửa sổ video', 'Video window options'),
                  icon: Icons.more_horiz_rounded,
                  color: p.textPrimary,
                  onTap: () => _openOptions(anchor, p),
                ),
              ),
              _barButton(
                tooltip: tr('Đóng', 'Close'),
                icon: Icons.close_rounded,
                color: p.textPrimary,
                onTap: c.closeMiniTheatre,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openOptions(BuildContext anchor, SpyPalette p) async {
    final small = widget.size == MiniTheatreSize.small;
    final action = await showSpyAnchoredPopover<VoidCallback>(
      anchorContext: anchor,
      palette: p,
      openUpward: true,
      alignRight: true,
      minWidth: 220,
      items: [
        SpyPopoverItem(
          value: () => widget.controller.setMiniTheatreSize(
            small ? MiniTheatreSize.medium : MiniTheatreSize.small,
          ),
          label: small
              ? tr('Cửa sổ lớn hơn', 'Larger window')
              : tr('Cửa sổ nhỏ hơn', 'Smaller window'),
          icon: small ? Icons.add_rounded : Icons.remove_rounded,
        ),
        SpyPopoverItem(
          value: widget.onCycleCorner,
          label: tr('Chuyển sang góc khác', 'Move to another corner'),
          icon: Icons.grid_view_rounded,
        ),
        SpyPopoverItem(
          value: () {
            if (mounted) showTheatreHelp(context, p, widget.videoStatus);
          },
          label: tr('Hướng dẫn sử dụng', 'How to use'),
          icon: Icons.help_outline_rounded,
        ),
      ],
    );
    action?.call();
  }

  Widget _barButton({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    iconSize: 20,
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(38, 38),
      padding: EdgeInsets.zero,
    ),
    color: color,
    icon: Icon(icon),
  );
}
