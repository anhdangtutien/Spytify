import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';

/// Nền chung của app: màu nền đen hoặc trắng với sóng hạt pixel phía trên.
class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    return Positioned.fill(
      child: IgnorePointer(
        child: ColoredBox(
          color: p.canvas,
          child: p.isGlass
              ? SpyGrainWave(
                  controller: controller,
                  prominent:
                      controller.karaokeOpen ||
                      controller.section == NavSection.home,
                )
              : const SizedBox.expand(),
        ),
      ),
    );
  }
}
