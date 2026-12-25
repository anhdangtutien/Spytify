import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:material_ui/material_ui.dart';

const Duration kGrainRevealIn = Duration(milliseconds: 340);
const Duration kGrainRevealOut = Duration(milliseconds: 170);

/// Popup kết từ hạt pixel: hạt tỏa ra từ [origin], đông thành tấm kính rồi
/// nội dung hiện lên.
class SpyGrainReveal extends StatelessWidget {
  const SpyGrainReveal({
    super.key,
    required this.animation,
    required this.grain,
    required this.front,
    required this.child,
    this.origin = Alignment.center,
  });

  final Animation<double> animation;

  /// Màu của đa số hạt.
  final Color grain;

  /// Màu của vài hạt chạy trước.
  final Color front;
  final Alignment origin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return CustomPaint(
      foregroundPainter: _RevealPainter(
        animation: animation,
        origin: origin,
        grain: grain,
        front: front,
      ),
      child: FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0.34, 0.86, curve: Curves.easeOut),
        ),
        child: child,
      ),
    );
  }
}

/// Như [SpyGrainReveal] nhưng tự chạy một lần khi vừa hiện, dùng cho hộp thoại.
class SpyGrainEntrance extends StatefulWidget {
  const SpyGrainEntrance({
    super.key,
    required this.grain,
    required this.front,
    required this.child,
  });

  final Color grain;
  final Color front;
  final Widget child;

  @override
  State<SpyGrainEntrance> createState() => _SpyGrainEntranceState();
}

class _SpyGrainEntranceState extends State<SpyGrainEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: kGrainRevealIn,
  )..forward();

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SpyGrainReveal(
    animation: _entrance,
    grain: widget.grain,
    front: widget.front,
    child: widget.child,
  );
}

class _RevealPainter extends CustomPainter {
  _RevealPainter({
    required this.animation,
    required this.origin,
    required this.grain,
    required this.front,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Alignment origin;
  final Color grain;
  final Color front;

  static const double _cell = 8;
  static const int _sizes = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    final from = origin.alongSize(size);
    final reach = [
      Offset.zero,
      size.topRight(Offset.zero),
      size.bottomLeft(Offset.zero),
      size.bottomRight(Offset.zero),
    ].map((corner) => (corner - from).distance).reduce(math.max);

    // Gom hạt theo màu và cỡ để mỗi nhóm chỉ cần một lệnh vẽ.
    final groups = List.generate(_sizes * 2, (_) => <double>[]);
    for (var y = _cell / 2; y < size.height; y += _cell) {
      for (var x = _cell / 2; x < size.width; x += _cell) {
        final noise = _noise(x, y);
        final start =
            (Offset(x, y) - from).distance / reach * 0.42 + noise * 0.12;
        final age = (t - start) / 0.42;
        if (age <= 0 || age >= 1) continue;
        final scale = math.sin(age * math.pi);
        final step = (scale * _sizes).ceil().clamp(1, _sizes) - 1;
        final accent = age < 0.4 && noise < 0.3;
        groups[step + (accent ? _sizes : 0)]
          ..add(x)
          ..add(y);
      }
    }
    final fade = t < 0.7 ? 1.0 : (1 - t) / 0.3;
    for (final (index, points) in groups.indexed) {
      if (points.isEmpty) continue;
      final accent = index >= _sizes;
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.fromList(points),
        Paint()
          ..color = (accent ? front : grain).withValues(
            alpha: (accent ? 0.95 : 0.62) * fade,
          )
          ..strokeWidth = 2.0 + index % _sizes * 1.6
          ..isAntiAlias = false,
      );
    }
  }

  static double _noise(double x, double y) {
    final v = math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
    return v - v.floorToDouble();
  }

  @override
  bool shouldRepaint(_RevealPainter old) =>
      old.origin != origin || old.grain != grain || old.front != front;
}
