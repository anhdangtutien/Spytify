import 'dart:math' as math;

import 'package:spytify_ferrum/widgets/spy_logo_grid.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Các hình Tết của Recap, vẽ trên khung vuông 72 x 72 đơn vị để ghép thành hạt.
class RecapLunarArt {
  const RecapLunarArt({
    required this.logo,
    required this.red,
    required this.gold,
    required this.petal,
  });

  final Color logo;
  final Color red;
  final Color gold;

  /// Màu cánh hoa: mai vàng trên nền tối, đào hồng trên nền sáng.
  final Color petal;

  static const size = 72.0;

  /// Logo đội mũ cài hoa.
  void hat(Canvas canvas) {
    _logo(canvas, const Rect.fromLTWH(6, 8, 60, 60), logo);
    _twig(canvas, const Offset(47, 24), const Offset(66, 4));
    _twig(canvas, const Offset(58, 13), const Offset(68, 17));
    blossom(canvas, const Offset(48, 24), 8.6, 0.2);
    blossom(canvas, const Offset(58, 13), 6.2, 0.9);
    blossom(canvas, const Offset(37, 29.5), 5, 0.5);
    _bud(canvas, const Offset(66.5, 4), 2.4);
    _bud(canvas, const Offset(68, 17.5), 2);
    _loosePetal(canvas, const Offset(60, 62), 0.6);
    _loosePetal(canvas, const Offset(38, 66), 2.4);
  }

  /// Lồng đèn mang logo.
  void lantern(Canvas canvas) {
    final line = Paint()
      ..color = gold
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(36, 0), const Offset(36, 8), line);
    final trim = Paint()..color = gold;
    canvas.drawRRect(
      RRect.fromLTRBR(25, 7, 47, 11, const Radius.circular(1.5)),
      trim,
    );
    const body = Rect.fromLTRB(8, 12, 64, 53);
    canvas.drawOval(body, Paint()..color = red);
    final rib = Paint()
      ..color = Color.lerp(red, Colors.black, 0.34)!
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (final width in const [20.0, 40.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: body.center, width: width, height: 41),
        rib,
      );
    }
    _logo(
      canvas,
      Rect.fromCenter(center: body.center, width: 35, height: 35),
      gold,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(25, 54, 47, 58, const Radius.circular(1.5)),
      trim,
    );
    for (final (x, bottom) in const [
      (28.0, 66.0),
      (32.0, 69.0),
      (36.0, 72.0),
      (40.0, 69.0),
      (44.0, 66.0),
    ]) {
      canvas.drawLine(Offset(x, 59), Offset(x, bottom), line);
    }
  }

  /// Bao lì xì, dùng khi chưa có gì để tổng kết.
  void envelope(Canvas canvas) {
    final paper = RRect.fromLTRBR(15, 4, 57, 68, const Radius.circular(4));
    canvas.drawRRect(paper, Paint()..color = red);
    canvas.drawPath(
      Path()
        ..moveTo(15, 18)
        ..quadraticBezierTo(36, 36, 57, 18),
      Paint()
        ..color = gold
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke,
    );
    blossom(canvas, const Offset(36, 27), 9, 0);
    _logo(canvas, const Rect.fromLTWH(24, 40, 24, 24), gold);
  }

  /// Hoa ôm hai góc của chân dung nghệ sĩ.
  void wreath(Canvas canvas) {
    _twig(canvas, const Offset(4, 44), const Offset(27, 69));
    blossom(canvas, const Offset(11, 54), 8, 0.3);
    blossom(canvas, const Offset(22, 65), 5.6, 0.8);
    blossom(canvas, const Offset(5, 42), 4.2, 0);
    _bud(canvas, const Offset(29, 69.5), 1.8);
    _twig(canvas, const Offset(52, 5), const Offset(67, 21));
    blossom(canvas, const Offset(61, 12), 6.4, 0.5);
    blossom(canvas, const Offset(67, 22), 4.2, 0.2);
    _bud(canvas, const Offset(51, 4), 1.7);
  }

  /// Một bông hoa đầy khung.
  void flower(Canvas canvas) =>
      blossom(canvas, const Offset(size / 2, size / 2 + 2), size / 2, 0);

  /// Hoa năm cánh. Viền xoá quanh mỗi cánh để hoa tách khỏi hình phía sau.
  void blossom(Canvas canvas, Offset center, double radius, double turn) {
    final gap = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, radius * 0.16);
    for (var i = 0; i < 5; i++) {
      final angle = turn - math.pi / 2 + i * math.pi * 2 / 5;
      final petalCenter = center + Offset.fromDirection(angle, radius * 0.56);
      final shade = Color.lerp(petal, red, i.isEven ? 0 : 0.14)!;
      canvas
        ..drawCircle(petalCenter, radius * 0.4, gap)
        ..drawCircle(petalCenter, radius * 0.4, Paint()..color = shade);
    }
    canvas.drawCircle(
      center,
      radius * 0.2,
      Paint()..color = petal == gold ? red : gold,
    );
  }

  void _bud(Canvas canvas, Offset center, double radius) =>
      canvas.drawCircle(center, radius, Paint()..color = petal);

  void _loosePetal(Canvas canvas, Offset center, double turn) {
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(turn)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: 5, height: 3.2),
        Paint()..color = petal,
      )
      ..restore();
  }

  void _twig(Canvas canvas, Offset from, Offset to) => canvas.drawLine(
    from,
    to,
    Paint()
      ..color = Color.lerp(gold, red, 0.55)!
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round,
  );

  void _logo(Canvas canvas, Rect box, Color color) {
    const rows = kSpyLogoGridLarge;
    final cell = math.min(
      box.width / rows.first.length,
      box.height / rows.length,
    );
    final left = box.center.dx - rows.first.length * cell / 2;
    final top = box.center.dy - rows.length * cell / 2;
    // Nới ô một chút để không hở đường nối khi thu nhỏ.
    final side = cell < 0.95 ? cell * 1.3 : cell;
    final paint = Paint()..isAntiAlias = cell < 0.95;
    for (final (y, row) in rows.indexed) {
      for (var x = 0; x < row.length; x++) {
        final cover = int.parse(row[x], radix: 16) / 15;
        if (cover == 0) continue;
        canvas.drawRect(
          Rect.fromLTWH(left + x * cell, top + y * cell, side, side),
          paint..color = color.withValues(alpha: cover),
        );
      }
    }
  }
}
