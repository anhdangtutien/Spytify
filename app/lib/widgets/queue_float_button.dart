import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Nút mở hàng chờ nổi ở khoảng trống của menu trái, để không che danh sách bài. Lúc thường nút
/// mờ, rê chuột hoặc chuyển tiêu điểm bàn phím tới thì hiện rõ.
class QueueFloatButton extends StatefulWidget {
  const QueueFloatButton({super.key, required this.controller});

  static const double size = 44;
  static const double restOpacity = 0.55;

  final FerrumController controller;

  @override
  State<QueueFloatButton> createState() => _QueueFloatButtonState();
}

class _QueueFloatButtonState extends State<QueueFloatButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final active = _hovered || _focused;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: active ? 1 : QueueFloatButton.restOpacity,
      child: Tooltip(
        message: tr('Hàng chờ phát', 'Queue'),
        child: Material(
          color: p.canvas,
          shape: CircleBorder(
            side: BorderSide(color: p.textPrimary.withValues(alpha: 0.45)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showQueueModal(context, widget.controller),
            onHover: (value) => setState(() => _hovered = value),
            onFocusChange: (value) => setState(() => _focused = value),
            child: SizedBox.square(
              dimension: QueueFloatButton.size,
              child: Icon(
                Icons.queue_music_rounded,
                size: 22,
                color: p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
