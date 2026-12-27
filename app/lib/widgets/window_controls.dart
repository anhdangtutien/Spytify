import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

final ValueNotifier<bool> _windowMaximized = ValueNotifier(false);

Future<void> toggleWindowMaximized() async {
  _windowMaximized.value = await Win32Bridge.toggleMaximizeWindow();
}

/// Thanh trên cùng khi app tự vẽ khung cửa sổ: kéo để dời cửa sổ, nhấp đúp vào
/// chỗ trống để phóng to.
///
/// Vùng nhận nhấp đúp nằm sau [child]. Nếu bọc ngoài, mọi nút bên trong phải chờ
/// khoảng 0,3 giây để biết có cú nhấp thứ hai hay không.
class SpyWindowDragArea extends StatelessWidget {
  const SpyWindowDragArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Win32Bridge.drawsWindowFrame) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => Win32Bridge.dragWindow(),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: toggleWindowMaximized,
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Ba nút thu nhỏ, phóng to và đóng cửa sổ.
class SpyWindowControls extends StatefulWidget {
  const SpyWindowControls({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpyWindowControls> createState() => _SpyWindowControlsState();
}

class _SpyWindowControlsState extends State<SpyWindowControls> {
  @override
  void initState() {
    super.initState();
    Win32Bridge.isWindowMaximized().then((value) {
      if (mounted) _windowMaximized.value = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    return ValueListenableBuilder(
      valueListenable: _windowMaximized,
      builder: (context, maximized, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _WindowControlButton(
            palette: p,
            tooltip: tr('Thu nhỏ xuống khay (chạy nền)', 'Minimize to tray'),
            icon: 'minus',
            onTap: Win32Bridge.hideToTray,
          ),
          _WindowControlButton(
            palette: p,
            tooltip: maximized
                ? tr('Khôi phục cửa sổ', 'Restore window')
                : tr('Phóng to', 'Maximize'),
            icon: maximized ? 'copy' : 'square',
            iconSize: 12,
            rotation: maximized ? 3.14159 : 0,
            onTap: toggleWindowMaximized,
          ),
          _WindowControlButton(
            palette: p,
            tooltip: c.minimizeToTray
                ? tr('Thu xuống nền', 'Hide to tray')
                : tr('Đóng ứng dụng', 'Close app'),
            icon: 'close',
            iconSize: 16,
            danger: true,
            onTap: () => c.minimizeToTray
                ? Win32Bridge.hideToTray()
                : Win32Bridge.closeWindow(),
          ),
        ],
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.iconSize = 14,
    this.rotation = 0,
    this.danger = false,
  });

  final SpyPalette palette;
  final String tooltip;
  final String icon;
  final Future<void> Function() onTap;
  final double iconSize;
  final double rotation;
  final bool danger;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: () {
            widget.onTap();
          },
          borderRadius: BorderRadius.circular(20),
          hoverColor: widget.danger
              ? const Color(0xFFE81123)
              : (p.isLight ? const Color(0x14000000) : const Color(0x1AFFFFFF)),
          child: Container(
            width: 42,
            height: 40,
            alignment: Alignment.center,
            child: Transform.rotate(
              angle: widget.rotation,
              child: SpyIcon(
                widget.icon,
                size: widget.iconSize,
                color: _hovered && widget.danger ? Colors.white : p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
