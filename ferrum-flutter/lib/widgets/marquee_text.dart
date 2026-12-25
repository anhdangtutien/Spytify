import 'package:material_ui/material_ui.dart';

/// Chữ một dòng: bình thường thu gọn bằng dấu ba chấm, rê chuột vào thì chạy
/// ngang để đọc hết.
class MarqueeText extends StatefulWidget {
  const MarqueeText(
    this.text, {
    super.key,
    required this.style,
    this.pixelsPerSecond = 40,
    this.gap = 40,
  });

  final String text;
  final TextStyle style;
  final double pixelsPerSecond;
  final double gap;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scroll = AnimationController(vsync: this);
  double _cycleWidth = 0;
  bool _scrolling = false;

  @override
  void didUpdateWidget(MarqueeText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _stop();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _start() {
    if (_cycleWidth <= 0 || MediaQuery.disableAnimationsOf(context)) return;
    setState(() => _scrolling = true);
    _scroll.repeat(
      period: Duration(
        milliseconds: (_cycleWidth / widget.pixelsPerSecond * 1000).round(),
      ),
    );
  }

  void _stop() {
    _scroll.stop();
    _scrolling = false;
  }

  @override
  Widget build(BuildContext context) {
    // Đo bằng đúng font sẽ vẽ, nếu không chiều cao lệch và chữ bị cắt chân.
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = painter.width;
        final height = painter.height;
        painter.dispose();
        final overflows = width > constraints.maxWidth + 1;
        _cycleWidth = overflows ? width + widget.gap : 0;

        final still = Text(
          widget.text,
          style: style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
        return MouseRegion(
          onEnter: (_) => _start(),
          onExit: (_) => setState(_stop),
          child: overflows && _scrolling
              ? SizedBox(
                  width: constraints.maxWidth,
                  height: height,
                  child: _scrollingText(style),
                )
              : still,
        );
      },
    );
  }

  Widget _scrollingText(TextStyle style) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => const LinearGradient(
        colors: [
          Color(0x00000000),
          Color(0xFF000000),
          Color(0xFF000000),
          Color(0x00000000),
        ],
        stops: [0, 0.06, 0.9, 1],
      ).createShader(bounds),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          maxWidth: double.infinity,
          child: AnimatedBuilder(
            animation: _scroll,
            builder: (context, child) => Transform.translate(
              offset: Offset(-_scroll.value * _cycleWidth, 0),
              child: child,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.text, style: style, maxLines: 1),
                SizedBox(width: widget.gap),
                Text(widget.text, style: style, maxLines: 1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
