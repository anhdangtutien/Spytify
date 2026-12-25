import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    if (!controller.isBootstrapping) {
      return const SizedBox.shrink();
    }
    final p = controller.palette;
    return Positioned.fill(
      child: ColoredBox(
        color: p.canvas,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (p.isGlass) SpyGrainWave(controller: controller),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SpyGrainLogo(controller: controller, width: 340),
                  Text('Spytify', style: spyDisplayStyle(p, size: 40)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
