import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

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
    final outer = BorderRadius.circular(radius);
    final inner = BorderRadius.circular(
      (radius - rim).clamp(0.0, double.infinity),
    );
    final liquid = p.isLiquidGlass && blurEnabled;
    final edge = p.isLight
        ? const Color(0x29000000)
        : (liquid ? const Color(0xB8FFFFFF) : const Color(0x80FFFFFF));
    // Không làm mờ được nền thì lõi phải đục, nếu không chữ sẽ lẫn vào sóng.
    final core = blurEnabled && p.isGlass
        ? (p.isLight
              ? const Color(0xA8FFFFFF)
              : (liquid ? const Color(0x66111626) : const Color(0x9E101010)))
        : p.dialogSurface;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: outer,
        boxShadow: [
          BoxShadow(
            color: p.isLight
                ? const Color(0x24000000)
                : const Color(0x80000000),
            blurRadius: liquid ? 48 : 40,
            offset: const Offset(0, 16),
          ),
          if (liquid)
            BoxShadow(
              color: p.accent.withValues(alpha: 0.10),
              blurRadius: 28,
              spreadRadius: -4,
            ),
        ],
      ),
      child: SpyGlassBlur(
        enabled: blurEnabled,
        sigma: liquid ? 28 : 22,
        borderRadius: outer,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: outer,
            color: p.isLight
                ? const Color(0x8CFFFFFF)
                : (liquid ? const Color(0x28FFFFFF) : const Color(0x1AFFFFFF)),
          ),
          child: CustomPaint(
            foregroundPainter: _GlassEdgePainter(
              radius: radius,
              color: edge,
              chromaticTint: liquid ? p.accent : null,
            ),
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

/// Vỏ kính lỏng dạng viên thuốc (hoặc bo tròn [radius]) cho nút bấm và thanh nhỏ.
class SpyGlassPill extends StatelessWidget {
  const SpyGlassPill({
    super.key,
    required this.palette,
    required this.child,
    this.tint,
    this.radius = 999,
    this.opacity = 1.0,
    this.glow = false,
  });

  final SpyPalette palette;
  final Widget child;
  final Color? tint;
  final double radius;
  final double opacity;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final br = BorderRadius.circular(radius);
    final baseTint = tint;
    final topColor = baseTint != null
        ? baseTint.withValues(alpha: (0.90 * opacity).clamp(0.0, 1.0))
        : (p.isLight
              ? Color.fromRGBO(255, 255, 255, (0.76 * opacity).clamp(0.0, 1.0))
              : Color.fromRGBO(36, 44, 68, (0.48 * opacity).clamp(0.0, 1.0)));
    final bottomColor = baseTint != null
        ? baseTint.withValues(alpha: (0.72 * opacity).clamp(0.0, 1.0))
        : (p.isLight
              ? Color.fromRGBO(240, 244, 252, (0.58 * opacity).clamp(0.0, 1.0))
              : Color.fromRGBO(18, 22, 36, (0.38 * opacity).clamp(0.0, 1.0)));
    final edgeColor = baseTint != null
        ? Colors.white.withValues(alpha: (0.62 * opacity).clamp(0.0, 1.0))
        : (p.isLight
              ? Colors.black.withValues(alpha: (0.20 * opacity).clamp(0.0, 1.0))
              : Colors.white.withValues(alpha: (0.58 * opacity).clamp(0.0, 1.0)));

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(
            color: (p.isLight ? Colors.black : Colors.black).withValues(
              alpha: (p.isLight ? 0.10 : 0.34) * opacity,
            ),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
          if (glow && baseTint != null)
            BoxShadow(
              color: baseTint.withValues(alpha: 0.28 * opacity),
              blurRadius: 20,
              spreadRadius: -2,
            ),
        ],
      ),
      child: SpyGlassBlur(
        enabled: true,
        sigma: 18,
        borderRadius: br,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: br,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [topColor, bottomColor],
            ),
          ),
          child: CustomPaint(
            foregroundPainter: _GlassEdgePainter(
              radius: radius,
              color: edgeColor,
              chromaticTint: baseTint == null ? p.accent : null,
            ),
            child: ClipRRect(borderRadius: br, child: child),
          ),
        ),
      ),
    );
  }
}

class _GlassEdgePainter extends CustomPainter {
  const _GlassEdgePainter({
    required this.radius,
    required this.color,
    this.chromaticTint,
  });

  final double radius;
  final Color color;
  final Color? chromaticTint;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    final tint = chromaticTint;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tint == null ? 1 : 1.25
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.35, 0.68, 1],
          colors: tint == null
              ? [
                  color,
                  color.withValues(alpha: color.a * 0.2),
                  color.withValues(alpha: color.a * 0.16),
                  color.withValues(alpha: color.a * 0.6),
                ]
              : [
                  color,
                  tint.withValues(alpha: 0.34),
                  const Color(0x3038BDF8),
                  color.withValues(alpha: color.a * 0.65),
                ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassEdgePainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.color != color ||
      oldDelegate.chromaticTint != chromaticTint;
}
