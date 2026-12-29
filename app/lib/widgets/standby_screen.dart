import 'dart:async';
import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/liquid_backdrop.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart' show SpySeekBar;
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/theater_modal.dart';

/// Màn hình chờ toàn màn hình, có hai mức:
/// - Đầy đủ: nền sóng của app, đồng hồ, lời bài hát cỡ lớn và khung điều khiển.
/// - Tối giản: nền đen tuyệt đối, đồng hồ bằng chấm và một hàng bài hát, để màn
///   hình OLED đỡ tốn pin.
class SpyStandbyScreen extends StatefulWidget {
  const SpyStandbyScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpyStandbyScreen> createState() => _SpyStandbyScreenState();
}

class _SpyStandbyScreenState extends State<SpyStandbyScreen> {
  late DateTime _now;
  Timer? _clockTimer;
  String _lyricsTrackId = '';
  bool _minimal = false;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _ensureLyrics();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  void _ensureLyrics() {
    final c = widget.controller;
    final id = c.snapshot.trackId;
    if (id.isNotEmpty && id != _lyricsTrackId) {
      _lyricsTrackId = id;
      if (c.currentLyrics == null && !c.lyricsLoading) {
        unawaited(c.loadLyricsForCurrentTrack());
      }
    }
  }

  String _formatDate(DateTime d) {
    const viDays = [
      'Thứ Hai',
      'Thứ Ba',
      'Thứ Tư',
      'Thứ Năm',
      'Thứ Sáu',
      'Thứ Bảy',
      'Chủ Nhật',
    ];
    const enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const enMonths = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final wd = (d.weekday - 1).clamp(0, 6);
    return tr(
      '${viDays[wd]}, ${d.day} tháng ${d.month}',
      '${enDays[wd]}, ${enMonths[(d.month - 1).clamp(0, 11)]} ${d.day}',
    );
  }

  /// Câu trước, câu đang hát và câu kế tiếp.
  (String, String, String) _activeLyrics(FerrumController c) {
    final lyrics = c.currentLyrics;
    if (lyrics == null || !lyrics.synced || lyrics.lines.isEmpty) {
      return ('', '', '');
    }
    final lines = lyrics.lines;
    final now = c.snapshot.positionSec + 0.35;
    var index = -1;
    while (index + 1 < lines.length && lines[index + 1].timeSecs <= now) {
      index++;
    }
    String at(int i) => i >= 0 && i < lines.length ? lines[i].text.trim() : '';
    return (at(index - 1), at(index), at(index + 1));
  }

  String _clock(num seconds) {
    final t = seconds.isFinite ? math.max(0, seconds.floor()) : 0;
    return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        _ensureLyrics();
        final c = widget.controller;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -320) c.closeStandby();
          },
          onDoubleTap: c.closeStandby,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 420),
            child: _minimal ? _buildMinimal(c) : _buildFull(c),
          ),
        );
      },
    );
  }

  Widget _buildFull(FerrumController c) {
    final p = c.palette;
    final (prev, current, next) = _activeLyrics(c);
    return Material(
      key: const ValueKey('standby-full'),
      color: p.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Nền sóng giống y hệt sóng đang chọn trong app.
          LiquidBackdrop(controller: c),
          SafeArea(
            minimum: const EdgeInsets.all(14),
            child: LayoutBuilder(
              builder: (context, box) {
                final roomy = box.maxHeight >= 560;
                return Column(
                  children: [
                    SizedBox(height: roomy ? box.maxHeight * 0.05 : 4),
                    Text(
                      _formatDate(_now),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    SizedBox(height: roomy ? 10 : 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _timeText,
                        maxLines: 1,
                        softWrap: false,
                        textScaler: TextScaler.noScaling,
                        style: spyDisplayStyle(
                          p,
                          size: _clockSize(box),
                          weight: FontWeight.w800,
                        ).copyWith(height: 0.96),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, space) => switch (space.maxHeight) {
                          < 72 => const SizedBox.shrink(),
                          < 200 => _buildLyrics(p, '', current, ''),
                          _ => _buildLyrics(p, prev, current, next),
                        },
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: _buildCard(c, p),
                    ),
                    if (roomy) ...[
                      const SizedBox(height: 14),
                      Text(
                        tr(
                          'Vuốt lên hoặc chạm hai lần để quay lại',
                          'Swipe up or double-tap to return',
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String get _timeText =>
      '${_now.hour}:${_now.minute.toString().padLeft(2, '0')}';

  double _clockSize(BoxConstraints box) =>
      math.min(150, math.min(box.maxWidth * 0.36, box.maxHeight * 0.24));

  Widget _buildLyrics(SpyPalette p, String prev, String current, String next) {
    if (prev.isEmpty && current.isEmpty && next.isEmpty) {
      return const SizedBox.shrink();
    }
    Widget side(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: spyDisplayStyle(p, size: 23).copyWith(color: p.textMuted),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: SizedBox(
          width: double.infinity,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: Column(
              key: ValueKey('$prev|$current|$next'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (prev.isNotEmpty) side(prev),
                if (current.isNotEmpty)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        current,
                        key: const ValueKey('standby-lyric'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: spyDisplayStyle(
                          p,
                          size: 42,
                          weight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                if (next.isNotEmpty) side(next),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cover(FerrumController c, double size, double radius) {
    final p = c.palette;
    final snap = c.snapshot;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: p.surfaceElevated,
          child: snap.hasTrack
              ? SpyCoverImage(
                  url: snap.coverArt,
                  assetPath: refArtFor(snap.title),
                  fit: BoxFit.cover,
                  fallback: _logo(p),
                )
              : _logo(p),
        ),
      ),
    );
  }

  Widget _songText(FerrumController c, Color title, Color artist) {
    final snap = c.snapshot;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          snap.hasTrack ? snap.title : 'Spytify',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: title,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          snap.hasTrack
              ? snap.artist
              : tr('Chưa phát bài hát', 'Nothing playing'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14.5, color: artist),
        ),
      ],
    );
  }

  Widget _buildCard(FerrumController c, SpyPalette p) {
    final snap = c.snapshot;
    final playing = snap.hasTrack;
    final duration = snap.durationSec.toDouble();
    final isFav = playing && c.favoriteIds.contains(snap.trackId);
    final time = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: p.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: p.dialogSurface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: p.borderStrong),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _cover(c, 60, 16),
              const SizedBox(width: 14),
              Expanded(child: _songText(c, p.textPrimary, p.textSecondary)),
              const SizedBox(width: 8),
              _button(
                icon: isFav
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                tooltip: isFav
                    ? tr('Bỏ yêu thích', 'Remove from favourites')
                    : tr('Yêu thích', 'Favourite'),
                color: isFav ? p.accent : p.textPrimary,
                background: p.textPrimary.withValues(alpha: 0.1),
                onTap: playing ? c.toggleCurrentTrackFavorite : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(_clock(snap.positionSec), style: time),
              const SizedBox(width: 10),
              Expanded(
                child: SpySeekBar(
                  palette: p,
                  progress: duration > 0
                      ? (snap.positionSec / duration).clamp(0.0, 1.0)
                      : 0,
                  durationSecs: snap.durationSec.toInt(),
                  enabled: playing && duration > 0 && !c.isLiveStream,
                  onSeek: c.seekTo,
                ),
              ),
              const SizedBox(width: 10),
              Text(_clock(duration), style: time),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _button(
                icon: Icons.nightlight_round,
                tooltip: tr('Tối giản, đỡ tốn pin', 'Minimal, saves battery'),
                color: p.textPrimary,
                onTap: () => setState(() => _minimal = true),
              ),
              _button(
                icon: Icons.skip_previous_rounded,
                tooltip: tr('Bài trước', 'Previous'),
                color: p.textPrimary,
                size: 34,
                onTap: playing ? c.prevTrack : null,
              ),
              _button(
                icon: snap.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                tooltip: snap.isPlaying
                    ? tr('Tạm dừng', 'Pause')
                    : tr('Phát', 'Play'),
                color: p.canvas,
                background: p.accent,
                extent: 64,
                size: 36,
                onTap: playing ? c.togglePause : null,
              ),
              _button(
                icon: Icons.skip_next_rounded,
                tooltip: tr('Bài tiếp theo', 'Next'),
                color: p.textPrimary,
                size: 34,
                onTap: playing ? c.nextTrack : null,
              ),
              _button(
                icon: Icons.mic_rounded,
                tooltip: tr('Lời bài hát', 'Lyrics'),
                color: p.textPrimary,
                onTap: playing ? () => showTheaterModal(context, c) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Luôn đen trắng, không theo giao diện: điểm ảnh đen trên OLED là tắt hẳn.
  Widget _buildMinimal(FerrumController c) {
    final snap = c.snapshot;
    final playing = snap.hasTrack;
    final duration = snap.durationSec.toDouble();
    const soft = Color(0xFF8C8C8C);
    // Mỗi phút dịch đồng hồ vài điểm ảnh để không lưu hình trên OLED.
    final drift = Offset(
      ((_now.minute * 7) % 9 - 4).toDouble(),
      ((_now.minute * 5) % 13 - 6).toDouble(),
    );
    return Material(
      key: const ValueKey('standby-minimal'),
      color: Colors.black,
      child: SafeArea(
        minimum: const EdgeInsets.all(26),
        child: LayoutBuilder(
          builder: (context, box) {
            final size = _clockSize(box);
            return Column(
              children: [
                Expanded(
                  child: Align(
                    alignment: const Alignment(0, -0.45),
                    child: Transform.translate(
                      offset: drift,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              label: _timeText,
                              child: CustomPaint(
                                key: const ValueKey('standby-dot-clock'),
                                size: _DotClockPainter.sizeOf(_timeText, size),
                                painter: _DotClockPainter(_timeText, size),
                              ),
                            ),
                            SizedBox(height: size * 0.22),
                            Text(
                              _formatDate(_now),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: soft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Opacity(opacity: 0.6, child: _cover(c, 52, 26)),
                          const SizedBox(width: 14),
                          Expanded(
                            child: _songText(c, const Color(0xFFD0D0D0), soft),
                          ),
                          _button(
                            icon: snap.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            tooltip: snap.isPlaying
                                ? tr('Tạm dừng', 'Pause')
                                : tr('Phát', 'Play'),
                            color: Colors.white,
                            size: 30,
                            onTap: playing ? c.togglePause : null,
                          ),
                          _button(
                            icon: Icons.skip_next_rounded,
                            tooltip: tr('Bài tiếp theo', 'Next'),
                            color: Colors.white,
                            size: 30,
                            onTap: playing ? c.nextTrack : null,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      LinearProgressIndicator(
                        value: duration > 0
                            ? (snap.positionSec / duration).clamp(0.0, 1.0)
                            : 0,
                        minHeight: 3,
                        color: const Color(0xFFD0D0D0),
                        backgroundColor: const Color(0xFF2A2A2A),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _button(
                            icon: Icons.wb_sunny_outlined,
                            tooltip: tr('Bản đầy đủ', 'Full view'),
                            color: soft,
                            size: 20,
                            onTap: () => setState(() => _minimal = false),
                          ),
                          Expanded(
                            child: Text(
                              tr('Chạm hai lần để mở', 'Double-tap to open'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 14, color: soft),
                            ),
                          ),
                          const SizedBox(width: 44),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _logo(SpyPalette p) =>
      Center(child: SpyIcon('spytify_mark', size: 28, color: p.textMuted));

  Widget _button({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback? onTap,
    Color background = Colors.transparent,
    double extent = 44,
    double size = 23,
  }) => Material(
    color: background,
    shape: const CircleBorder(),
    clipBehavior: Clip.antiAlias,
    child: Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: extent,
          child: Icon(icon, size: size, color: color),
        ),
      ),
    ),
  );
}

/// Vẽ giờ bằng lưới ô vuông nhỏ, ô nhỏ dần về phía dưới như ảnh in chấm.
class _DotClockPainter extends CustomPainter {
  const _DotClockPainter(this.text, this.fontSize);

  final String text;
  final double fontSize;

  static TextPainter _layout(String text, double fontSize) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: kSpyDisplayFont,
        fontFamilyFallback: const [kSpyTextFont],
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        height: 1,
        color: Colors.white,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  static Size sizeOf(String text, double fontSize) {
    final painter = _layout(text, fontSize);
    final size = painter.size;
    painter.dispose();
    return size;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final cell = math.max(3.0, fontSize / 34);
    final dot = Paint()..color = Colors.white;
    canvas.saveLayer(bounds, Paint());
    for (var y = cell / 2; y < size.height; y += cell) {
      final fade = (y / size.height).clamp(0.0, 1.0);
      final side = cell * (0.88 - 0.42 * fade * fade);
      for (var x = cell / 2; x < size.width; x += cell) {
        canvas.drawRect(
          Rect.fromCenter(center: Offset(x, y), width: side, height: side),
          dot,
        );
      }
    }
    canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.dstIn);
    final painter = _layout(text, fontSize);
    painter.paint(canvas, Offset.zero);
    painter.dispose();
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(_DotClockPainter old) =>
      old.text != text || old.fontSize != fontSize;
}
