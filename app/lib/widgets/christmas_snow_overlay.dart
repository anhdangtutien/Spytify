import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

/// Lớp tuyết đọng ở mép dưới cửa sổ, chia thành ô nhỏ để vỡ từng mảng một.
class SnowBank {
  SnowBank({int seed = 202612}) : _rng = math.Random(seed);

  /// Bề ngang mỗi ô, tính bằng pixel.
  static const cell = 4.0;

  final math.Random _rng;

  /// Độ dày từng ô: 0 là trống, 1 là đầy.
  List<double> depth = const [];

  /// Vụn tuyết đang văng ra.
  final List<SnowCrumb> crumbs = [];

  void resize(double width) {
    final count = (width / cell).ceil() + 1;
    if (count == depth.length) return;
    depth = [for (var i = 0; i < count; i++) i < depth.length ? depth[i] : 1.0];
  }

  void fill() {
    depth.fillRange(0, depth.length, 1);
    crumbs.clear();
  }

  /// Làm vỡ một mảng rộng khoảng 20 đến 44 pixel quanh [x].
  void knock(double x) {
    if (depth.isEmpty) return;
    final half = 10 + _rng.nextDouble() * 12;
    final first = ((x - half) / cell).ceil().clamp(0, depth.length - 1);
    final last = ((x + half) / cell).floor().clamp(0, depth.length - 1);
    var broken = 0.0;
    for (var i = first; i <= last; i++) {
      // Hai mép còn sót lại ít tuyết lởm chởm, giữa thì sạch.
      final edge = ((i * cell - x).abs() / half).clamp(0.0, 1.0);
      final left = edge > 0.6 ? _rng.nextDouble() * 0.55 : 0.0;
      if (depth[i] <= left) continue;
      broken += depth[i] - left;
      depth[i] = left;
    }
    // Chỗ đã trống thì không còn gì để văng ra.
    if (broken < 1.5 || crumbs.length > 40) return;
    for (var i = 0; i < 5; i++) {
      crumbs.add(
        SnowCrumb(
          x: x + (_rng.nextDouble() - 0.5) * half * 2,
          height: 4 + _rng.nextDouble() * 6,
          dx: (_rng.nextDouble() - 0.5) * 70,
          rise: 40 + _rng.nextDouble() * 60,
          radius: 1.2 + _rng.nextDouble() * 1.6,
        ),
      );
    }
  }

  /// Vỡ vài mảng nhỏ rải rác, khi thanh phát mở ra hay đổi bài.
  void shake() {
    if (depth.isEmpty) return;
    for (var i = 0; i < 4; i++) {
      knock(_rng.nextDouble() * (depth.length - 1) * cell);
    }
  }

  void step(double dt) {
    for (var i = 0; i < depth.length; i++) {
      if (depth[i] < 1) depth[i] = math.min(1, depth[i] + dt * 0.09);
    }
    for (final crumb in crumbs) {
      crumb
        ..x += crumb.dx * dt
        ..height += crumb.rise * dt
        ..rise -= 260 * dt;
    }
    crumbs.removeWhere((crumb) => crumb.height < 0);
  }
}

class SnowCrumb {
  SnowCrumb({
    required this.x,
    required this.height,
    required this.dx,
    required this.rise,
    required this.radius,
  });

  double x;

  /// Khoảng cách tới mép dưới cửa sổ.
  double height;
  final double dx;
  double rise;
  final double radius;
}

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
  int _lastMeltTrigger = 0;
  final _bank = SnowBank();

  /// Con trỏ cách mép dưới trong khoảng này thì chạm tới lớp tuyết.
  static const _reach = 100.0;
  double? _lastKnockX;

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
    _lastMeltTrigger = widget.controller.snowMeltTrigger;
    widget.controller.addListener(_syncTicker);
    _syncTicker();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  /// Mỗi đoạn ngắn con trỏ lướt qua chỉ làm vỡ mảng tuyết ngay chỗ đó.
  void _onPointer(PointerEvent event) {
    if (event is! PointerHoverEvent &&
        event is! PointerDownEvent &&
        event is! PointerMoveEvent) {
      return;
    }
    if (!_shouldAnimate || !widget.controller.snowMeltEnabled) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final at = box.globalToLocal(event.position);
    if (at.dy < box.size.height - _reach) {
      _lastKnockX = null;
      return;
    }
    final last = _lastKnockX;
    if (event is! PointerDownEvent &&
        last != null &&
        (at.dx - last).abs() < 26) {
      return;
    }
    _lastKnockX = at.dx;
    _bank
      ..resize(box.size.width)
      ..knock(at.dx);
  }

  bool get _shouldAnimate {
    final c = widget.controller;
    return c.palette.isChristmas && c.snowEnabled && c.isAppVisible;
  }

  void _syncTicker() {
    if (!mounted) return;
    final c = widget.controller;
    final barExpanded = _isBarExpanded;
    if (barExpanded != _lastBarOpen || c.snowMeltTrigger != _lastMeltTrigger) {
      _lastBarOpen = barExpanded;
      _lastMeltTrigger = c.snowMeltTrigger;
      if (c.snowMeltEnabled) {
        _bank.shake();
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

    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) _bank.resize(box.size.width);
    widget.controller.snowMeltEnabled ? _bank.step(dt) : _bank.fill();

    for (final f in _flakes) {
      f.y = (f.y + f.speed * dt) % 1.0;
      f.x = (f.x + f.drift * dt + 1.0) % 1.0;
    }
    setState(() {});
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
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
          bank: _bank,
          isLight: c.palette.isLight,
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
    required this.bank,
    required this.isLight,
  });

  final List<_Flake> flakes;
  final SnowBank bank;
  final bool isLight;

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

    final depth = bank.depth;
    final bottom = size.height;
    if (depth.isEmpty || bottom <= 12) return;

    final back = Path()..moveTo(0, bottom + 1);
    final front = Path()..moveTo(0, bottom + 1);
    final crest = Path();
    var onCrest = false;
    for (var i = 0; i < depth.length; i++) {
      final x = math.min(i * SnowBank.cell, size.width);
      final at = x / size.width;
      back.lineTo(x, bottom - _backHeight(at) * depth[i]);
      final y = bottom - _frontHeight(at) * depth[i];
      front.lineTo(x, y);
      // Viền sáng chỉ chạy trên phần còn tuyết.
      if (depth[i] < 0.08) {
        onCrest = false;
      } else if (onCrest) {
        crest.lineTo(x, y);
      } else {
        crest.moveTo(x, y);
        onCrest = true;
      }
    }
    for (final path in [back, front]) {
      path
        ..lineTo(size.width, bottom + 1)
        ..close();
    }

    canvas
      ..drawPath(
        back,
        Paint()
          ..color = (isLight ? const Color(0xFF93C5FD) : Colors.white)
              .withValues(alpha: isLight ? 0.32 : 0.38),
      )
      ..drawPath(
        front,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isLight
                ? [
                    const Color(0xFFF0F9FF).withValues(alpha: 0.94),
                    const Color(0xFF93C5FD).withValues(alpha: 0.62),
                  ]
                : [
                    Colors.white.withValues(alpha: 0.92),
                    const Color(0xFFDBEAFE).withValues(alpha: 0.68),
                  ],
          ).createShader(Rect.fromLTWH(0, bottom - 20, size.width, 22.5)),
      )
      ..drawPath(
        crest,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Colors.white.withValues(alpha: 0.85),
      );

    paint.color = baseColor.withValues(alpha: 0.9);
    for (final crumb in bank.crumbs) {
      canvas.drawCircle(
        Offset(crumb.x, bottom - crumb.height),
        crumb.radius,
        paint,
      );
    }
  }

  /// Độ cao lớp tuyết mờ phía sau tại [at], từ 0 (mép trái) tới 1.
  static double _backHeight(double at) {
    double peak(int i) =>
        15 * (0.48 + 0.52 * ((math.sin(i * 2.1 + 0.4) + 1) / 2));
    return _mound(at, 9, (i) {
      final start = i == 0 ? 0.0 : peak(i - 1) * 0.22;
      return (start, peak(i) * 1.45, peak(i) * 0.22);
    });
  }

  static double _frontHeight(double at) {
    double peak(int i) =>
        12.5 * (0.42 + 0.58 * ((math.cos(i * 1.73 + 0.8) + 1) / 2));
    return _mound(at, 13, (i) {
      final start = i == 0 ? peak(0) * 0.25 : peak(i - 1) * 0.16;
      return (start, peak(i) * 1.55, i == 12 ? 0 : peak(i) * 0.16);
    });
  }

  /// Dãy [count] ụ tuyết nối nhau; mỗi ụ là một đường cong bậc hai.
  static double _mound(
    double at,
    int count,
    (double, double, double) Function(int index) shape,
  ) {
    final index = (at * count).floor().clamp(0, count - 1);
    final t = at * count - index;
    final (start, top, end) = shape(index);
    return (1 - t) * (1 - t) * start + 2 * t * (1 - t) * top + t * t * end;
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => true;
}
