import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_panel.dart';

/// Nút mở trò chuyện với Vesper-07 trên Sóng. Bản [round] chỉ có gương mặt,
/// dùng khi trang đã cuộn xuống.
class VesperButton extends StatelessWidget {
  const VesperButton({super.key, required this.controller, this.round = false});

  static const double size = 56;

  final FerrumController controller;
  final bool round;

  /// Chỗ hẹp hơn mức này không đủ hiện chữ, chỉ còn gương mặt.
  static const double _labelWidth = 156;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        _build(context, round || box.maxWidth < _labelWidth),
  );

  Widget _build(BuildContext context, bool round) {
    final c = controller;
    final p = c.palette;
    final face = DecoratedBox(
      decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
      child: ClipOval(
        child: Image.asset(
          'assets/vesper/face.webp',
          width: size - 8,
          height: size - 8,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
    final button = SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: size / 2,
      rim: 4,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => showVesperPanel(context, c),
          child: round
              ? face
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    face,
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 14, 0),
                        child: Text(
                          tr('Hỏi Vesper', 'Ask Vesper'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
    return Semantics(
      button: true,
      label: round ? tr('Hỏi Vesper', 'Ask Vesper') : null,
      child: round
          ? Tooltip(message: tr('Hỏi Vesper', 'Ask Vesper'), child: button)
          : button,
    );
  }
}
