import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final showOrbs =
        p.isGlass && !controller.profile.lowPowerEffects;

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
                      isLight: p.isLight,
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
  _OrbPainter({
    required this.accent,
    required this.strong,
    required this.isLight,
  });

  final Color accent;
  final bool strong;
  final bool isLight;

  @override
  void paint(Canvas canvas, Size size) {
    _drawOrb(
      canvas,
      center: Offset(size.width * 0.14, size.height * 0.14),
      radius: size.width * 0.44,
      color: accent.withValues(alpha: strong ? (isLight ? 0.24 : 0.26) : 0.08),
    );
    _drawOrb(
      canvas,
      center: Offset(size.width * 0.86, size.height * 0.84),
      radius: size.width * 0.44,
      color: Color.fromRGBO(
        56,
        189,
        248,
        strong ? (isLight ? 0.22 : 0.18) : 0.05,
      ),
    );
    if (strong) {
      _drawOrb(
        canvas,
        center: Offset(size.width * 0.52, size.height * 0.46),
        radius: size.width * 0.36,
        color: isLight ? const Color(0x2EA855F7) : const Color(0x2A818CF8),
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
        stops: const [0.0, 0.72],
      ).createShader(rect);
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _OrbPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.strong != strong ||
      oldDelegate.isLight != isLight;
}
