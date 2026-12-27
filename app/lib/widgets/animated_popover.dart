import 'dart:math' as math;

import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain_reveal.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spy_popup.dart';

class SpyPopoverItem<T> {
  const SpyPopoverItem({
    required T this.value,
    required this.label,
    this.icon,
    this.leading,
    this.selected = false,
    this.danger = false,
  });

  /// Dòng tiêu đề nhỏ, không bấm được.
  const SpyPopoverItem.header(this.label)
    : value = null,
      icon = null,
      leading = null,
      selected = false,
      danger = false;

  /// Vạch ngăn giữa hai nhóm.
  const SpyPopoverItem.divider() : this.header('');

  final T? value;
  final String label;
  final IconData? icon;
  final Widget? leading;
  final bool selected;
  final bool danger;
}

/// Menu chọn một mục, mở cạnh [anchorContext].
Future<T?> showSpyAnchoredPopover<T>({
  required BuildContext anchorContext,
  required SpyPalette palette,
  required List<SpyPopoverItem<T>> items,
  bool openUpward = false,
  bool alignRight = false,
  bool beside = false,
  double minWidth = 200,
  double maxWidth = 280,
  double offsetY = 6,
}) => showSpyPopoverPanel<T>(
  anchorContext: anchorContext,
  palette: palette,
  openUpward: openUpward,
  alignRight: alignRight,
  beside: beside,
  minWidth: minWidth,
  maxWidth: maxWidth,
  offsetY: offsetY,
  builder: (context, animation) => IntrinsicWidth(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in items.indexed)
          _Cascade(
            animation: animation,
            order: index / items.length,
            child: _buildItem(context, palette, item),
          ),
      ],
    ),
  ),
);

Widget _buildItem<T>(
  BuildContext context,
  SpyPalette palette,
  SpyPopoverItem<T> item,
) {
  final value = item.value;
  if (value != null) {
    return _PopoverItemRow<T>(
      item: item,
      palette: palette,
      onTap: () {
        final nav = Navigator.of(context);
        if (ModalRoute.of(context)?.isCurrent == true && nav.canPop()) {
          nav.pop(value);
        }
      },
    );
  }
  if (item.label.isEmpty) {
    return Divider(height: 9, indent: 10, endIndent: 10, color: palette.border);
  }
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: Text(
      item.label,
      style: TextStyle(fontSize: 14, color: palette.textMuted),
    ),
  );
}

/// Tấm kính nổi cạnh [anchorContext], hiện ra bằng hiệu ứng hạt pixel từ đúng
/// nút vừa bấm. Tự lật lên hoặc xuống khi phía kia không đủ chỗ.
Future<T?> showSpyPopoverPanel<T>({
  required BuildContext anchorContext,
  required SpyPalette palette,
  required Widget Function(BuildContext context, Animation<double> animation)
  builder,
  bool openUpward = false,
  bool alignRight = false,
  bool beside = false,
  double minWidth = 200,
  double maxWidth = 280,
  double offsetY = 6,
}) {
  final box = anchorContext.findRenderObject() as RenderBox?;
  if (box == null) return Future<T?>.value(null);
  final anchor = box.localToGlobal(Offset.zero) & box.size;
  final still = MediaQuery.disableAnimationsOf(anchorContext);

  return Navigator.of(anchorContext, rootNavigator: true).push<T>(
    SpyPopupRoute<T>(
      still: still,
      pageBuilder: (dialogContext, animation, _) => CustomSingleChildLayout(
        delegate: _PopoverLayout(
          anchor: anchor,
          openUpward: openUpward,
          alignRight: alignRight,
          beside: beside,
          gap: offsetY,
        ),
        child: _GrainPanel(
          animation: animation,
          palette: palette,
          anchor: anchor,
          minWidth: minWidth,
          maxWidth: maxWidth,
          child: builder(dialogContext, animation),
        ),
      ),
    ),
  );
}

class _PopoverLayout extends SingleChildLayoutDelegate {
  const _PopoverLayout({
    required this.anchor,
    required this.openUpward,
    required this.alignRight,
    required this.beside,
    required this.gap,
  });

  final Rect anchor;
  final bool openUpward;
  final bool alignRight;
  final bool beside;
  final double gap;

  static const double _edge = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final height = constraints.maxHeight;
    final room = beside
        ? height - _edge * 2
        : math.max(anchor.top, height - anchor.bottom) - gap - _edge;
    return BoxConstraints(
      maxWidth: math.max(0, constraints.maxWidth - _edge * 2),
      maxHeight: math.max(120, room),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    double fit(double value, double max) =>
        value.clamp(_edge, math.max(_edge, max - _edge)).toDouble();
    final x = beside
        ? anchor.right + 22
        : (alignRight ? anchor.right - child.width : anchor.left);
    final above = anchor.top - gap - child.height;
    final below = anchor.bottom + gap;
    final double y;
    if (beside) {
      y = anchor.top;
    } else if (openUpward) {
      y = above >= _edge ? above : below;
    } else {
      y = below + child.height <= size.height - _edge ? below : above;
    }
    return Offset(
      fit(x, size.width - child.width),
      fit(y, size.height - child.height),
    );
  }

  @override
  bool shouldRelayout(_PopoverLayout old) => old.anchor != anchor;
}

class _GrainPanel extends StatefulWidget {
  const _GrainPanel({
    required this.animation,
    required this.palette,
    required this.anchor,
    required this.minWidth,
    required this.maxWidth,
    required this.child,
  });

  final Animation<double> animation;
  final SpyPalette palette;
  final Rect anchor;
  final double minWidth;
  final double maxWidth;
  final Widget child;

  @override
  State<_GrainPanel> createState() => _GrainPanelState();
}

class _GrainPanelState extends State<_GrainPanel> {
  Alignment _origin = Alignment.topCenter;

  @override
  void initState() {
    super.initState();
    // Sau khi xếp chỗ xong mới biết nút bấm nằm phía nào của tấm kính.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = context.findRenderObject() as RenderBox?;
      if (!mounted || box == null || !box.hasSize) return;
      final button = box.globalToLocal(widget.anchor.center);
      setState(() {
        _origin = Alignment(
          (button.dx / box.size.width * 2 - 1).clamp(-1, 1),
          (button.dy / box.size.height * 2 - 1).clamp(-1, 1),
        );
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final panel = p.isLiquidGlass
        ? ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: widget.minWidth,
              maxWidth: widget.maxWidth,
            ),
            child: SpyGlass(
              palette: p,
              radius: 20,
              rim: 4,
              child: Material(
                type: MaterialType.transparency,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(6),
                  child: widget.child,
                ),
              ),
            ),
          )
        : Container(
            constraints: BoxConstraints(
              minWidth: widget.minWidth,
              maxWidth: widget.maxWidth,
            ),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: p.dialogSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: p.isLight ? 0.14 : 0.48,
                  ),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(6),
                child: widget.child,
              ),
            ),
          );
    return SpyGrainReveal(
      animation: widget.animation,
      grain: p.textPrimary,
      front: p.accent,
      origin: _origin,
      child: panel,
    );
  }
}

/// Các dòng hiện lần lượt từ trên xuống sau khi tấm kính đã đông.
class _Cascade extends StatelessWidget {
  const _Cascade({
    required this.animation,
    required this.order,
    required this.child,
  });

  final Animation<double> animation;
  final double order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = 0.45 + order * 0.3;
    final shown = CurvedAnimation(
      parent: animation,
      curve: Interval(start, start + 0.25, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: shown,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.24),
          end: Offset.zero,
        ).animate(shown),
        child: child,
      ),
    );
  }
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: item.selected
                ? p.accent.withValues(alpha: 0.14)
                : (_hovered
                      ? (p.isLight
                            ? const Color(0x0D000000)
                            : const Color(0x14FFFFFF))
                      : Colors.transparent),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              if (item.leading != null) ...[
                item.leading!,
                const SizedBox(width: 10),
              ] else if (item.icon != null) ...[
                Icon(
                  item.icon,
                  size: 20,
                  color: item.selected
                      ? p.accent
                      : item.danger
                      ? p.danger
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
                    fontSize: 15,
                    fontWeight: item.selected
                        ? FontWeight.w700
                        : FontWeight.w600,
                    color: item.selected
                        ? p.accent
                        : item.danger
                        ? p.danger
                        : (active ? p.textPrimary : p.textSecondary),
                  ),
                ),
              ),
              if (item.selected) ...[
                const SizedBox(width: 8),
                Icon(Icons.check_rounded, size: 20, color: p.accent),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
