import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    if (!controller.isBootstrapping) {
      return const SizedBox.shrink();
    }
    final p = controller.palette;
    final isLight = p.isLight;
    final background =
        (p.mode == SpyThemeMode.liquidGlassDark || p.mode == SpyThemeMode.dark)
        ? const Color(0xFF09090D)
        : p.canvas;
    final christmasTile = p.mode == SpyThemeMode.christmas
        ? const Color(0xFF0D2219)
        : p.mode == SpyThemeMode.christmasLight
        ? const Color(0xFFE2EBF4)
        : null;

    return Positioned.fill(
      child: ColoredBox(
        color: background.withValues(alpha: 0.92),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Single-layer Liquid Glass brand squircle (no double frame, no progress bar)
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: isLight
                          ? const Color(0xF5FFFFFF)
                          : const Color(0x57FFFFFF),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      stops: const [0.0, 0.48, 1.0],
                      colors: christmasTile != null
                          ? [
                              christmasTile,
                              christmasTile.withValues(alpha: 0.92),
                              p.accent.withValues(alpha: 0.14),
                            ]
                          : isLight
                          ? [
                              const Color(0xEBFFFFFF),
                              const Color(0x8FFFFFFF),
                              p.accent.withValues(alpha: 0.14),
                            ]
                          : [
                              const Color(0x33FFFFFF),
                              const Color(0x0DFFFFFF),
                              p.accent.withValues(alpha: 0.16),
                            ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isLight ? 0.14 : 0.45,
                        ),
                        blurRadius: 36,
                        offset: const Offset(0, 16),
                      ),
                      BoxShadow(
                        color: p.accent.withValues(alpha: 0.24),
                        blurRadius: 28,
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 44,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.elliptical(44, 18),
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white.withValues(alpha: 0.28),
                                Colors.white.withValues(alpha: 0.02),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: SpyIcon(
                          'spytify_mark',
                          size: 44,
                          color: p.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Spytify Ferrum',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
