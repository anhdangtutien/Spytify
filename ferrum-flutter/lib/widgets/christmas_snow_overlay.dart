import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

class ChristmasSnowOverlay extends StatefulWidget {
  const ChristmasSnowOverlay({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<ChristmasSnowOverlay> createState() => _ChristmasSnowOverlayState();
}

class _ChristmasSnowOverlayState extends State<ChristmasSnowOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ticker;
  late final List<_Flake> _flakes;
  int _lastTickMs = 0;
  bool _lastBarOpen = false;
  bool _lastMiniMode = false;
  int _lastMeltTrigger = 0;
  double _pileLevel = 1.0;

  bool get _isBarExpanded =>
      (widget.controller.snapshot.hasTrack ||
          widget.controller.playerBarOpen) &&
      !widget.controller.playerBarHidden;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(202612);
    _flakes = List.generate(
      48,
      (_) => _Flake(
        x: rng.nextDouble(),
        y: rng.nextDouble(),
        radius: 1.2 + rng.nextDouble() * 2.2,
        speed: 0.04 + rng.nextDouble() * 0.08,
        drift: (rng.nextDouble() - 0.5) * 0.02,
        alpha: 0.35 + rng.nextDouble() * 0.45,
      ),
    );
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..addListener(_onFrame);
    _lastBarOpen = _isBarExpanded;
    _lastMiniMode = widget.controller.miniPlayerMode;
    _lastMeltTrigger = widget.controller.snowMeltTrigger;
    widget.controller.addListener(_syncTicker);
    _syncTicker();
  }

  bool get _shouldAnimate {
    final c = widget.controller;
    return c.palette.isChristmas && c.snowEnabled && c.isAppVisible;
  }

  void _syncTicker() {
    if (!mounted) return;
    final c = widget.controller;
    final barExpanded = _isBarExpanded;
    if (barExpanded != _lastBarOpen ||
        c.miniPlayerMode != _lastMiniMode ||
        c.snowMeltTrigger != _lastMeltTrigger) {
      _lastBarOpen = barExpanded;
      _lastMiniMode = c.miniPlayerMode;
      _lastMeltTrigger = c.snowMeltTrigger;
      if (c.snowMeltEnabled) {
        _pileLevel = 0.0;
      }
    }
    if (_shouldAnimate) {
      if (!_ticker.isAnimating) {
        _lastTickMs = DateTime.now().millisecondsSinceEpoch;
        _ticker.repeat();
      }
    } else if (_ticker.isAnimating) {
      _ticker.stop();
    }
    setState(() {});
  }

  void _onFrame() {
    if (!_shouldAnimate) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final fps = widget.controller.profile.christmasFps.clamp(24, 60);
    final minStepMs = (1000 / fps).round();
    if (now - _lastTickMs < minStepMs) return;
    final dt = ((now - _lastTickMs).clamp(1, 100)) / 1000.0;
    _lastTickMs = now;

    if (widget.controller.snowMeltEnabled) {
      if (widget.controller.playerBarHovered) {
        _pileLevel = (_pileLevel - dt * 2.4).clamp(0.0, 1.0);
      } else {
        _pileLevel = (_pileLevel + dt * 0.09).clamp(0.0, 1.0);
      }
    } else {
      _pileLevel = 1.0;
    }

    for (final f in _flakes) {
      f.y = (f.y + f.speed * dt) % 1.0;
      f.x = (f.x + f.drift * dt + 1.0) % 1.0;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncTicker);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (!c.palette.isChristmas || !c.snowEnabled) {
      return const SizedBox.shrink();
    }
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _SnowPainter(
          flakes: _flakes,
          meltEnabled: c.snowMeltEnabled,
          pileLevel: _pileLevel,
          isLight: c.palette.isLight,
          barLedgeOffset: _isBarExpanded
              ? (c.miniPlayerMode ? 54.0 : 52.0)
              : 32.0,
        ),
      ),
    );
  }
}

class _Flake {
  _Flake({
    required this.x,
    required this.y,
    required this.radius,
    required this.speed,
    required this.drift,
    required this.alpha,
  });

  double x;
  double y;
  final double radius;
  final double speed;
  final double drift;
  final double alpha;
}

class _SnowPainter extends CustomPainter {
  _SnowPainter({
    required this.flakes,
    required this.meltEnabled,
    required this.pileLevel,
    required this.isLight,
    required this.barLedgeOffset,
  });

  final List<_Flake> flakes;
  final bool meltEnabled;
  final double pileLevel;
  final bool isLight;
  final double barLedgeOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final baseColor = isLight ? const Color(0xFF6082A6) : Colors.white;
    final paint = Paint()..style = PaintingStyle.fill;
    for (final f in flakes) {
      paint.color = baseColor.withValues(alpha: f.alpha);
      canvas.drawCircle(
        Offset(f.x * size.width, f.y * size.height),
        f.radius,
        paint,
      );
    }

    // Lush multi-mound snowbanks resting directly on top of the player bar / idle footer.
    final factor = meltEnabled ? pileLevel.clamp(0.0, 1.0) : 1.0;
    final ledgeY = size.height - barLedgeOffset;
    if (factor > 0.01 && ledgeY > 12 && size.width > 0) {
      // Back translucent drift layer for depth
      final backPath = Path()..moveTo(0, ledgeY + 1);
      final backMax = 15.0 * factor;
      const backCount = 9;
      final backW = size.width / backCount;
      for (var i = 0; i < backCount; i++) {
        final x0 = i * backW;
        final x1 = x0 + backW;
        final h = backMax * (0.48 + 0.52 * ((math.sin(i * 2.1 + 0.4) + 1) / 2));
        backPath.quadraticBezierTo((x0 + x1) / 2, ledgeY - h * 1.45, x1, ledgeY - h * 0.22);
      }
      backPath
        ..lineTo(size.width, ledgeY + 1)
        ..close();
      final backPaint = Paint()
        ..color = (isLight ? const Color(0xFF93C5FD) : Colors.white)
            .withValues(alpha: (isLight ? 0.32 : 0.38) * factor);
      canvas.drawPath(backPath, backPaint);

      // Primary frosted snow mounds sitting along the top seam of PlayerBar
      final frontPath = Path()..moveTo(0, ledgeY + 1.5);
      final crestPath = Path();
      final frontMax = 12.5 * factor;
      const moundCount = 13;
      final moundW = size.width / moundCount;
      for (var i = 0; i < moundCount; i++) {
        final x0 = i * moundW;
        final x1 = x0 + moundW;
        final cx = (x0 + x1) / 2;
        final peak = frontMax * (0.42 + 0.58 * ((math.cos(i * 1.73 + 0.8) + 1) / 2));
        final endDip = (i == moundCount - 1) ? 0.0 : peak * 0.16;
        if (i == 0) {
          frontPath.lineTo(0, ledgeY - peak * 0.25);
          crestPath.moveTo(0, ledgeY - peak * 0.25);
        }
        frontPath.quadraticBezierTo(cx, ledgeY - peak * 1.55, x1, ledgeY - endDip);
        crestPath.quadraticBezierTo(cx, ledgeY - peak * 1.55, x1, ledgeY - endDip);
      }
      frontPath
        ..lineTo(size.width, ledgeY + 1.5)
        ..close();

      final snowShader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isLight
            ? [
                const Color(0xFFF0F9FF).withValues(alpha: 0.94 * factor),
                const Color(0xFF93C5FD).withValues(alpha: 0.62 * factor),
              ]
            : [
                Colors.white.withValues(alpha: 0.92 * factor),
                const Color(0xFFDBEAFE).withValues(alpha: 0.68 * factor),
              ],
      ).createShader(Rect.fromLTWH(0, ledgeY - frontMax * 1.6, size.width, frontMax * 1.8));
      canvas.drawPath(frontPath, Paint()..shader = snowShader);

      // Soft highlight rim along mound crests
      canvas.drawPath(
        crestPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Colors.white.withValues(alpha: 0.85 * factor),
      );

      // Subtle cool shadow on the seam where snow meets the bar
      canvas.drawRect(
        Rect.fromLTWH(0, ledgeY, size.width, 2.5),
        Paint()
          ..color = (isLight ? const Color(0xFF3B82F6) : Colors.black)
              .withValues(alpha: 0.16 * factor),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => true;
}
