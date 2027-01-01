import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';

/// Chọn trang phục cho Vesper. Tài khoản Free thấy bộ casual nhưng chưa mặc được.
Future<void> showVesperWardrobe(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final p = controller.palette;
      final open = controller.canChangeOutfit;
      Widget card(
        VesperOutfit outfit,
        String title,
        String subtitle,
        IconData icon,
      ) => SpyOptionCard(
        palette: p,
        title: title,
        subtitle: subtitle,
        icon: icon,
        selected: controller.vesperOutfit == outfit,
        onTap: () {
          if (outfit != VesperOutfit.spy && !open) return;
          controller.vesperOutfit = outfit;
          Navigator.of(context).pop();
        },
      );
      return SpyDialog(
        palette: p,
        title: tr('Trang phục của Vesper', "Vesper's outfits"),
        body: SpyOptionPair(
          left: card(
            VesperOutfit.spy,
            tr('Điệp viên', 'Spy'),
            tr('Áo khoác trắng', 'White jacket'),
            Icons.radar_rounded,
          ),
          right: card(
            VesperOutfit.casual,
            'Casual',
            open
                ? tr('Hoodie và túi trái tim', 'Hoodie and heart bag')
                : tr('Dành cho Premium', 'Premium only'),
            open ? Icons.checkroom_rounded : Icons.lock_rounded,
          ),
        ),
      );
    },
  ),
);
