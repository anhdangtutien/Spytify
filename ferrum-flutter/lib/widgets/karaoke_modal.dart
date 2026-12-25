import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';
import 'package:webview_windows/webview_windows.dart';

class KaraokeOverlay extends StatefulWidget {
  const KaraokeOverlay({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<KaraokeOverlay> createState() => _KaraokeOverlayState();
}

class _KaraokeOverlayState extends State<KaraokeOverlay> {
  double _offsetSec = 0.0;
  WebviewController? _webview;
  bool _webviewReady = false;
  bool _loadingIframe = false;
  bool _embedFailed = false;
  String? _activeMediaKey;
  Timer? _syncTimer;
  StreamSubscription<dynamic>? _webMsgSub;
  DateTime _lastSeekSync = DateTime.fromMillisecondsSinceEpoch(0);
  Offset? _doubleTapPos;
  String? _seekBadge;
  Timer? _seekBadgeTimer;
  final ScrollController _lyricsScrollCtrl = ScrollController();
  List<GlobalKey> _lineKeys = const [];
  int _lastScrolledIdx = -2;
  String _lastTrackId = '';

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (_supportsWebview) {
      unawaited(_initWebview());
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(Colors.black);
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      if (!mounted) {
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
          onReady: () {
            if (mounted) {
              setState(() {
                _loadingIframe = false;
                _embedFailed = false;
              });
            }
          },
          onError: (_) {
            if (mounted) {
              setState(() {
                _loadingIframe = false;
                _embedFailed = true;
              });
            }
          },
        );
      });
      setState(() => _webviewReady = true);
      _syncTimer = Timer.periodic(
        const Duration(milliseconds: 600),
        (_) => _syncIframePlayback(),
      );
      _maybeLoadActiveMedia();
    } catch (_) {}
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _syncTimer?.cancel();
    _seekBadgeTimer?.cancel();
    _webMsgSub?.cancel();
    _lyricsScrollCtrl.dispose();
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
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

  void _onControllerChanged() {
    if (!mounted) return;
    final c = widget.controller;
    final tid = c.snapshot.trackId;
    if (tid.isNotEmpty && tid != _lastTrackId) {
      _lastTrackId = tid;
      _lastScrolledIdx = -2;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lyricsScrollCtrl.hasClients) {
          _lyricsScrollCtrl.jumpTo(0.0);
        }
      });
      setState(() => _offsetSec = 0.0);
      if (c.currentLyrics == null && !c.lyricsLoading) {
        unawaited(c.loadLyricsForCurrentTrack());
      }
    }
    if (!_supportsWebview || !_webviewReady) return;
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
    final nextKey = vid != null
        ? 'yt:$vid'
        : (localVideo != null ? 'local:$localVideo' : null);
    if (nextKey == _activeMediaKey) return;

    _activeMediaKey = nextKey;
    final wv = _webview;
    if (wv == null || !_webviewReady) return;

    if (nextKey == null) {
      if (mounted) {
        setState(() => _loadingIframe = false);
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
        'window.__ferrumSync && window.__ferrumSync(${shouldPlay ? 'true' : 'false'}, ${targetPos.toStringAsFixed(2)}, ${allowSeek ? 'true' : 'false'});';
    if (allowSeek) _lastSeekSync = now;
    try {
      await wv.executeScript(js);
    } catch (_) {}
  }

  Widget _buildMediaPanel(FerrumController c, SpyPalette p) {
    final s = c.snapshot;
    final wv = _webview;
    final showWebview =
        _supportsWebview &&
        _webviewReady &&
        _activeMediaKey != null &&
        !_embedFailed &&
        wv != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 14, 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.borderStrong),
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  fit: StackFit.expand,
                  children: [
                    if (showWebview)
                      Webview(wv)
                    else
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: !s.hasTrack ? null : c.togglePause,
                        onDoubleTapDown: (d) => _doubleTapPos = d.localPosition,
                        onDoubleTap: () =>
                            _triggerArtworkDoubleTap(constraints.maxWidth),
                        child: SpyCoverImage(
                          url: s.coverArt,
                          assetPath: refArtFor(s.title) ?? refArtFor(s.artist),
                          fit: BoxFit.cover,
                          fallback: Center(
                            child: SpyIcon(
                              'music',
                              size: 54,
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
                    if (_loadingIframe)
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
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
                              const Text(
                                'Đang tải YouTube...',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            s.hasTrack ? s.title : 'Chưa chọn bài hát',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            s.hasTrack ? s.artist : 'Spytify Ferrum',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: p.textSecondary),
          ),
        ],
      ),
    );
  }

  void _syncLyricsScroll(String trackId, int activeIdx, int lineCount) {
    if (trackId != _lastTrackId) {
      _lastTrackId = trackId;
      _lastScrolledIdx = -2;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lyricsScrollCtrl.hasClients) {
          _lyricsScrollCtrl.jumpTo(0.0);
        }
      });
    }
    if (_lineKeys.length != lineCount) {
      _lineKeys = List<GlobalKey>.generate(lineCount, (_) => GlobalKey());
    }
    if (activeIdx >= 0 &&
        activeIdx < _lineKeys.length &&
        activeIdx != _lastScrolledIdx) {
      _lastScrolledIdx = activeIdx;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _lineKeys[activeIdx].currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutCubic,
            alignment: 0.42,
          );
        }
      });
    }
  }

  Widget _buildLyricsPanel(
    FerrumController c,
    SpyPalette p,
    int activeIdx, {
    bool splitLayout = false,
  }) {
    final lyrics = c.currentLyrics;
    if (c.lyricsLoading) {
      return Center(child: CircularProgressIndicator(color: p.accent));
    }
    if (lyrics == null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.accent.withValues(alpha: 0.35)),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.mic_none_rounded,
                    size: 24,
                    color: p.accent,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Chưa có lời đồng bộ',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Bài hát này hiện chưa có dữ liệu thời gian khớp từng câu trên kho mã nguồn mở LRCLIB. Hãy tận hưởng giai điệu tuyệt vời nhé!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (lyrics.synced && lyrics.lines.isNotEmpty) {
      _syncLyricsScroll(c.snapshot.trackId, activeIdx, lyrics.lines.length);
      return SingleChildScrollView(
        controller: _lyricsScrollCtrl,
        padding: EdgeInsets.fromLTRB(
          splitLayout ? 20 : 48,
          splitLayout ? 48 : 72,
          splitLayout ? 20 : 48,
          220,
        ),
        child: Column(
          crossAxisAlignment: splitLayout
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            for (var idx = 0; idx < lyrics.lines.length; idx++)
              Builder(
                builder: (context) {
                  final line = lyrics.lines[idx];
                  final active = idx == activeIdx;
                  return InkWell(
                    key: _lineKeys[idx],
                    onTap: () => c.seekTo(line.timeSecs.floor()),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: splitLayout ? 10 : 14,
                      ),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 220),
                        style: TextStyle(
                          fontFamily: kSpyTextFont,
                          fontSize: active
                              ? (splitLayout ? 22 : 24)
                              : (splitLayout ? 16 : 20),
                          fontWeight: active
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: active
                              ? (p.isLight ? p.textPrimary : Colors.white)
                              : p.textMuted,
                        ),
                        child: Text(
                          line.text,
                          textAlign: splitLayout
                              ? TextAlign.left
                              : TextAlign.center,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: splitLayout ? 20 : 48,
        vertical: splitLayout ? 24 : 42,
      ),
      child: Text(
        lyrics.plainText,
        textAlign: splitLayout ? TextAlign.left : TextAlign.center,
        style: TextStyle(
          fontSize: splitLayout ? 16 : 19,
          height: 1.85,
          color: p.textSecondary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final s = c.snapshot;
        final lyrics = c.currentLyrics;
        final pos = s.positionSec;

        var activeIdx = -1;
        if (lyrics != null && lyrics.synced) {
          for (var i = 0; i < lyrics.lines.length; i++) {
            if (lyrics.lines[i].timeSecs <= pos + 0.35 + _offsetSec) {
              activeIdx = i;
            } else {
              break;
            }
          }
        }

        final bands = List<double>.generate(
          10,
          (i) => i < s.eqBands.length ? s.eqBands[i].toDouble() : 0.0,
        );

        return Material(
          color: p.canvas,
          child: Container(
            color: p.canvas,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onPanStart: (_) {
                    if (!kIsWeb && Platform.isWindows) {
                      Win32Bridge.dragWindow();
                    }
                  },
                  onDoubleTap: () {
                    if (!kIsWeb && Platform.isWindows) {
                      Win32Bridge.toggleMaximizeWindow();
                    }
                  },
                  child: Container(
                    height: 58,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    decoration: BoxDecoration(
                      color: p.chrome.withValues(alpha: 0.72),
                      border: Border(bottom: BorderSide(color: p.border)),
                    ),
                    child: Row(
                      children: [
                        buildTrackArtwork(
                          url: s.coverArt,
                          palette: p,
                          size: 36,
                          radius: 8,
                          active: s.isPlaying,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.hasTrack ? s.title : 'Chưa chọn bài hát',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.textPrimary,
                                ),
                              ),
                              if (s.hasTrack && s.artist.isNotEmpty)
                                Text(
                                  s.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => setState(() => _offsetSec -= 0.5),
                                child: Text(
                                  '-0.5s',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Text(
                                  '${_offsetSec.toStringAsFixed(1)}s',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => setState(() => _offsetSec += 0.5),
                                child: Text(
                                  '+0.5s',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => c.setEq10Bands(
                            enabled: s.eqEnabled,
                            gains: bands,
                            vocalCut: !s.vocalCut,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: s.vocalCut
                                  ? p.accent.withValues(alpha: 0.18)
                                  : p.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: s.vocalCut ? p.accent : p.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.volume_off_rounded,
                                  size: 13,
                                  color: s.vocalCut
                                      ? p.accent
                                      : p.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'TÁCH GIỌNG CA SĨ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: s.vocalCut
                                        ? p.accent
                                        : p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: p.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: p.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.mic_rounded,
                                size: 13,
                                color: p.accent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'KARAOKE',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Đóng Karaoke',
                          onPressed: c.closeKaraokeOverlay,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(32, 32),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 19,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 860) {
                        return Row(
                          children: [
                            Expanded(flex: 5, child: _buildMediaPanel(c, p)),
                            Expanded(
                              flex: 6,
                              child: Container(
                                margin: const EdgeInsets.fromLTRB(
                                  10,
                                  24,
                                  28,
                                  24,
                                ),
                                decoration: BoxDecoration(
                                  color: p.surface.withValues(alpha: 0.52),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: p.border),
                                ),
                                child: _buildLyricsPanel(
                                  c,
                                  p,
                                  activeIdx,
                                  splitLayout: true,
                                ),
                              ),
                            ),
                          ],
                        );
                      }
                      return _buildLyricsPanel(c, p, activeIdx);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
