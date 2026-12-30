import 'dart:math' as math;

import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Tranh hạt thu nhỏ của một theme: sóng, tuyết hoặc cành hoa Tết. Vẽ bằng màu
/// của chính theme đó, dùng cho ô chọn theme và thiệp mời.
class SpyThemeArt extends StatelessWidget {
  const SpyThemeArt({super.key, required this.preview, this.pitch = 4});

  final SpyPalette preview;

  /// Khoảng cách giữa hai hạt.
  final double pitch;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _ThemeArtPainter(preview, pitch),
    ),
  );
}

/// Màu và cỡ hạt tại một điểm, cỡ từ 0 đến 1.
typedef _Grain = (Color, double);

class _ThemeArtPainter extends CustomPainter {
  const _ThemeArtPainter(this.p, this.pitch);

  final SpyPalette p;
  final double pitch;

  /// Tâm, bán kính và góc xoay của từng bông, tính theo chiều cao tranh từ góc
  /// trên bên phải.
  static const _flowers = [
    (-0.42, 0.36, 0.34, 0.2),
    (-1.02, 0.22, 0.19, 0.9),
    (-0.14, 0.86, 0.17, 0.5),
    (-1.62, 0.40, 0.13, 0.3),
  ];
  static const _branches = [
    (Offset(0.1, 0.10), Offset(-1.0, 0.24)),
    (Offset(-1.0, 0.24), Offset(-1.9, 0.52)),
    (Offset(-0.3, 0.14), Offset(-0.12, 0.92)),
  ];

  /// Vị trí tuyết: phần chiều rộng, phần chiều cao, cỡ hạt.
  static const _flakes = [
    (0.08, 0.30, 0.6),
    (0.20, 0.12, 0.9),
    (0.33, 0.42, 0.5),
    (0.44, 0.18, 0.7),
    (0.55, 0.50, 0.9),
    (0.66, 0.10, 0.5),
    (0.93, 0.62, 0.7),
    (0.97, 0.16, 0.6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()..isAntiAlias = false;
    void dot(double x, double y, _Grain grain) {
      final side = pitch * grain.$2.clamp(0.0, 1.0);
      if (side < 0.6) return;
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, y), width: side, height: side),
        paint..color = grain.$1,
      );
    }

    for (var y = pitch / 2; y < size.height; y += pitch) {
      for (var x = pitch / 2; x < size.width; x += pitch) {
        final grain = p.isLunar
            ? _blossom(x - size.width, y, size.height)
            : p.isChristmas
            ? _snow(x, y, size)
            : _wave(x, y, size);
        if (grain != null) dot(x, y, grain);
      }
    }
    if (p.isChristmas) {
      for (final (x, y, scale) in _flakes) {
        dot(size.width * x, size.height * y, (p.textPrimary, scale));
      }
    }
  }

  _Grain? _wave(double x, double y, Size size) {
    final t = x / size.width;
    final crest =
        0.62 +
        0.16 * math.sin(t * math.pi * 2.2 + 0.6) +
        0.07 * math.sin(t * math.pi * 5.1);
    final depth = (y / size.height - crest) / (1 - crest);
    if (depth < 0) return null;
    final color = p.isLiquidGlass
        ? Color.lerp(const Color(0xFF6F7BFF), const Color(0xFFFF6FB5), t)!
        : p.waveInk;
    return (color, 0.18 + 0.57 * depth);
  }

  _Grain? _snow(double x, double y, Size size) {
    // Gió thổi tuyết dồn thành hai ụ ở mép dưới.
    final t = x / size.width;
    final ground = 0.80 - 0.12 * math.sin(t * math.pi * 1.7 + 0.2);
    final depth = (y / size.height - ground) / (1 - ground);
    if (depth >= 0) return (p.textPrimary, 0.3 + 0.45 * depth);
    // Một bông tuyết sáu cánh ở góc phải.
    final d = Offset(x - size.width + size.height * 0.5, y - size.height * 0.4);
    final r = d.distance / (size.height * 0.3);
    if (r > 1) return null;
    const turn = math.pi / 3;
    final off = (d.direction % turn - turn / 2).abs();
    // Khoảng cách tới trục cánh gần nhất, đo bằng hạt.
    final across = d.distance * math.sin(turn / 2 - off) / pitch;
    if (across < 0.75) return (p.textPrimary, 0.9);
    // Nhánh nhỏ gần đầu cánh.
    if (r > 0.52 && r < 0.72 && across < 2.1) return (p.textPrimary, 0.6);
    return null;
  }

  _Grain? _blossom(double dx, double y, double unit) {
    final at = Offset(dx / unit, y / unit);
    const slice = math.pi * 2 / 5;
    for (final (cx, cy, radius, turn) in _flowers) {
      final d = at - Offset(cx, cy);
      final r = d.distance / radius;
      if (r > 1) continue;
      final across = ((d.direction - turn) % slice) / slice * 2 - 1;
      var edge = 0.6 + 0.4 * math.sqrt(1 - across * across);
      // Cánh đào có khía ở đầu, cánh mai thì tròn.
      if (p.isLight) edge -= 0.16 * math.max(0, 1 - across.abs() * 4);
      if (r > edge) continue;
      if (r < 0.17) return (p.festiveRed, 1);
      if (across.abs() > 0.86 && r > 0.3) return null;
      return r < 0.45
          ? (Color.lerp(p.blossom, p.festiveRed, 0.3)!, 0.85)
          : (p.blossom, 1 - 0.4 * math.max(0, (r / edge - 0.7) / 0.3));
    }
    for (final (from, to) in _branches) {
      final line = to - from;
      final t =
          (((at.dx - from.dx) * line.dx + (at.dy - from.dy) * line.dy) /
                  line.distanceSquared)
              .clamp(0.0, 1.0);
      final gap = (at - from - line * t).distance;
      if (gap < 0.03 - 0.012 * t) {
        return (Color.lerp(p.borderStrong, p.festiveGold, 0.4)!, 0.8);
      }
    }
    return null;
  }

  @override
  bool shouldRepaint(covariant _ThemeArtPainter old) =>
      old.p.mode != p.mode || old.pitch != pitch;
}
