import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_mark.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Màn hình mở app: hạt pixel bay vào kết thành logo trong lúc app tải dữ liệu
/// phía sau.
///
/// Hiện ít nhất [_shortest] để không chỉ lóe lên. Tải lâu hơn thì chờ thêm,
/// nhưng quá [_longest] vẫn vào app. Bấm hoặc nhấn phím bất kỳ để bỏ qua.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.controller,
    required this.onDone,
  });

  final FerrumController controller;
  final VoidCallback onDone;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const _shortest = Duration(milliseconds: 1500);
  static const _longest = Duration(seconds: 5);

  late bool _visible =
      widget.controller.isBootstrapping ||
      (widget.controller.rustReady && !widget.controller.splashDone);
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: _longest,
  );
  late final AnimationController _leave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void initState() {
    super.initState();
    if (!_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onDone());
      return;
    }
    _clock.addListener(_check);
    if (widget.controller.rustReady) {
      // Trên máy thật, chờ khung hình đầu tiên hiện cửa sổ xong mới bắt đầu
      // đồng hồ để tránh thời gian khởi tạo GPU/font làm nhảy qua hiệu ứng tụ hạt.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_visible) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _visible && !_clock.isAnimating && !_leave.isAnimating) {
            _clock.forward();
          }
        });
      });
    } else {
      _clock.forward();
    }
    _leave.addStatusListener((status) {
      if (!status.isCompleted || !mounted) return;
      setState(() => _visible = false);
      widget.onDone();
    });
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  bool _onKey(KeyEvent event) {
    if (!_visible || event is! KeyDownEvent) return false;
    _skip();
    return true;
  }

  void _check() {
    final shown = _clock.duration! * _clock.value;
    if (_clock.isCompleted ||
        (shown >= _shortest && !widget.controller.isBootstrapping)) {
      _skip();
    }
  }

  void _skip() {
    if (_leave.isAnimating || _leave.isCompleted) return;
    _clock.stop();
    _leave.forward();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _clock.dispose();
    _leave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final c = widget.controller;
    final p = c.palette;
    final still = MediaQuery.disableAnimationsOf(context);
    final side = math.min(MediaQuery.sizeOf(context).shortestSide * 0.4, 260.0);
    final gather = CurvedAnimation(
      parent: _clock,
      // 0,9 giây đầu trên tổng 5 giây.
      curve: const Interval(0, 0.18),
    );
    return Positioned.fill(
      child: FadeTransition(
        opacity: ReverseAnimation(
          CurvedAnimation(parent: _leave, curve: Curves.easeOut),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _skip,
          child: ColoredBox(
            color: p.canvas,
            child: Stack(
              fit: StackFit.expand,
              children: [
                SpyGrainWave(controller: c),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: side,
                        child: still
                            ? SpyMark(size: side, color: p.textPrimary)
                            : _GatheringMark(
                                gather: gather,
                                size: side,
                                color: p.textPrimary,
                                front: p.accent,
                              ),
                      ),
                      const SizedBox(height: 20),
                      FadeTransition(
                        opacity: still
                            ? kAlwaysCompleteAnimation
                            : CurvedAnimation(
                                parent: gather,
                                curve: const Interval(0.55, 1),
                              ),
                        child: Text(
                          'Spytify',
                          style: spyDisplayStyle(p, size: 48),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hạt bay vào từ phía vạt áo, đông lại rồi nhường chỗ cho logo nét liền.
class _GatheringMark extends StatelessWidget {
  const _GatheringMark({
    required this.gather,
    required this.size,
    required this.color,
    required this.front,
  });

  final Animation<double> gather;
  final double size;
  final Color color;
  final Color front;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _GatherPainter(
      gather,
      SpyMark.cells(44),
      columns: 44,
      color: color,
      front: front,
    ),
    child: FadeTransition(
      opacity: CurvedAnimation(parent: gather, curve: const Interval(0.78, 1)),
      child: SpyMark(size: size, color: color, semanticLabel: 'Spytify'),
    ),
  );
}

class _GatherPainter extends CustomPainter {
  _GatherPainter(
    this.gather,
    this.cells, {
    required this.columns,
    required this.color,
    required this.front,
  }) : super(repaint: gather);

  final Animation<double> gather;
  final List<(int, int)> cells;
  final int columns;
  final Color color;
  final Color front;

  @override
  void paint(Canvas canvas, Size size) {
    final t = gather.value;
    if (t >= 1) return;
    final cell = size.width / columns;
    // Logo thật hiện lên thì hạt mờ đi, tránh viền răng cưa còn sót.
    final fade = 1 - ((t - 0.84) / 0.16).clamp(0.0, 1.0);
    for (final (x, y) in cells) {
      final noise = (((x * 73856093) ^ (y * 19349663)) & 255) / 255;
      final delay = 0.34 * (1 - x / columns) * 0.6 + noise * 0.16;
      final local = ((t - delay) / 0.5).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final settle = Curves.easeOutCubic.transform(local);
      final away = 1 - settle;
      final at = Offset(
        (x + away * (16 + noise * 26)) * cell,
        (y + away * (noise - 0.5) * 30) * cell,
      );
      final edge = cell * (0.4 + 0.52 * settle);
      canvas.drawRect(
        at & Size.square(edge),
        Paint()
          ..isAntiAlias = false
          ..color = (noise > 0.88 && away > 0.02 ? front : color).withValues(
            alpha: settle * fade,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GatherPainter oldDelegate) =>
      oldDelegate.gather != gather ||
      oldDelegate.color != color ||
      oldDelegate.front != front;
}
