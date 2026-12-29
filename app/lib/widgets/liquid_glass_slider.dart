import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Thanh trượt hiệu ứng Liquid Glass kiểu MeeTune / iOS 26:
/// - Chuyển động lò xo (`SpringSimulation`) kèm kéo giãn giọt nước theo vận tốc.
/// - Hỗ trợ kéo ngón tay trực tiếp (drag-scrub) dọc theo thanh điều hướng.
/// - Mục đang chọn là một vệt sáng trên mặt kính ([SpyGlassSelection]).
class LiquidGlassSlidingBar extends StatefulWidget {
  const LiquidGlassSlidingBar({
    super.key,
    required this.palette,
    required this.itemCount,
    required this.selectedIndex,
    required this.child,
    this.axis = Axis.horizontal,
    this.radius = 24,
    this.inset = const EdgeInsets.all(2),
    this.itemSpacing = 0,
    this.enableDragScrub = false,
    this.onSelectIndex,
  });

  final SpyPalette palette;
  final int itemCount;

  /// Chỉ số mục đang chọn (`< 0` để ẩn viên kính trượt).
  final int selectedIndex;
  final Widget child;
  final Axis axis;
  final double radius;
  final EdgeInsets inset;
  final double itemSpacing;
  final bool enableDragScrub;
  final ValueChanged<int>? onSelectIndex;

  @override
  State<LiquidGlassSlidingBar> createState() => _LiquidGlassSlidingBarState();
}

class _LiquidGlassSlidingBarState extends State<LiquidGlassSlidingBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController.unbounded(
    vsync: this,
    value: widget.selectedIndex < 0 ? 0.0 : widget.selectedIndex.toDouble(),
  );
  bool _dragging = false;
  double _velocity = 0.0;
  double _lastValue = 0.0;
  int _lastTickMicros = 0;

  static const _spring = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 23.0,
  );

  @override
  void initState() {
    super.initState();
    _lastValue = _ctrl.value;
    _ctrl.addListener(_onAnimTick);
  }

  void _onAnimTick() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final dt = _lastTickMicros == 0
        ? 0.016
        : ((now - _lastTickMicros) / 1e6).clamp(0.004, 0.05);
    _lastTickMicros = now;
    final rawVel = (_ctrl.value - _lastValue) / dt;
    _lastValue = _ctrl.value;
    _velocity = _velocity * 0.65 + rawVel * 0.35;
  }

  @override
  void didUpdateWidget(covariant LiquidGlassSlidingBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging &&
        widget.selectedIndex >= 0 &&
        widget.selectedIndex != oldWidget.selectedIndex) {
      _animateTo(widget.selectedIndex.toDouble());
    }
  }

  void _animateTo(double target, {double initialVelocity = 0.0}) {
    final sim = SpringSimulation(
      _spring,
      _ctrl.value,
      target.clamp(0.0, math.max(0, widget.itemCount - 1).toDouble()),
      initialVelocity.clamp(-12.0, 12.0),
    );
    _ctrl.animateWith(sim);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onAnimTick);
    _ctrl.dispose();
    super.dispose();
  }

  void _handleDragStart(DragStartDetails details, double span) {
    if (!widget.enableDragScrub || widget.itemCount <= 1 || span <= 0) return;
    _ctrl.stop();
    setState(() => _dragging = true);
    _updateDrag(details.localPosition, span);
  }

  void _handleDragUpdate(DragUpdateDetails details, double span) {
    if (!_dragging || span <= 0) return;
    _updateDrag(details.localPosition, span);
  }

  void _updateDrag(Offset localPos, double span) {
    final coord = widget.axis == Axis.horizontal ? localPos.dx : localPos.dy;
    final slotSize = span / widget.itemCount;
    final idx = ((coord - slotSize * 0.5) / slotSize).clamp(
      0.0,
      (widget.itemCount - 1).toDouble(),
    );
    _ctrl.value = idx;
  }

  void _handleDragEnd(DragEndDetails details, double span) {
    if (!_dragging) return;
    final primaryVel = widget.axis == Axis.horizontal
        ? details.velocity.pixelsPerSecond.dx
        : details.velocity.pixelsPerSecond.dy;
    final slotSize = span / math.max(1, widget.itemCount);
    final slotVel = slotSize > 0 ? primaryVel / slotSize : 0.0;
    final snapped = (_ctrl.value + slotVel * 0.06).round().clamp(
      0,
      widget.itemCount - 1,
    );
    setState(() => _dragging = false);
    _animateTo(snapped.toDouble(), initialVelocity: slotVel);
    if (snapped != widget.selectedIndex) {
      widget.onSelectIndex?.call(snapped);
    }
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    if (widget.selectedIndex >= 0) {
      _animateTo(widget.selectedIndex.toDouble());
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.itemCount;
    final showPill = count > 0 && (widget.selectedIndex >= 0 || _dragging);

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalW = constraints.maxWidth;
        final totalH = constraints.maxHeight;
        final span = widget.axis == Axis.horizontal ? totalW : totalH;

        Widget content = Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            if (showPill && totalW.isFinite && totalH.isFinite)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _ctrl,
                    builder: (context, _) {
                      final pos = _ctrl.value.clamp(
                        0.0,
                        math.max(0, count - 1).toDouble(),
                      );
                      final vel = _dragging
                          ? _velocity.clamp(-6.0, 6.0)
                          : (_ctrl.isAnimating ? _velocity.clamp(-8.0, 8.0) : 0.0);
                      final speed = vel.abs();
                      final stretch = 1.0 + (speed * 0.024).clamp(0.0, 0.22);
                      final squash = 1.0 - (speed * 0.010).clamp(0.0, 0.07);
                      final dragBoost = _dragging ? 1.06 : 1.0;

                      final double pillW;
                      final double pillH;
                      final double left;
                      final double top;
                      if (widget.axis == Axis.horizontal) {
                        final usableW =
                            totalW - widget.itemSpacing * math.max(0, count - 1);
                        final slotW = usableW / count;
                        pillW = (slotW - widget.inset.horizontal).clamp(
                          12.0,
                          totalW,
                        );
                        pillH = (totalH - widget.inset.vertical).clamp(
                          12.0,
                          totalH,
                        );
                        left =
                            pos * (slotW + widget.itemSpacing) +
                            widget.inset.left;
                        top = widget.inset.top;
                      } else {
                        final usableH =
                            totalH - widget.itemSpacing * math.max(0, count - 1);
                        final slotH = usableH / count;
                        pillW = (totalW - widget.inset.horizontal).clamp(
                          12.0,
                          totalW,
                        );
                        pillH = (slotH - widget.inset.vertical).clamp(
                          12.0,
                          totalH,
                        );
                        left = widget.inset.left;
                        top =
                            pos * (slotH + widget.itemSpacing) +
                            widget.inset.top;
                      }

                      final scaleX =
                          (widget.axis == Axis.horizontal ? stretch : squash) *
                          dragBoost;
                      final scaleY =
                          (widget.axis == Axis.vertical ? stretch : squash) *
                          dragBoost;

                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: left,
                            top: top,
                            width: pillW,
                            height: pillH,
                            child: Transform.scale(
                              scaleX: scaleX,
                              scaleY: scaleY,
                              child: SpyGlassSelection(
                                radius: widget.radius,
                                pressed: _dragging,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            widget.child,
          ],
        );

        if (!widget.enableDragScrub) return content;

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: widget.axis == Axis.horizontal
              ? (d) => _handleDragStart(d, span)
              : null,
          onHorizontalDragUpdate: widget.axis == Axis.horizontal
              ? (d) => _handleDragUpdate(d, span)
              : null,
          onHorizontalDragEnd: widget.axis == Axis.horizontal
              ? (d) => _handleDragEnd(d, span)
              : null,
          onHorizontalDragCancel: widget.axis == Axis.horizontal
              ? _handleDragCancel
              : null,
          onVerticalDragStart: widget.axis == Axis.vertical
              ? (d) => _handleDragStart(d, span)
              : null,
          onVerticalDragUpdate: widget.axis == Axis.vertical
              ? (d) => _handleDragUpdate(d, span)
              : null,
          onVerticalDragEnd: widget.axis == Axis.vertical
              ? (d) => _handleDragEnd(d, span)
              : null,
          onVerticalDragCancel: widget.axis == Axis.vertical
              ? _handleDragCancel
              : null,
          child: content,
        );
      },
    );
  }
}
