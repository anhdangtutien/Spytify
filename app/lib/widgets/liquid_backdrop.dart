import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/lunar_blossom.dart';
import 'package:spytify_ferrum/widgets/song_color_field.dart';
import 'package:spytify_ferrum/widgets/wave_switch.dart';

/// Nền chung của app: màu nền của giao diện với sóng hạt pixel phía trên. Chế độ
/// kính lỏng lấy màu nền từ bài đang phát.
class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final wave = SwitchingWave(
      controller: controller,
      prominent:
          controller.karaokeOpen || controller.section == NavSection.home,
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: ColoredBox(
          color: p.canvas,
          child: p.isLiquidGlass
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    SongColorField(controller: controller),
                    wave,
                  ],
                )
              : p.isLunar
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    wave,
                    LunarBlossom(
                      palette: p,
                      prominent: controller.section == NavSection.home,
                    ),
                  ],
                )
              : wave,
        ),
      ),
    );
  }
}
