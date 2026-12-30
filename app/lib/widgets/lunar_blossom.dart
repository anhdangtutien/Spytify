import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Cành mai (bản tối) hoặc cành đào (bản sáng) ghép từ hạt pixel, vươn từ mép
/// phải vào nền app. Hình đứng yên nên chỉ vẽ lại khi đổi cỡ hoặc đổi theme.
class LunarBlossom extends StatelessWidget {
  const LunarBlossom({
    super.key,
    required this.palette,
    required this.prominent,
  });

  final SpyPalette palette;

  /// Bản đậm của trang chủ; các trang nhiều chữ dùng bản mờ hơn.
  final bool prominent;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _BlossomPainter(palette: palette, prominent: prominent),
    ),
  );
}

enum _Ink { branch, petal, petalDeep, heart }

/// Hạt của cả cành trên lưới [pitch], gom theo màu và cỡ hạt.
class LunarBlossomField {
  LunarBlossomField._(this.size, {required bool notched}) {
    final phone = size.width < 600;
    // Đơn vị của hình là chiều rộng cành, neo vào góc trên bên phải.
    final unit = phone ? size.width : math.min(size.width * 0.5, 820.0);
    final anchor = Offset(size.width, 0);
    final shape = phone ? _phone : _desktop;
    Offset at(double x, double y) => anchor + Offset(x * unit, y * unit);

    for (final (from, bend, to, thick) in shape.branches) {
      _stroke(
        at(from.dx, from.dy),
        at(bend.dx, bend.dy),
        at(to.dx, to.dy),
        thick * unit,
      );
    }
    for (final (x, y, radius, turn) in shape.flowers) {
      _flower(at(x, y), radius * unit, turn, notched: notched);
    }
    for (final (x, y, radius) in shape.buds) {
      _bud(at(x, y), radius * unit);
    }
  }

  /// Giữ lại hình gần nhất, để đổi trang không phải tính lại.
  static LunarBlossomField? _last;
  static bool _lastNotched = false;

  static LunarBlossomField of(Size size, {required bool notched}) {
    final last = _last;
    if (last != null && last.size == size && _lastNotched == notched) {
      return last;
    }
    _lastNotched = notched;
    return _last = LunarBlossomField._(size, notched: notched);
  }

  static const pitch = 6.0;

  /// Hình cành hoa, tính theo chiều rộng cành từ góc trên bên phải. Hoa nằm
  /// tránh chỗ của linh vật trên trang chủ.
  static const _desktop = (
    branches: [
      (Offset(0.04, 0.155), Offset(-0.36, 0.09), Offset(-0.62, 0.28), 0.013),
      (Offset(-0.40, 0.155), Offset(-0.62, 0.10), Offset(-0.84, 0.19), 0.009),
      (Offset(-0.62, 0.28), Offset(-0.76, 0.40), Offset(-0.97, 0.36), 0.009),
      (Offset(-0.64, 0.30), Offset(-0.68, 0.40), Offset(-0.70, 0.45), 0.006),
    ],
    flowers: [
      (-0.62, 0.27, 0.108, 0.2),
      (-0.83, 0.19, 0.076, 0.9),
      (-0.98, 0.36, 0.062, 0.4),
      (-0.055, 0.17, 0.050, 1.1),
    ],
    buds: [
      (-0.70, 0.45, 0.019),
      (-0.82, 0.37, 0.016),
      (-0.93, 0.21, 0.014),
      (-0.30, 0.125, 0.014),
    ],
  );

  static const _phone = (
    branches: [
      (Offset(0.04, 0.15), Offset(-0.48, 0.06), Offset(-0.88, 0.26), 0.014),
      (Offset(-0.80, 0.20), Offset(-0.92, 0.34), Offset(-0.93, 0.47), 0.009),
      (Offset(0.04, 0.24), Offset(-0.04, 0.42), Offset(-0.16, 0.50), 0.010),
    ],
    flowers: [
      (-0.10, 0.22, 0.078, 0.2),
      (-0.14, 0.50, 0.066, 0.9),
      (-0.87, 0.26, 0.072, 0.5),
      (-0.93, 0.47, 0.046, 0.0),
    ],
    buds: [(-0.05, 0.38, 0.012), (-0.72, 0.17, 0.012)],
  );

  final Size size;

  /// Khóa theo ô lưới để hoa đè lên cành thay vì chồng hạt.
  final Map<(int, int), (_Ink, int)> _cells = {};
  late final Map<(_Ink, int), Float32List> batches = _batches();

  bool get isEmpty => _cells.isEmpty;

  void _put(int gx, int gy, _Ink ink, double strength) {
    if (gx < 0 || gy < 0 || gx * pitch > size.width) return;
    if (gy * pitch > size.height || strength < 0.12) return;
    _cells[(gx, gy)] = (ink, (strength * 5).ceil().clamp(1, 5));
  }

  void _stroke(Offset a, Offset b, Offset c, double thick) {
    final steps = ((a - b).distance + (b - c).distance) ~/ (pitch * 0.5);
    for (var i = 0; i <= steps; i++) {
      final t = i / math.max(1, steps);
      final p = a * ((1 - t) * (1 - t)) + b * (2 * t * (1 - t)) + c * (t * t);
      final half = math.max(pitch * 0.5, thick * (1 - 0.6 * t));
      final reach = (half / pitch).ceil();
      final gx = (p.dx / pitch).floor();
      final gy = (p.dy / pitch).floor();
      for (var y = gy - reach; y <= gy + reach; y++) {
        for (var x = gx - reach; x <= gx + reach; x++) {
          final d = (Offset((x + 0.5) * pitch, (y + 0.5) * pitch) - p).distance;
          if (d <= half) _put(x, y, _Ink.branch, 1 - 0.5 * d / half);
        }
      }
    }
  }

  void _flower(
    Offset center,
    double radius,
    double turn, {
    required bool notched,
  }) {
    const slice = math.pi * 2 / 5;
    _each(center, radius, (x, y, delta) {
      final r = delta.distance / radius;
      final a = (delta.direction - turn) % slice;
      // -1 và 1 là hai mép của một cánh, 0 là giữa cánh.
      final across = a / slice * 2 - 1;
      var edge = 0.6 + 0.4 * math.sqrt(1 - across * across);
      if (notched) edge -= 0.16 * math.max(0, 1 - across.abs() * 4);
      if (r > edge) return;
      if (r < 0.15) return _put(x, y, _Ink.heart, 1);
      // Nhị hoa: vòng chấm thưa quanh tâm.
      if (r > 0.24 && r < 0.4 && (x + y).isEven) {
        return _put(x, y, _Ink.heart, 0.55);
      }
      // Khe giữa hai cánh để trống cho rõ từng cánh.
      if (across.abs() > 0.88 && r > 0.3) {
        return _put(x, y, _Ink.petalDeep, 0.3);
      }
      final deep = r < 0.5;
      _put(
        x,
        y,
        deep ? _Ink.petalDeep : _Ink.petal,
        deep ? 0.8 : 1 - 0.55 * math.max(0, (r / edge - 0.7) / 0.3),
      );
    });
  }

  void _bud(Offset center, double radius) => _each(
    center,
    math.max(radius, pitch * 1.6),
    (x, y, delta) => _put(x, y, _Ink.petalDeep, 0.9),
  );

  /// Duyệt các ô có tâm nằm trong hình tròn.
  void _each(
    Offset center,
    double radius,
    void Function(int x, int y, Offset delta) visit,
  ) {
    for (
      var y = ((center.dy - radius) / pitch).floor();
      y * pitch <= center.dy + radius;
      y++
    ) {
      for (
        var x = ((center.dx - radius) / pitch).floor();
        x * pitch <= center.dx + radius;
        x++
      ) {
        final delta = Offset((x + 0.5) * pitch, (y + 0.5) * pitch) - center;
        if (delta.distance <= radius) visit(x, y, delta);
      }
    }
  }

  Map<(_Ink, int), Float32List> _batches() {
    final points = <(_Ink, int), List<double>>{};
    for (final MapEntry(key: (gx, gy), value: kind) in _cells.entries) {
      (points[kind] ??= [])
        ..add((gx + 0.5) * pitch)
        ..add((gy + 0.5) * pitch);
    }
    return points.map(
      (kind, list) => MapEntry(kind, Float32List.fromList(list)),
    );
  }
}

class _BlossomPainter extends CustomPainter {
  const _BlossomPainter({required this.palette, required this.prominent});

  final SpyPalette palette;
  final bool prominent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final p = palette;
    final alpha = prominent ? 1.0 : 0.22;
    final field = LunarBlossomField.of(size, notched: p.isLight);
    field.batches.forEach((kind, points) {
      final (ink, level) = kind;
      final color = switch (ink) {
        _Ink.branch =>
          p.isLight
              ? p.textMuted
              : Color.lerp(p.borderStrong, p.festiveGold, 0.3)!,
        _Ink.petal => p.blossom,
        _Ink.petalDeep => Color.lerp(p.blossom, p.festiveRed, 0.28)!,
        _Ink.heart => p.festiveRed,
      };
      canvas.drawRawPoints(
        ui.PointMode.points,
        points,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..strokeWidth = level.toDouble()
          ..strokeCap = StrokeCap.square
          ..isAntiAlias = false,
      );
    });
  }

  @override
  bool shouldRepaint(covariant _BlossomPainter oldDelegate) =>
      oldDelegate.palette.mode != palette.mode ||
      oldDelegate.prominent != prominent;
}
