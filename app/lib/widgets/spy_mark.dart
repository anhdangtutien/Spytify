import 'dart:math' as math;
import 'dart:typed_data';

import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Logo Spytify một màu: mũ và kính nét liền, vạt áo tan dần thành hạt pixel.
///
/// Hạt được tính theo điểm ảnh thật của màn hình nên luôn sắc nét. Từ 20 điểm
/// ảnh trở xuống không đủ chỗ cho hạt, logo giữ vạt áo nét liền.
class SpyMark extends StatelessWidget {
  const SpyMark({
    super.key,
    required this.size,
    required this.color,
    this.semanticLabel,
  });

  final double size;
  final Color color;
  final String? semanticLabel;

  /// Các ô nằm trên logo khi chia nó thành lưới [columns] x [columns].
  static List<(int, int)> cells(int columns) {
    final shape = _MarkShape.of(columns * 4);
    return [
      for (var y = 0; y < columns; y++)
        for (var x = 0; x < columns; x++)
          if (shape.solid.contains(Offset(x * 4 + 2, y * 4 + 2)) ||
              shape.grains.contains(Offset(x * 4 + 1, y * 4 + 1)))
            (x, y),
    ];
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticLabel,
    image: semanticLabel != null,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _SpyMarkPainter(color, MediaQuery.devicePixelRatioOf(context)),
      ),
    ),
  );
}

class _SpyMarkPainter extends CustomPainter {
  const _SpyMarkPainter(this.color, this.ratio);

  final Color color;
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final side = (size.shortestSide * ratio).round();
    if (side <= 0) return;
    final shape = _MarkShape.of(side);
    final fill = Paint()..color = color;
    canvas.save();
    canvas.scale(1 / ratio);
    canvas.drawPath(shape.solid, fill);
    canvas.drawPath(shape.bridge, _MarkShape.bridgePaint(side)..color = color);
    canvas.drawPath(shape.grains, fill..isAntiAlias = false);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SpyMarkPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.ratio != ratio;
}

/// Hình của logo ở một cỡ, tính bằng điểm ảnh.
class _MarkShape {
  _MarkShape(this.solid, this.bridge, this.grains);

  final Path solid;
  final Path bridge;
  final Path grains;

  static final Map<int, _MarkShape> _cache = {};

  static _MarkShape of(int side) {
    if (_cache.length > 24) _cache.clear();
    return _cache.putIfAbsent(side, () => _MarkShape._build(side));
  }

  static double _scale(int side) => side * 0.9 / 1074;

  static Paint bridgePaint(int side) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = (side <= 32 ? 48 : 36) * _scale(side);

  static const _bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];

  factory _MarkShape._build(int side) {
    final s = side.toDouble();
    final k = _scale(side);
    final matrix = Float64List.fromList([
      k, 0, 0, 0, //
      0, k, 0, 0, //
      0, 0, 1, 0, //
      s * 0.48 - 584 * k, s / 2 - 581 * k, 0, 1, //
    ]);
    final hat = _hat().transform(matrix);
    final tail = _tail().transform(matrix);
    final solid = Path()
      ..addPath(hat, Offset.zero)
      ..addPath(_lenses().transform(matrix), Offset.zero);
    final bridge = _bridge().transform(matrix);
    final grains = Path();
    if (side <= 20) {
      solid.addPath(tail, Offset.zero);
      return _MarkShape(solid, bridge, grains);
    }

    final cell = side < 36
        ? 2
        : side < 100
        ? 3
        : math.max(4, (side / 40).round());
    final count = (side / cell).ceil();
    final first = (0.54 * side / cell).round();
    solid.addPath(
      Path.combine(
        PathOperation.intersect,
        tail,
        Path()..addRect(Rect.fromLTRB(0, 0, (first * cell).toDouble(), s)),
      ),
      Offset.zero,
    );

    // Vạt áo ở cỡ nhỏ chỉ dày vài điểm ảnh, nên dò rộng thêm một chút.
    final reach = 11 * k;
    bool onTail(int x, int y) {
      final c = Offset((x + 0.5) * cell, (y + 0.5) * cell);
      return tail.contains(c) ||
          tail.contains(c.translate(0, reach)) ||
          tail.contains(c.translate(0, -reach)) ||
          tail.contains(c.translate(reach, 0)) ||
          tail.contains(c.translate(-reach, 0));
    }

    bool underHat(int x, int y) => [
      0.0,
      0.5,
      1.0,
    ].any((a) => hat.contains(Offset((x + a) * cell, y * cell - 0.5)));

    for (var x = first; x < count; x++) {
      final r = ((x * cell / s - 0.54) / 0.41).clamp(0.0, 1.0);
      final grain = math.max(1, (cell * (0.92 - 0.5 * r)).round());
      for (var y = (count * 0.35).floor(); y < count; y++) {
        if (underHat(x, y)) continue;
        var edge = grain;
        if (!onTail(x, y)) {
          var near = 0.0;
          for (var j = -3; j <= 0; j++) {
            for (var i = -3; i <= 0; i++) {
              if (!onTail(x + i, y + j)) continue;
              near = math.max(near, 1 - math.sqrt(i * i + j * j) / 4.2);
            }
          }
          final limit = 0.25 + (_bayer[(y & 3) * 4 + (x & 3)] + 0.5) / 20;
          if (near * (0.25 + r) * 1.35 <= limit) continue;
          edge = math.max(1, cell > 2 ? grain - 1 : grain);
        }
        grains.addRect(
          Rect.fromLTWH(
            (x * cell).toDouble(),
            (y * cell).toDouble(),
            edge.toDouble(),
            edge.toDouble(),
          ),
        );
      }
    }
    return _MarkShape(solid, bridge, grains);
  }

  // Nét gốc của logo, cùng tọa độ với bản SVG.
  static Path _hat() => Path()
    ..moveTo(76, 489)
    ..cubicTo(110, 466, 192, 458, 258, 476)
    ..cubicTo(245, 462, 222, 455, 195, 453)
    ..cubicTo(262, 425, 296, 370, 296, 290)
    ..cubicTo(296, 230, 284, 200, 284, 150)
    ..cubicTo(284, 100, 325, 74, 385, 74)
    ..cubicTo(430, 74, 470, 82, 508, 97)
    ..cubicTo(485, 113, 458, 123, 430, 131)
    ..cubicTo(480, 129, 525, 112, 565, 82)
    ..cubicTo(600, 56, 635, 44, 668, 44)
    ..cubicTo(695, 44, 706, 54, 713, 78)
    ..lineTo(786, 349)
    ..cubicTo(850, 346, 920, 356, 934, 393)
    ..cubicTo(820, 384, 720, 402, 620, 444)
    ..cubicTo(510, 490, 400, 536, 260, 536)
    ..cubicTo(180, 536, 120, 516, 76, 489)
    ..close();

  static Path _tail() => Path()
    ..moveTo(163, 813)
    ..cubicTo(260, 832, 350, 841, 450, 841)
    ..cubicTo(620, 841, 750, 800, 810, 723)
    ..cubicTo(855, 665, 870, 600, 934, 521)
    ..cubicTo(900, 500, 865, 490, 826, 479)
    ..cubicTo(930, 464, 1010, 476, 1092, 539)
    ..cubicTo(1020, 562, 975, 598, 940, 655)
    ..cubicTo(905, 712, 885, 770, 850, 818)
    ..cubicTo(800, 885, 660, 934, 460, 934)
    ..cubicTo(415, 934, 370, 933, 328, 929)
    ..lineTo(300, 1118)
    ..close();

  static Path _lenses() => Path()
    ..addOval(const Rect.fromLTRB(224, 582, 404, 798))
    ..addOval(const Rect.fromLTRB(464, 531, 644, 747));

  static Path _bridge() => Path()
    ..moveTo(385, 655)
    ..cubicTo(405, 632, 450, 626, 480, 650);
}
