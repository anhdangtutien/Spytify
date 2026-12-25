import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

class SpyPopoverItem<T> {
  const SpyPopoverItem({
    required this.value,
    required this.label,
    this.icon,
    this.leading,
    this.selected = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final Widget? leading;
  final bool selected;
}

/// Shows a smooth anchored popover dialog aligned relative to [anchorContext].
/// Supports opening upward (e.g. composer `+` menu) or downward (e.g. top-bar
/// language switcher), or to the right of the anchor with [beside], with crisp scale + fade + slide animation.
Future<T?> showSpyAnchoredPopover<T>({
  required BuildContext anchorContext,
  required SpyPalette palette,
  required List<SpyPopoverItem<T>> items,
  bool openUpward = false,
  bool alignRight = false,
  bool beside = false,
  double minWidth = 200,
  double offsetY = 6,
}) {
  final box = anchorContext.findRenderObject() as RenderBox?;
  final overlay = Overlay.maybeOf(anchorContext);
  if (box == null || overlay == null) return Future<T?>.value(null);
  final anchorTopLeft = box.localToGlobal(Offset.zero);
  final anchorRect = anchorTopLeft & box.size;
  final screenSize = MediaQuery.sizeOf(anchorContext);

  final estHeight = items.length * 40.0 + 14.0;
  final double top = openUpward
      ? (anchorRect.top - estHeight - offsetY).clamp(
          8.0,
          screenSize.height - estHeight - 8.0,
        )
      : (beside ? anchorRect.top : anchorRect.bottom + offsetY).clamp(
          8.0,
          screenSize.height - estHeight - 8.0,
        );
  final double? left = alignRight
      ? null
      : (beside ? anchorRect.right + 22 : anchorRect.left).clamp(
          8.0,
          (screenSize.width - minWidth - 8.0).clamp(8.0, double.infinity),
        );
  final double? right = alignRight
      ? (screenSize.width - anchorRect.right).clamp(
          8.0,
          (screenSize.width - minWidth - 8.0).clamp(8.0, double.infinity),
        )
      : null;

  final alignment = openUpward
      ? (alignRight ? Alignment.bottomRight : Alignment.bottomLeft)
      : (alignRight ? Alignment.topRight : Alignment.topLeft);

  return showGeneralDialog<T>(
    context: anchorContext,
    barrierDismissible: true,
    barrierLabel: 'popover_dismiss',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (dialogCtx, _, _) {
      return Stack(
        children: [
          Positioned(
            top: top,
            left: left,
            right: right,
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: BoxConstraints(minWidth: minWidth, maxWidth: 280),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: palette.dialogSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.borderStrong),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: palette.isLight ? 0.14 : 0.48,
                      ),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in items)
                      _PopoverItemRow<T>(
                        item: item,
                        palette: palette,
                        onTap: () => Navigator.of(dialogCtx).pop(item.value),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset(0, openUpward ? 0.06 : -0.06),
            end: Offset.zero,
          ).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            alignment: alignment,
            child: child,
          ),
        ),
      );
    },
  );
}

class _PopoverItemRow<T> extends StatefulWidget {
  const _PopoverItemRow({
    required this.item,
    required this.palette,
    required this.onTap,
  });

  final SpyPopoverItem<T> item;
  final SpyPalette palette;
  final VoidCallback onTap;

  @override
  State<_PopoverItemRow<T>> createState() => _PopoverItemRowState<T>();
}

class _PopoverItemRowState<T> extends State<_PopoverItemRow<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final item = widget.item;
    final active = _hovered || item.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: item.selected
                ? p.accent.withValues(alpha: 0.14)
                : (_hovered
                      ? (p.isLight
                            ? const Color(0x0D000000)
                            : const Color(0x14FFFFFF))
                      : Colors.transparent),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              if (item.leading != null) ...[
                item.leading!,
                const SizedBox(width: 10),
              ] else if (item.icon != null) ...[
                Icon(
                  item.icon,
                  size: 16,
                  color: item.selected
                      ? p.accent
                      : (_hovered ? p.textPrimary : p.textSecondary),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: item.selected
                        ? FontWeight.w700
                        : FontWeight.w600,
                    color: item.selected
                        ? p.accent
                        : (active ? p.textPrimary : p.textSecondary),
                  ),
                ),
              ),
              if (item.selected) ...[
                const SizedBox(width: 8),
                Icon(Icons.check_rounded, size: 15, color: p.accent),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
