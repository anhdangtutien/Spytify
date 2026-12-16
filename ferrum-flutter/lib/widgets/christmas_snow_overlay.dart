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
  double _pileLevel = 1.0;

  bool get _isBarExpanded =>
      widget.controller.snapshot.hasTrack || widget.controller.playerBarOpen;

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
    widget.controller.addListener(_syncTicker);
    _syncTicker();
  }

  bool get _shouldAnimate {
    final c = widget.controller;
    return c.palette.isChristmas && c.snowEnabled && c.isAppVisible;
  }

  void _syncTicker() {
    if (!mounted) return;
    final barExpanded = _isBarExpanded;
    if (barExpanded != _lastBarOpen) {
      _lastBarOpen = barExpanded;
      if (widget.controller.snowMeltEnabled) {
        _pileLevel = 0.15;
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
      _pileLevel = (_pileLevel + dt * 0.12).clamp(0.15, 1.0);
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
          barLedgeOffset: (c.snapshot.hasTrack || c.playerBarOpen)
              ? 52.0
              : 28.0,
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

    // Subtle snowdrift along the bottom edge (melts & re-accumulates smoothly)
    final factor = meltEnabled ? pileLevel.clamp(0.15, 1.0) : 1.0;
    final driftHeight = 9.0 * factor;
    final driftPaint = Paint()
      ..color = baseColor.withValues(alpha: 0.24 * factor);
    final path = Path()..moveTo(0, size.height);
    const segments = 16;
    for (var i = 0; i <= segments; i++) {
      final px = (size.width / segments) * i;
      final wave = math.sin(i * 0.9) * (driftHeight * 0.45);
      path.lineTo(px, size.height - driftHeight + wave);
    }
    path.lineTo(size.width, size.height);
    path.close();
    canvas.drawPath(path, driftPaint);

    // Snow accumulated along the top ledge of the player bar / idle footer.
    final ledgeY = size.height - barLedgeOffset;
    if (ledgeY > 8 && size.width > 0) {
      final ledgeHeight = 6.5 * factor;
      final ledgePaint = Paint()
        ..color = baseColor.withValues(alpha: 0.28 * factor);
      final ledgePath = Path()..moveTo(0, ledgeY);
      const ledgeSegments = 24;
      for (var i = 0; i <= ledgeSegments; i++) {
        final px = (size.width / ledgeSegments) * i;
        final wave = math.sin(i * 0.8 + 0.6) * (ledgeHeight * 0.42);
        ledgePath.lineTo(px, ledgeY - ledgeHeight + wave);
      }
      ledgePath
        ..lineTo(size.width, ledgeY)
        ..close();
      canvas.drawPath(ledgePath, ledgePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => true;
}
