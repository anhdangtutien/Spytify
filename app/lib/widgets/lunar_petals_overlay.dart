import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

class LunarPetal {
  double x = 0;
  double y = 0;
  double dx = 0;
  double dy = 0;
  double angle = 0;
  double spin = 0;
  double sway = 0;
  double radius = 0;

  /// Sắc độ riêng của cánh, từ 0 tới 1.
  double tone = 0;

  /// Số giây còn nằm ở mép dưới; null là đang bay.
  double? rest;

  bool get landed => rest != null;
}

/// Cánh hoa rơi, đọng ở mép dưới cửa sổ rồi mờ dần. Số cánh theo bề ngang cửa
/// sổ: cánh nào mờ hết thì rơi lại từ trên.
class LunarPetals extends ChangeNotifier {
  LunarPetals({int seed = 2027}) : _rng = math.Random(seed);

  static int countFor(double width) => (width / 32).round().clamp(18, 56);

  /// Giây cuối trước khi biến mất, cánh hoa mờ dần.
  static const fade = 3.0;

  final math.Random _rng;
  final List<LunarPetal> petals = [];
  Size size = Size.zero;

  void resize(Size next) {
    if (next == size || next.isEmpty) return;
    for (final petal in petals) {
      petal.x *= next.width / size.width;
      if (petal.landed) petal.y += next.height - size.height;
    }
    final count = countFor(next.width);
    if (petals.length > count) petals.length = count;
    while (petals.length < count) {
      final petal = LunarPetal();
      _drop(petal, next);
      // Lúc mới mở, một nửa đang bay và một nửa đã đọng sẵn.
      petal.y = _rng.nextDouble() * next.height;
      if (petals.length.isOdd) _land(petal, next);
      petals.add(petal);
    }
    size = next;
  }

  void _drop(LunarPetal petal, Size area) => petal
    ..rest = null
    ..x = _rng.nextDouble() * area.width
    ..y = -12 - _rng.nextDouble() * area.height * 0.5
    ..dx = 0
    ..dy = 26 + _rng.nextDouble() * 30
    ..angle = _rng.nextDouble() * math.pi * 2
    ..spin = (_rng.nextDouble() - 0.5) * 2.4
    ..sway = _rng.nextDouble() * math.pi * 2
    ..radius = 3.6 + _rng.nextDouble() * 3
    ..tone = _rng.nextDouble();

  void _land(LunarPetal petal, Size area) => petal
    ..y = area.height - 2 - _rng.nextDouble() * 5
    ..dx = 0
    ..rest = 8 + _rng.nextDouble() * 22;

  /// Hất các cánh đã đọng quanh [x] bay lên.
  void sweep(double x, {double reach = 46}) {
    for (final petal in petals) {
      final away = petal.x - x;
      if (!petal.landed || away.abs() > reach) continue;
      petal
        ..rest = null
        ..dx = away.sign * (30 + _rng.nextDouble() * 70)
        ..dy = -(70 + _rng.nextDouble() * 80)
        ..spin = (_rng.nextDouble() - 0.5) * 9;
    }
  }

  /// Hất nhẹ vài chỗ khi thanh phát mở ra hay đổi bài.
  void shake() {
    for (var i = 0; i < 3; i++) {
      sweep(_rng.nextDouble() * size.width);
    }
  }

  void step(double dt) {
    if (size.isEmpty) return;
    for (final petal in petals) {
      final rest = petal.rest;
      if (rest != null) {
        petal.rest = rest - dt;
        if (rest - dt <= 0) _drop(petal, size);
        continue;
      }
      // Cánh bị hất lên chậm lại rồi trở về tốc độ rơi thường.
      final fall = 26 + petal.tone * 30;
      petal
        ..sway += dt * 1.7
        ..dy += (fall - petal.dy) * math.min(1, dt * 2.2)
        ..dx -= petal.dx * math.min(1, dt * 1.4)
        ..x += (petal.dx + math.sin(petal.sway) * 16) * dt
        ..y += petal.dy * dt
        ..angle += petal.spin * dt;
      if (petal.y >= size.height - 4 && petal.dy > 0) _land(petal, size);
    }
    notifyListeners();
  }
}

/// Lớp cánh hoa phủ trên app khi dùng theme Tết.
class LunarPetalsOverlay extends StatefulWidget {
  const LunarPetalsOverlay({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<LunarPetalsOverlay> createState() => _LunarPetalsOverlayState();
}

class _LunarPetalsOverlayState extends State<LunarPetalsOverlay>
    with SingleTickerProviderStateMixin {
  /// Con trỏ cách mép dưới trong khoảng này thì chạm tới cánh hoa.
  static const _reach = 60.0;

  final _petals = LunarPetals();
  late final Ticker _ticker = createTicker(_onFrame);
  Duration _last = Duration.zero;
  late bool _barOpen = _isBarOpen;
  late int _trigger = widget.controller.snowMeltTrigger;

  bool get _isBarOpen {
    final c = widget.controller;
    return (c.snapshot.hasTrack || c.playerBarOpen) && !c.playerBarHidden;
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    if (!mounted) return;
    final c = widget.controller;
    if (_isBarOpen != _barOpen || c.snowMeltTrigger != _trigger) {
      _barOpen = _isBarOpen;
      _trigger = c.snowMeltTrigger;
      if (c.snowMeltEnabled) _petals.shake();
    }
    final run =
        c.snowEnabled &&
        c.isAppVisible &&
        !MediaQuery.disableAnimationsOf(context);
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onFrame(Duration elapsed) {
    final fps = widget.controller.profile.christmasFps.clamp(24, 60);
    final ms = (elapsed - _last).inMilliseconds;
    // Bớt 1 ms để màn hình 60 Hz không bị bỏ cách một khung.
    if (ms < 1000 / fps - 1) return;
    _last = elapsed;
    _petals.step(ms.clamp(1, 100) / 1000);
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerHoverEvent &&
        event is! PointerDownEvent &&
        event is! PointerMoveEvent) {
      return;
    }
    if (!_ticker.isActive || !widget.controller.snowMeltEnabled) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final at = box.globalToLocal(event.position);
    if (at.dy >= box.size.height - _reach) _petals.sweep(at.dx);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    widget.controller.removeListener(_sync);
    _ticker.dispose();
    _petals.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    if (!widget.controller.snowEnabled) return const SizedBox.shrink();
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _PetalPainter(
          petals: _petals,
          color: p.blossom,
          shade: Color.lerp(p.blossom, p.festiveRed, 0.35)!,
          notched: p.isLight,
        ),
      ),
    );
  }
}

class _PetalPainter extends CustomPainter {
  _PetalPainter({
    required this.petals,
    required this.color,
    required this.shade,
    required this.notched,
  }) : super(repaint: petals);

  final LunarPetals petals;
  final Color color;
  final Color shade;

  /// Cánh đào có khía ở đầu, cánh mai thì tròn.
  final bool notched;

  /// Một cánh dài 2 đơn vị, cuống ở (0, 1).
  late final Path _shape = Path()
    ..moveTo(0, 1)
    ..cubicTo(-1.05, 0.35, -0.95, -0.95, -0.22, -1)
    ..lineTo(0, notched ? -0.68 : -1)
    ..lineTo(0.22, -1)
    ..cubicTo(0.95, -0.95, 1.05, 0.35, 0, 1)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    petals.resize(size);
    final paint = Paint();
    for (final petal in petals.petals) {
      final rest = petal.rest;
      final life = rest == null
          ? 1.0
          : (rest / LunarPetals.fade).clamp(0.0, 1.0);
      paint.color = Color.lerp(
        color,
        shade,
        petal.tone,
      )!.withValues(alpha: 0.86 * life);
      // Cánh lật qua lật lại khi bay, nằm bẹp khi đã đọng.
      final flat = petal.landed
          ? 0.55
          : 0.45 + 0.55 * math.cos(petal.sway).abs();
      canvas
        ..save()
        ..translate(petal.x, petal.y)
        ..rotate(petal.angle)
        ..scale(petal.radius * flat, petal.radius)
        ..drawPath(_shape, paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PetalPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.notched != notched;
}
