import 'dart:ui' as ui;

import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// nằm trong ảnh. Chế độ kính lỏng thì tối dần mềm thay cho hạt.
class SpyMixCover extends StatelessWidget {
  const SpyMixCover({
    super.key,
    required this.palette,
    required this.title,
    required this.subtitle,
    required this.covers,
    required this.titleSize,
    this.titleLines = 2,
    this.playSpace = false,
  });

  final SpyPalette palette;
  final String title;
  final String subtitle;
  final List<({String? url, String label})> covers;
  final double titleSize;
  final int titleLines;

  /// Chừa góc phải dưới cho nút phát.
  final bool playSpace;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final cover in covers)
            Expanded(
              child: SpyArt(
                palette: palette,
                url: cover.url,
                label: cover.label,
                radius: 0,
              ),
            ),
        ],
      ),
      if (palette.isLiquidGlass)
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.3, 0.62, 1],
              colors: [Color(0x00000000), Color(0x99000000), Color(0xE0000000)],
            ),
          ),
        )
      else
        const RepaintBoundary(child: CustomPaint(painter: _PixelFade())),
      Positioned(
        left: playSpace ? 16 : 14,
        right: playSpace ? 76 : 12,
        bottom: playSpace ? 16 : 13,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: titleLines,
              overflow: TextOverflow.ellipsis,
              style: spyDisplayStyle(
                palette,
                size: titleSize,
              ).copyWith(color: Colors.white, height: 1.08),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                height: 1.3,
                color: Color(0xE6FFFFFF),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// Ảnh tan thành hạt vuông: càng xuống dưới càng đen.
class _PixelFade extends CustomPainter {
  const _PixelFade();

  static const _cell = 5.0;

  /// Ma trận Bayer 4x4, để hạt rải đều thay vì mờ dần.
  static const _bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];

  @override
  void paint(Canvas canvas, Size size) {
    final dots = <Offset>[];
    final from = size.height * 0.34;
    final to = size.height * 0.8;
    for (var row = (from / _cell).floor(); row * _cell < to; row++) {
      final fade = (row * _cell - from) / (to - from);
      for (var col = 0; col * _cell < size.width; col++) {
        if (fade > (_bayer[(row & 3) * 4 + (col & 3)] + 0.5) / 16) {
          dots.add(Offset((col + 0.5) * _cell, (row + 0.5) * _cell));
        }
      }
    }
    final black = Paint()
      ..color = Colors.black
      ..isAntiAlias = false
      ..strokeWidth = _cell;
    canvas
      // Tối nhẹ phía sau hạt, để chữ luôn rõ trên ảnh sáng.
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.3, 0.75],
            colors: [Color(0x00000000), Color(0xB3000000)],
          ).createShader(Offset.zero & size),
      )
      ..drawPoints(ui.PointMode.points, dots, black)
      ..drawRect(
        Rect.fromLTRB(0, (to / _cell).ceil() * _cell, size.width, size.height),
        black,
      );
  }

  @override
  bool shouldRepaint(_PixelFade old) => false;
}
