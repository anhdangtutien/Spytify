import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Horizontal shelf with the reference hover carousel arrows on both sides.
class SpyShelf extends StatefulWidget {
  const SpyShelf({
    super.key,
    required this.palette,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.separatorWidth = 14,
    this.padding = const EdgeInsets.symmetric(vertical: 2),
    this.scrollStep = 680,
  });

  final SpyPalette palette;
  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double separatorWidth;
  final EdgeInsets padding;
  final double scrollStep;

  @override
  State<SpyShelf> createState() => _SpyShelfState();
}

class _SpyShelfState extends State<SpyShelf> {
  final ScrollController _scrollController = ScrollController();
  bool _hovering = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _scrollBy(double delta) async {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset + delta).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    await _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _arrow({required bool left}) {
    final p = widget.palette;
    final enabled = _hovering;
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: IgnorePointer(
        ignoring: !enabled,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () =>
                _scrollBy(left ? -widget.scrollStep : widget.scrollStep),
            customBorder: const CircleBorder(),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.isLight
                    ? const Color(0xD9FFFFFF)
                    : const Color(0xBF000000),
                border: Border.all(
                  color: p.isLight
                      ? const Color(0x1F0F172A)
                      : const Color(0x26FFFFFF),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: p.isLight ? 0.16 : 0.45,
                    ),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Icon(
                left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                size: 20,
                color: p.isLight ? const Color(0xFF0F172A) : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            height: widget.height,
            child: ListView.separated(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              padding: widget.padding,
              itemCount: widget.itemCount,
              separatorBuilder: (_, _) =>
                  SizedBox(width: widget.separatorWidth),
              itemBuilder: widget.itemBuilder,
            ),
          ),
          Positioned(
            left: 6,
            top: widget.height * 0.38 - 18,
            child: _arrow(left: true),
          ),
          Positioned(
            right: 6,
            top: widget.height * 0.38 - 18,
            child: _arrow(left: false),
          ),
        ],
      ),
    );
  }
}
