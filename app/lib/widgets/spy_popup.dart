import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:material_ui/material_ui.dart'
    hide AlertDialog, Dialog, showDialog;
import 'package:spytify_ferrum/widgets/spy_grain_reveal.dart';
import 'package:spytify_ferrum/widgets/spy_swipe_close.dart';

/// Thay cho showDialog của Material trong toàn app: hộp thoại kết từ hạt pixel
/// khi mở. Đóng thì tan đi, riêng trên điện thoại thì trượt xuống.
Future<T?> showDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? barrierColor,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push<T>(
    SpyPopupRoute<T>(
      still: MediaQuery.disableAnimationsOf(context),
      slides: spyPopupSlides(context),
      barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.6),
      barrierDismissible: barrierDismissible,
      pageBuilder: (_, _, _) => themes.wrap(Builder(builder: builder)),
    ),
  );
}

/// Route của mọi popup và hộp thoại: đóng nhanh gấp đôi lúc mở.
class SpyPopupRoute<T> extends RawDialogRoute<T> with SpySlideRoute<T> {
  SpyPopupRoute({
    required super.pageBuilder,
    required bool still,
    this.slides = false,
    super.barrierColor = Colors.transparent,
    super.barrierDismissible,
    String? barrierLabel,
  }) : _closing = still
           ? Duration.zero
           : slides
           ? kSlideOut
           : kGrainRevealOut,
       super(
         barrierLabel: barrierLabel ?? tr('Đóng', 'Close'),
         transitionDuration: still ? Duration.zero : kGrainRevealIn,
         transitionBuilder: (_, _, _, child) => child,
       );

  /// Kéo xuống để đóng và trượt xuống khi đóng.
  @override
  final bool slides;

  final Duration _closing;

  @override
  Duration get reverseTransitionDuration => _closing;
}

/// Thay cho Dialog của Material: cả tấm nền lẫn nội dung cùng hiện ra từ hạt.
class Dialog extends StatelessWidget {
  const Dialog({
    super.key,
    this.backgroundColor,
    this.insetPadding,
    this.shape,
    this.alignment,
    this.clipBehavior = Clip.antiAlias,
    this.swipeToClose = true,
    this.child,
  });

  static const _defaultInset = EdgeInsets.symmetric(
    horizontal: 40,
    vertical: 24,
  );

  final Color? backgroundColor;
  final EdgeInsets? insetPadding;
  final ShapeBorder? shape;
  final AlignmentGeometry? alignment;
  final Clip clipBehavior;

  /// Cho kéo xuống để đóng trên điện thoại.
  final bool swipeToClose;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Nền trong suốt nghĩa là nội dung tự vẽ tấm nền và viền của nó.
    final bare = backgroundColor == Colors.transparent;
    final panel = Material(
      color: backgroundColor ?? theme.dialogTheme.backgroundColor,
      surfaceTintColor: Colors.transparent,
      shape:
          shape ??
          (bare
              ? null
              : RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                  side: BorderSide(color: theme.dividerColor),
                )),
      clipBehavior: bare ? Clip.none : clipBehavior,
      child: child,
    );
    final route = ModalRoute.of(context);
    // Hộp thoại phủ kín màn hình tự chừa chỗ cho tai thỏ và thanh trạng thái.
    final inset = insetPadding ?? _defaultInset;
    final safe = MediaQuery.paddingOf(context);
    final clear = inset == EdgeInsets.zero
        ? inset
        : EdgeInsets.fromLTRB(
            math.max(inset.left, safe.left),
            math.max(inset.top, safe.top + 8),
            math.max(inset.right, safe.right),
            math.max(inset.bottom, safe.bottom),
          );
    final colors = theme.colorScheme;
    Widget place(Widget panel) => material.Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: clear,
      alignment: alignment,
      child: panel,
    );
    if (route is! SpyPopupRoute) {
      return place(
        SpyGrainEntrance(
          grain: colors.onSurface,
          front: colors.primary,
          child: panel,
        ),
      );
    }
    Widget reveal(Animation<double> animation) => SpyGrainReveal(
      animation: animation,
      grain: colors.onSurface,
      front: colors.primary,
      child: panel,
    );
    if (!route.slides) return place(reveal(route.animation!));
    return SpySlideOut(
      route: route,
      builder: (_, sliding) => place(
        SpySwipeClose(
          route: route,
          enabled: swipeToClose && route.barrierDismissible,
          child: reveal(sliding ? kAlwaysCompleteAnimation : route.animation!),
        ),
      ),
    );
  }
}

/// Thay cho AlertDialog của Material, cùng dáng với SpyDialog.
class AlertDialog extends StatelessWidget {
  const AlertDialog({
    super.key,
    required this.title,
    this.content,
    this.actions = const [],
  });

  final Widget title;
  final Widget? content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            title,
            if (content != null) ...[
              const SizedBox(height: 16),
              Flexible(child: content!),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 10,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
