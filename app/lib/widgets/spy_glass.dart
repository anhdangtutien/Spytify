import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/glass_lens.dart';

/// Làm mờ phần nền phía sau một thanh hoặc bảng, không thêm màu hay viền.
///
/// Các tấm kính không chồng lên nhau trong cùng [BackdropGroup] dùng chung một
/// lần chụp nền, đỡ tốn GPU khi sóng nền chuyển động liên tục.
class SpyGlassBlur extends StatelessWidget {
  const SpyGlassBlur({
    super.key,
    required this.enabled,
    required this.child,
    this.sigma = 22,
    this.borderRadius = BorderRadius.zero,
  });

  final bool enabled;
  final double sigma;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter.grouped(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      ),
    );
  }
}

/// Tấm kính nổi: vành ngoài trong hơn, lõi đậm để chữ dễ đọc, mép trên bắt sáng.
/// Chế độ kính lỏng chỉ có một lớp kính, viền trắng mảnh.
class SpyGlass extends StatelessWidget {
  const SpyGlass({
    super.key,
    required this.palette,
    required this.child,
    this.blurEnabled = true,
    this.radius = 28,
    this.rim = 7,
    this.padding = EdgeInsets.zero,
  });

  final SpyPalette palette;
  final bool blurEnabled;
  final double radius;

  /// Bề dày vành kính quanh phần lõi.
  final double rim;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    if (p.isLiquidGlass) {
      return _LiquidPlate(
        palette: p,
        filtered: blurEnabled,
        radius: radius,
        child: Padding(
          padding: EdgeInsets.all(rim),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(
              (radius - rim).clamp(0.0, double.infinity),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
    }
    final outer = BorderRadius.circular(radius);
    final inner = BorderRadius.circular(
      (radius - rim).clamp(0.0, double.infinity),
    );
    final edge = p.isLight ? const Color(0x29000000) : const Color(0x80FFFFFF);
    // Không làm mờ được nền thì lõi phải đục, nếu không chữ sẽ lẫn vào sóng.
    final core = blurEnabled && p.isGlass
        ? (p.isLight ? const Color(0xA8FFFFFF) : const Color(0x9E101010))
        : p.dialogSurface;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: outer,
        boxShadow: [
          BoxShadow(
            color: p.isLight
                ? const Color(0x24000000)
                : const Color(0x80000000),
            blurRadius: 40,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: SpyGlassBlur(
        enabled: blurEnabled,
        borderRadius: outer,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: outer,
            color: p.isLight
                ? const Color(0x8CFFFFFF)
                : const Color(0x1AFFFFFF),
          ),
          child: CustomPaint(
            foregroundPainter: _GlassEdgePainter(radius: radius, color: edge),
            child: Padding(
              padding: EdgeInsets.all(rim),
              child: DecoratedBox(
                decoration: BoxDecoration(borderRadius: inner, color: core),
                child: ClipRRect(
                  borderRadius: inner,
                  child: Padding(padding: padding, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Một lớp kính lỏng: nền phía sau được làm mờ và bẻ cong ở mép, phủ ánh trắng
/// mỏng và viền sáng. [filtered] tắt thì dùng nền đục để chữ không lẫn vào sóng.
class _LiquidPlate extends StatelessWidget {
  const _LiquidPlate({
    required this.palette,
    required this.filtered,
    required this.radius,
    required this.child,
  });

  final SpyPalette palette;
  final bool filtered;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        color: filtered ? null : palette.dialogSurface,
        gradient: filtered
            ? const LinearGradient(
                begin: Alignment(-0.35, -1),
                end: Alignment(0.35, 1),
                stops: [0, 0.45, 1],
                colors: [
                  Color(0x21FFFFFF),
                  Color(0x0AFFFFFF),
                  Color(0x14FFFFFF),
                ],
              )
            : null,
      ),
      child: CustomPaint(
        foregroundPainter: _LiquidRimPainter(radius),
        child: child,
      ),
    );
    return CustomPaint(
      painter: _OuterShadowPainter(radius),
      child: filtered ? GlassLens(radius: radius, child: body) : body,
    );
  }
}

/// Bóng chỉ đổ ra ngoài tấm kính, để không làm đục phần nền nhìn xuyên qua.
class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter(this.radius);

  static const _shadows = [
    BoxShadow(color: Color(0x42000000), blurRadius: 32, offset: Offset(0, 12)),
    BoxShadow(color: Color(0x24000000), blurRadius: 6, offset: Offset(0, 2)),
  ];

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(shape.outerRect.inflate(60))
          ..addRRect(shape),
      );
    for (final shadow in _shadows) {
      canvas.drawRRect(shape.shift(shadow.offset), shadow.toPaint());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OuterShadowPainter oldDelegate) =>
      oldDelegate.radius != radius;
}

class _LiquidRimPainter extends CustomPainter {
  const _LiquidRimPainter(this.radius, {this.strength = 1});

  final double radius;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    void ring(double width, List<double> alphas) {
      final rect = (Offset.zero & size).deflate(width / 2);
      if (rect.isEmpty) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect,
          Radius.circular(math.max(0, radius - width / 2)),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, 0.24, 0.5, 0.76, 1],
            colors: [
              for (final a in alphas)
                Color.fromRGBO(255, 255, 255, a * strength),
            ],
          ).createShader(rect),
      );
    }

    ring(3.5, const [0.12, 0.05, 0, 0.02, 0.08]);
    ring(1.25, const [0.85, 0.22, 0.08, 0.16, 0.6]);
  }

  @override
  bool shouldRepaint(covariant _LiquidRimPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.strength != strength;
}

/// Mục đang chọn nằm trên kính: một vệt sáng trắng, không phải thêm một lớp kính.
class SpyGlassSelection extends StatelessWidget {
  const SpyGlassSelection({
    super.key,
    required this.radius,
    this.pressed = false,
    this.child,
  });

  final double radius;
  final bool pressed;
  final Widget? child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      color: Color.fromRGBO(255, 255, 255, pressed ? 0.26 : 0.19),
    ),
    child: CustomPaint(
      foregroundPainter: _TopLightPainter(radius),
      child: child,
    ),
  );
}

/// Vệt sáng mảnh ở mép trên và rất nhẹ ở mép dưới.
class _TopLightPainter extends CustomPainter {
  const _TopLightPainter(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    if (rect.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.4, 0.75, 1],
          colors: [
            Color(0x73FFFFFF),
            Color(0x0DFFFFFF),
            Color(0x08FFFFFF),
            Color(0x1FFFFFFF),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _TopLightPainter oldDelegate) =>
      oldDelegate.radius != radius;
}

/// Vỏ nút và thanh nhỏ của chế độ kính lỏng. Có [tint] thì là nút màu đặc, không
/// thì là lớp trắng mờ. Không tự làm mờ nền vì thường nằm trên một tấm kính khác.
class SpyGlassPill extends StatelessWidget {
  const SpyGlassPill({
    super.key,
    required this.palette,
    required this.child,
    this.tint,
    this.radius = 999,
    this.opacity = 1.0,
  });

  final SpyPalette palette;
  final Widget child;
  final Color? tint;
  final double radius;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    final color = tint;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.55],
          colors: color == null
              ? [
                  Color.fromRGBO(255, 255, 255, 0.16 * opacity),
                  Color.fromRGBO(255, 255, 255, 0.10 * opacity),
                ]
              : [
                  Color.lerp(
                    color,
                    Colors.white,
                    0.18,
                  )!.withValues(alpha: opacity),
                  color.withValues(alpha: opacity),
                ],
        ),
        boxShadow: [
          if (color != null)
            BoxShadow(
              color: Color.fromRGBO(0, 0, 0, 0.24 * opacity),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
        ],
      ),
      child: CustomPaint(
        foregroundPainter: color == null
            ? _LiquidRimPainter(radius, strength: 0.6 * opacity)
            : _TopLightPainter(radius),
        child: ClipRRect(borderRadius: shape, child: child),
      ),
    );
  }
}

class _GlassEdgePainter extends CustomPainter {
  const _GlassEdgePainter({required this.radius, required this.color});

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.35, 0.68, 1],
          colors: [
            color,
            color.withValues(alpha: color.a * 0.2),
            color.withValues(alpha: color.a * 0.16),
            color.withValues(alpha: color.a * 0.6),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassEdgePainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.color != color;
}
