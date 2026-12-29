import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/karaoke_controls.dart';
import 'package:spytify_ferrum/widgets/karaoke_lyrics.dart';
import 'package:spytify_ferrum/widgets/song_color_field.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:webview_windows/webview_windows.dart';

/// Trình phát toàn màn hình trên điện thoại, hỗ trợ chuyển đổi giữa
/// chế độ Karaoke (lời chạy) và Canvas toàn màn hình kiểu Spotify.
Future<void> showTheaterModal(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  barrierColor: controller.palette.canvas,
  builder: (_) => _TheaterDialog(controller: controller),
);

class _TheaterDialog extends StatefulWidget {
  const _TheaterDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_TheaterDialog> createState() => _TheaterDialogState();
}

class _TheaterDialogState extends State<_TheaterDialog> {
  double _offsetSec = 0;
  bool _canvasMode = false;
  late String _trackId = widget.controller.snapshot.trackId;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final id = widget.controller.snapshot.trackId;
    if (!mounted || id == _trackId) return;
    setState(() {
      _trackId = id;
      _offsetSec = 0;
    });
  }

  /// Công tắc hiện sẵn cả hai chế độ, chế độ đang xem được tô đặc.
  Widget _modeSwitch(SpyPalette p) {
    final strong = _canvasMode ? Colors.white : p.textPrimary;
    final onStrong = _canvasMode ? Colors.black : p.canvas;
    Widget side(String label, IconData icon, bool canvas) {
      final on = canvas == _canvasMode;
      final color = on ? onStrong : strong;
      return Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? strong : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => setState(() => _canvasMode = canvas),
            child: SizedBox(
              height: 40,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: color),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final inner = Padding(
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          side('Canvas', Icons.auto_awesome_motion_rounded, true),
          side('Karaoke', Icons.lyrics_outlined, false),
        ],
      ),
    );
    if (p.isLiquidGlass && !_canvasMode) {
      return SpyGlassPill(palette: p, radius: 999, child: inner);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _canvasMode
            ? Colors.black.withValues(alpha: 0.42)
            : p.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: _canvasMode ? Colors.white.withValues(alpha: 0.24) : p.border,
        ),
      ),
      child: inner,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final p = c.palette;
        final s = c.snapshot;
        // Máy thấp thì thu bìa lại để lời còn chỗ.
        final cover = (MediaQuery.sizeOf(context).height * 0.2).clamp(
          96.0,
          220.0,
        );
        return Dialog(
          insetPadding: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(),
          backgroundColor: _canvasMode ? Colors.black : p.canvas,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                child: _canvasMode
                    ? _SpotifyCanvasBackdrop(
                        key: ValueKey('canvas-${s.trackId}-${s.coverArt ?? ''}'),
                        controller: c,
                      )
                    : (p.isGlass
                          ? IgnorePointer(
                              key: const ValueKey('grain-backdrop'),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (p.isLiquidGlass)
                                    SongColorField(controller: c),
                                  SpyGrainWave(controller: c, prominent: true),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('plain-backdrop'),
                            )),
              ),
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              KaraokeBackButton(
                                controller: c,
                                size: 48,
                                tooltip: tr('Đóng', 'Close'),
                                onTap: () {
                                  final nav = Navigator.of(context);
                                  if (nav.canPop()) nav.pop();
                                },
                              ),
                              const Spacer(),
                              _modeSwitch(p),
                            ],
                          ),
                          if (!_canvasMode) ...[
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: KaraokeTitle(controller: c),
                            ),
                          ],
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 280),
                              child: _canvasMode
                                  ? _CanvasForeground(
                                      key: const ValueKey('canvas-fg'),
                                      controller: c,
                                      onSwitchToKaraoke: () =>
                                          setState(() => _canvasMode = false),
                                    )
                                  : Column(
                                      key: const ValueKey('karaoke-fg'),
                                      children: [
                                        const SizedBox(height: 12),
                                        GestureDetector(
                                          onTap: () => setState(
                                            () => _canvasMode = true,
                                          ),
                                          child: SpyGrainCover(
                                            controller: c,
                                            url: s.coverArt,
                                            assetPath:
                                                refArtFor(s.title) ??
                                                refArtFor(s.artist),
                                            size: cover,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Expanded(
                                          child: KaraokeLyrics(
                                            controller: c,
                                            offsetSec: _offsetSec,
                                            lineSize: 48,
                                            sideSize: 22,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildPanel(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPanel() {
    final c = widget.controller;
    final p = c.palette;
    final s = c.snapshot;
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 36,
      rim: 6,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KaraokeProgress(controller: c),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Trộn bài', 'Shuffle'),
                  icon: Icons.shuffle_rounded,
                  size: 22,
                  active: s.shuffle,
                  onTap: c.toggleShuffle,
                ),
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Bài trước', 'Previous'),
                  icon: Icons.skip_previous_rounded,
                  size: 30,
                  onTap: c.prevTrack,
                ),
                KaraokePlayButton(controller: c, size: 60),
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Bài tiếp', 'Next'),
                  icon: Icons.skip_next_rounded,
                  size: 30,
                  onTap: c.nextTrack,
                ),
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Chế độ lặp', 'Repeat'),
                  icon: s.repeatMode == 'one'
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 22,
                  active: s.repeatMode != 'off',
                  onTap: c.cycleRepeatMode,
                ),
              ],
            ),
            if (!_canvasMode) ...[
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    KaraokeVocalToggle(
                      controller: c,
                      label: tr('Tách giọng', 'No vocals'),
                    ),
                    const SizedBox(width: 10),
                    KaraokeOffsetStepper(
                      palette: p,
                      value: _offsetSec,
                      showPrefix: false,
                      onChanged: (v) => setState(() => _offsetSec = v),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Nền Canvas toàn màn hình kiểu Spotify: ảnh bìa chuyển động chậm Ken Burns,
/// vầng sáng nhịp theo âm trầm (bass) và lớp chuyển tối mượt ở hai đầu.
class _SpotifyCanvasBackdrop extends StatefulWidget {
  const _SpotifyCanvasBackdrop({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<_SpotifyCanvasBackdrop> createState() => _SpotifyCanvasBackdropState();
}

class _SpotifyCanvasBackdropState extends State<_SpotifyCanvasBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  );

  @override
  void initState() {
    super.initState();
    _syncAnimation();
    widget.controller.addListener(_syncAnimation);
  }

  @override
  void didUpdateWidget(covariant _SpotifyCanvasBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final c = widget.controller;
    final shouldRun = c.snapshot.isPlaying && !c.profile.lowPowerEffects;
    if (shouldRun) {
      if (!_motion.isAnimating) _motion.repeat(reverse: true);
    } else {
      if (_motion.isAnimating) _motion.stop();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncAnimation);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final s = c.snapshot;
    final spec = s.spectrumLevels;
    double bass = 0;
    if (spec.isNotEmpty) {
      final count = math.min(5, spec.length);
      for (var i = 0; i < count; i++) {
        bass += spec[i].clamp(0.0, 1.0);
      }
      bass /= count;
    }
    final ytVideoId = c.profile.lowPowerEffects
        ? null
        : (YoutubeVideoResolver.extractVideoId(s.path) ??
              YoutubeVideoResolver.extractVideoId(s.trackId));

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _motion,
            builder: (context, child) {
              final t = Curves.easeInOutSine.transform(_motion.value);
              final scale = 1.08 + 0.12 * t + bass * 0.04;
              final dx = (t - 0.5) * 28.0;
              final dy = math.sin(t * math.pi) * -18.0;
              return Transform.translate(
                offset: Offset(dx, dy),
                child: Transform.scale(scale: scale, child: child),
              );
            },
            child: SpyCoverImage(
              url: s.coverArt,
              assetPath: refArtFor(s.title) ?? refArtFor(s.artist),
              fit: BoxFit.cover,
              fallback: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      p.accent.withValues(alpha: 0.45),
                      const Color(0xFF0A0B10),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (ytVideoId != null)
            _CanvasYouTubeVideoLayer(
              key: ValueKey('canvas-yt-$ytVideoId'),
              controller: c,
              videoId: ytVideoId,
            ),
          // Vầng sáng phản ứng theo nhịp bass.
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.15),
                radius: 0.95 + bass * 0.25,
                colors: [
                  p.accent.withValues(alpha: 0.08 + bass * 0.16),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          // Lớp phủ tối trên/dưới để thanh điều khiển và tên bài luôn rõ nét.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.22, 0.58, 1.0],
                colors: [
                  Color(0x99000000),
                  Color(0x1A000000),
                  Color(0x33000000),
                  Color(0xDD000000),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lớp video YouTube không tiếng chạy nền cho Canvas (Windows dùng WebView2
/// qua YoutubeEmbedServer; iOS/Android dùng native AVPlayer/MediaPlayer phát
/// MP4 trực tiếp). Nếu chưa tải xong hoặc lỗi thì giữ nền ảnh động phía dưới.
class _CanvasYouTubeVideoLayer extends StatefulWidget {
  const _CanvasYouTubeVideoLayer({
    super.key,
    required this.controller,
    required this.videoId,
  });

  final FerrumController controller;
  final String videoId;

  @override
  State<_CanvasYouTubeVideoLayer> createState() =>
      _CanvasYouTubeVideoLayerState();
}

class _CanvasYouTubeVideoLayerState extends State<_CanvasYouTubeVideoLayer> {
  static const MethodChannel _platformChannel = MethodChannel(
    'spytify/platform',
  );

  WebviewController? _webview;
  StreamSubscription<dynamic>? _webMsgSub;
  Timer? _syncTimer;
  bool _ready = false;
  String? _mobileMp4Url;
  bool _lastPlaying = false;

  @override
  void initState() {
    super.initState();
    _lastPlaying = widget.controller.snapshot.isPlaying;
    widget.controller.addListener(_onPlaybackChanged);
    if (!kIsWeb && Platform.isWindows && widget.controller.rustReady) {
      unawaited(_initWindowsWebview());
    } else if (!kIsWeb &&
        (Platform.isIOS || Platform.isAndroid) &&
        widget.controller.rustReady) {
      unawaited(_resolveMobileMp4());
    }
  }

  Future<void> _initWindowsWebview() async {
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
          onSeekDelta: (_) {},
          onTogglePause: () {},
          onReady: () {
            if (!mounted) return;
            setState(() => _ready = true);
            _syncWindowsVideo(allowSeek: true);
          },
        );
      });
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: widget.videoId,
        startSec: widget.controller.snapshot.positionSec.round(),
        muted: true,
        showControls: false,
      );
      if (!mounted) return;
      await wv.loadUrl(url);
      _syncTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _syncWindowsVideo(allowSeek: false),
      );
    } catch (_) {
      // Fallback mượt về nền ảnh Ken Burns.
    }
  }

  Future<void> _resolveMobileMp4() async {
    final url = await YoutubeVideoResolver.resolveMp4DownloadUrl(
      widget.videoId,
      maxHeight: 480,
    );
    if (!mounted || url == null || url.isEmpty) return;
    setState(() {
      _mobileMp4Url = url;
      _ready = true;
    });
  }

  void _onPlaybackChanged() {
    final playing = widget.controller.snapshot.isPlaying;
    if (playing == _lastPlaying) return;
    _lastPlaying = playing;
    if (!kIsWeb && Platform.isWindows) {
      _syncWindowsVideo(allowSeek: false);
    } else if (!kIsWeb &&
        (Platform.isIOS || Platform.isAndroid) &&
        _mobileMp4Url != null) {
      unawaited(
        _platformChannel
            .invokeMethod<void>('canvasVideoSync', {
              'playing': playing,
              'position': widget.controller.snapshot.positionSec,
            })
            .catchError((Object _) {}),
      );
    }
  }

  void _syncWindowsVideo({required bool allowSeek}) {
    final wv = _webview;
    if (wv == null || !_ready) return;
    final s = widget.controller.snapshot;
    final js =
        'window.__ferrumSync && window.__ferrumSync('
        '${s.isPlaying ? 'true' : 'false'}, '
        '${s.positionSec.toStringAsFixed(2)}, '
        '${allowSeek ? 'true' : 'false'}, '
        '${s.speed.toStringAsFixed(2)});';
    unawaited(wv.executeScript(js).catchError((Object _) {}));
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onPlaybackChanged);
    _syncTimer?.cancel();
    unawaited(_webMsgSub?.cancel());
    final wv = _webview;
    _webview = null;
    if (wv != null) unawaited(wv.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget? video;
    if (!kIsWeb && Platform.isWindows && _webview != null) {
      video = Webview(_webview!);
    } else if (!kIsWeb && Platform.isIOS && _mobileMp4Url != null) {
      video = UiKitView(
        viewType: 'spytify/canvas_video',
        creationParams: {
          'url': _mobileMp4Url!,
          'startSec': widget.controller.snapshot.positionSec,
          'playing': widget.controller.snapshot.isPlaying,
        },
        creationParamsCodec: const StandardMessageCodec(),
      );
    } else if (!kIsWeb && Platform.isAndroid && _mobileMp4Url != null) {
      video = AndroidView(
        viewType: 'spytify/canvas_video',
        creationParams: {
          'url': _mobileMp4Url!,
          'startSec': widget.controller.snapshot.positionSec,
          'playing': widget.controller.snapshot.isPlaying,
        },
        creationParamsCodec: const StandardMessageCodec(),
      );
    }
    if (video == null) return const SizedBox.shrink();
    return AnimatedOpacity(
      opacity: _ready ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 350),
      child: SizedBox.expand(child: video),
    );
  }
}

/// Lớp nổi ở chế độ Canvas: chừa khoảng thoáng ngắm hình nền, đặt tên bài hát
/// và lối chạm nhanh sang Karaoke ngay phía trên thanh phát.
class _CanvasForeground extends StatelessWidget {
  const _CanvasForeground({
    super.key,
    required this.controller,
    required this.onSwitchToKaraoke,
  });

  final FerrumController controller;
  final VoidCallback onSwitchToKaraoke;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final s = c.snapshot;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onSwitchToKaraoke,
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.title.isEmpty
                              ? tr('Chưa phát bài hát', 'Nothing playing')
                              : s.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: spyDisplayStyle(
                            p,
                            size: 28,
                          ).copyWith(color: Colors.white),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          c.nowPlayingCredit,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    tooltip: tr('Yêu thích', 'Like'),
                    onPressed: s.hasTrack
                        ? c.toggleCurrentTrackFavorite
                        : null,
                    iconSize: 26,
                    color: c.isCurrentTrackFavorite
                        ? p.accent
                        : Colors.white.withValues(alpha: 0.88),
                    icon: Icon(
                      c.isCurrentTrackFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
