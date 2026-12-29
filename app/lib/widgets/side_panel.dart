import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Tấm kính mở đè lên trang đang xem: nằm sát bên phải trên máy tính, gần kín
/// màn hình trên điện thoại. Hàng chờ và khung trò chuyện Vesper dùng chung.
class SpySidePanel extends StatelessWidget {
  const SpySidePanel({super.key, required this.controller, required this.child});

  final FerrumController controller;
  final Widget child;

  static bool isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600;

  /// Nền của nút, bong bóng và nhóm bài nằm trên tấm kính.
  static Color fill(SpyPalette p) => p.textPrimary.withValues(alpha: 0.1);

  /// Máy tính vẫn nhìn thấy trang phía sau nên chỉ làm tối nhẹ.
  static Color barrier(BuildContext context) =>
      Colors.black.withValues(alpha: isPhone(context) ? 0.58 : 0.22);

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final media = MediaQuery.of(context);
    final phone = isPhone(context);
    // Cửa sổ thấp thì tấm kính được phủ cả thanh trên và trình phát.
    final low = media.size.height < 620;
    final inset = phone
        ? EdgeInsets.fromLTRB(6, media.padding.top + 28, 6, 6)
        : EdgeInsets.fromLTRB(
            16,
            low
                ? ShellMetrics.margin
                : ShellMetrics.margin + ShellMetrics.topBarHeight + 12,
            ShellMetrics.margin,
            low
                ? ShellMetrics.margin
                : ShellMetrics.playerInset(open: c.snapshot.hasTrack) + 12,
          );
    return Dialog(
      alignment: phone ? Alignment.bottomCenter : Alignment.centerRight,
      insetPadding: inset,
      backgroundColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(36)),
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: 36,
        rim: 6,
        child: Material(
          type: MaterialType.transparency,
          child: SizedBox(
            width: phone ? double.infinity : 440,
            height: double.infinity,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Nút tròn nhỏ trong tấm kính.
class SpyRoundButton extends StatelessWidget {
  const SpyRoundButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.size = 44,
    this.iconSize = 20,
  });

  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    iconSize: iconSize,
    padding: EdgeInsets.zero,
    constraints: BoxConstraints.tightFor(width: size, height: size),
    style: IconButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      disabledForegroundColor: foreground.withValues(alpha: 0.4),
      disabledBackgroundColor: background,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: Size.square(size),
    ),
    icon: Icon(icon),
  );
}

/// Nút chữ bo tròn, thấp hơn nút chính, để dùng trong tấm kính.
class SpySmallPill extends StatelessWidget {
  const SpySmallPill({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.icon,
    this.height = 40,
    this.selected,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;
  final IconData? icon;
  final double height;
  final bool? selected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: background,
      borderRadius: BorderRadius.circular(height / 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(height / 2),
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
