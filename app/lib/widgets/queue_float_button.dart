import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/sidebar.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';

/// Nút mở hàng chờ nổi ở giữa chiều cao cửa sổ, nằm trên khe giữa menu trái và nội dung. Lúc
/// thường nút nhỏ và mờ, chỉ lấn vài điểm ảnh nên không chặn bấm vào bài; rê chuột hoặc chuyển
/// tiêu điểm bàn phím tới thì to và rõ lên. Đặt trực tiếp trong một [Stack] phủ kín cửa sổ.
class QueueFloatButton extends StatefulWidget {
  const QueueFloatButton({super.key, required this.controller});

  static const double size = 44;
  static const double restSize = 32;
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
    final menu = widget.controller.sidebarExpanded
        ? ShellMetrics.panelWidth
        : ShellMetrics.railWidth;
    final gapCenter = ShellMetrics.margin + menu + ShellMetrics.margin / 2;
    return AnimatedPositioned(
      duration: SpySidebar.resizeDuration,
      curve: SpySidebar.resizeCurve,
      left: gapCenter - QueueFloatButton.size / 2,
      top: 0,
      bottom: 0,
      width: QueueFloatButton.size,
      child: Center(
        child: TourTarget(
          spot: TourSpot.queue,
          child: SizedBox.square(
            dimension: QueueFloatButton.size,
            child: Center(child: _button(p, active)),
          ),
        ),
      ),
    );
  }

  Widget _button(SpyPalette p, bool active) {
    const duration = Duration(milliseconds: 180);
    return AnimatedOpacity(
      duration: duration,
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
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: active ? QueueFloatButton.size : QueueFloatButton.restSize,
              height: active
                  ? QueueFloatButton.size
                  : QueueFloatButton.restSize,
              alignment: Alignment.center,
              child: Icon(
                Icons.queue_music_rounded,
                size: active ? 22 : 18,
                color: p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
