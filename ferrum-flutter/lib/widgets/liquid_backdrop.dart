import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final showOrbs =
        (p.isGlass || p.mode == SpyThemeMode.dark) &&
        !controller.profile.lowPowerEffects;

    return Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: ColoredBox(
            color: p.canvas,
            child: showOrbs
                ? CustomPaint(
                    painter: _OrbPainter(
                      accent: p.accent,
                      strong: p.isGlass,
                    ),
                  )
                : const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({required this.accent, required this.strong});

  final Color accent;
  final bool strong;

  @override
  void paint(Canvas canvas, Size size) {
    _drawOrb(
      canvas,
      center: Offset(size.width * 0.14, size.height * 0.14),
      radius: size.width * 0.36,
      color: accent.withValues(alpha: strong ? 0.24 : 0.15),
    );
    _drawOrb(
      canvas,
      center: Offset(size.width * 0.86, size.height * 0.84),
      radius: size.width * 0.36,
      color: Color.fromRGBO(56, 189, 248, strong ? 0.16 : 0.10),
    );
    if (strong) {
      _drawOrb(
        canvas,
        center: Offset(size.width * 0.50, size.height * 0.48),
        radius: size.width * 0.28,
        color: const Color(0x2E818CF8),
      );
    }
  }

  void _drawOrb(
    Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
  }) {
    if (radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0)],
        stops: const [0.0, 0.7],
      ).createShader(rect);
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _OrbPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.strong != strong;
}
