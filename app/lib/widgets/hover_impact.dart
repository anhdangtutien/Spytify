import 'package:material_ui/material_ui.dart';

/// Lightweight tactile hover wrapper adding smooth scale, border/fill shift,
/// and subtle accent glow without disturbing existing click handlers.
class SpyHoverImpact extends StatefulWidget {
  const SpyHoverImpact({
    super.key,
    required this.child,
    this.scale = 1.04,
    this.glowColor,
    this.glowAlpha = 0.28,
    this.glowBlur = 14,
    this.borderRadius,
    this.circle = false,
    this.duration = const Duration(milliseconds: 140),
  });

  final Widget child;
  final double scale;
  final Color? glowColor;
  final double glowAlpha;
  final double glowBlur;
  final BorderRadius? borderRadius;
  final bool circle;
  final Duration duration;

  @override
  State<SpyHoverImpact> createState() => _SpyHoverImpactState();
}

class _SpyHoverImpactState extends State<SpyHoverImpact> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final glow = widget.glowColor;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? widget.scale : 1.0,
        duration: widget.duration,
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: widget.duration,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.circle
                ? null
                : (widget.borderRadius ?? BorderRadius.circular(999)),
            boxShadow: _hovered && glow != null
                ? [
                    BoxShadow(
                      color: glow.withValues(alpha: widget.glowAlpha),
                      blurRadius: widget.glowBlur,
                      spreadRadius: 0.5,
                    ),
                  ]
                : const [],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
