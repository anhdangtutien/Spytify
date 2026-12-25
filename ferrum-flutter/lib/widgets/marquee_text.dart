import 'dart:async';

import 'package:material_ui/material_ui.dart';

class MarqueeText extends StatefulWidget {
  const MarqueeText(
    this.text, {
    super.key,
    required this.style,
    this.pauseDuration = const Duration(milliseconds: 1200),
    this.pixelsPerSecond = 34.0,
    this.gap = 40.0,
  });

  final String text;
  final TextStyle style;
  final Duration pauseDuration;
  final double pixelsPerSecond;
  final double gap;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _pauseTimer;
  double _cycleWidth = 0;
  String? _activeKey;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _generation++;
    _pauseTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _syncAnimation({
    required bool overflows,
    required double cycleWidth,
    required String key,
  }) {
    if (!overflows || cycleWidth <= 0) {
      _generation++;
      _pauseTimer?.cancel();
      _pauseTimer = null;
      if (_controller.isAnimating || _controller.value != 0) {
        _controller.stop();
        _controller.value = 0;
      }
      _activeKey = null;
      _cycleWidth = 0;
      return;
    }

    if (_activeKey == key && (_cycleWidth - cycleWidth).abs() < 0.5) {
      return;
    }

    _activeKey = key;
    _cycleWidth = cycleWidth;
    final gen = ++_generation;
    _pauseTimer?.cancel();
    _controller
      ..stop()
      ..value = 0;

    final speed = widget.pixelsPerSecond <= 0 ? 34.0 : widget.pixelsPerSecond;
    final durationMs = ((cycleWidth / speed) * 1000).round().clamp(1200, 60000);
    _controller.duration = Duration(milliseconds: durationMs);

    void scheduleNext() {
      if (!mounted || gen != _generation) return;
      _pauseTimer?.cancel();
      _pauseTimer = Timer(widget.pauseDuration, () async {
        if (!mounted || gen != _generation) return;
        try {
          await _controller.forward(from: 0);
        } catch (_) {
          return;
        }
        if (!mounted || gen != _generation) return;
        _controller.value = 0;
        scheduleNext();
      });
    }

    scheduleNext();
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: textDirection,
          textScaler: textScaler,
        )..layout();

        final textWidth = painter.width;
        final overflows =
            constraints.maxWidth.isFinite &&
            textWidth > constraints.maxWidth + 1.0;

        if (!overflows) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _syncAnimation(overflows: false, cycleWidth: 0, key: '');
          });
          return Text(
            widget.text,
            style: widget.style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }

        final cycleWidth = textWidth + widget.gap;
        final key =
            '${widget.text}|${widget.style.fontSize}|${widget.style.fontWeight}|$cycleWidth';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _syncAnimation(
            overflows: true,
            cycleWidth: cycleWidth,
            key: key,
          );
        });

        final lineHeight = painter.height;
        return ClipRect(
          child: SizedBox(
            width: constraints.maxWidth,
            height: lineHeight,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final dx = -_controller.value * cycleWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: dx,
                      top: 0,
                      child: child!,
                    ),
                  ],
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.text, style: widget.style, maxLines: 1),
                  SizedBox(width: widget.gap),
                  Text(widget.text, style: widget.style, maxLines: 1),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
