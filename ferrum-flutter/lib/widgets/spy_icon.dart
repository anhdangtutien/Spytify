import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Crisp, resolution-independent vector icons rendered directly via
/// [CustomPainter] on a normalized 24×24 coordinate space (Lucide + Spytify
/// brand marks), avoiding downscaling blur of 96×96 PNGs on desktop DPI.
class SpyIcon extends StatelessWidget {
  const SpyIcon(
    this.name, {
    super.key,
    required this.color,
    this.size = 18,
    this.semanticLabel,
  });

  final String name;
  final Color color;
  final double size;
  final String? semanticLabel;

  static String asset(String name) => 'assets/icons/$name.png';

  static const Set<String> _supportedVectors = {
    'audio-lines',
    'audio-settings',
    'audius',
    'chevron-down',
    'chevron-left',
    'chevron-right',
    'close',
    'copy',
    'ellipsis',
    'folder',
    'globe',
    'hard-drive',
    'headphones',
    'heart',
    'home',
    'layers',
    'lyrics',
    'mini-player',
    'minus',
    'music',
    'palette',
    'panel-left-close',
    'pause',
    'play',
    'queue',
    'repeat',
    'repeat-one',
    'search',
    'settings',
    'shuffle',
    'skip-back',
    'skip-forward',
    'soundcloud',
    'square',
    'trending-up',
    'user',
    'volume',
    'volume-x',
    'x',
    'youtube',
  };

  @override
  Widget build(BuildContext context) {
    final Widget icon;
    if (_supportedVectors.contains(name)) {
      icon = RepaintBoundary(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            size: Size.square(size),
            painter: _SpyVectorIconPainter(name: name, color: color),
          ),
        ),
      );
    } else {
      icon = Image.asset(
        asset(name),
        width: size,
        height: size,
        fit: BoxFit.contain,
        color: color,
        colorBlendMode: BlendMode.srcIn,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        semanticLabel: semanticLabel,
      );
    }

    if (semanticLabel != null && _supportedVectors.contains(name)) {
      return Semantics(label: semanticLabel, child: icon);
    }
    return icon;
  }
}

class _SpyVectorIconPainter extends CustomPainter {
  const _SpyVectorIconPainter({required this.name, required this.color});

  final String name;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 24.0;
    if (scale <= 0) return;

    canvas.save();
    canvas.translate(
      (size.width - 24.0 * scale) / 2,
      (size.height - 24.0 * scale) / 2,
    );
    canvas.scale(scale, scale);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.95
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    switch (name) {
      case 'audio-lines':
        _drawLines(canvas, stroke, const [
          (2, 10, 2, 13),
          (6, 6, 6, 17),
          (10, 3, 10, 21),
          (14, 8, 14, 15),
          (18, 5, 18, 18),
          (22, 10, 22, 13),
        ]);
      case 'audio-settings':
        _drawLines(canvas, stroke, const [
          (21, 5, 14, 5),
          (10, 5, 3, 5),
          (21, 12, 12, 12),
          (8, 12, 3, 12),
          (21, 19, 16, 19),
          (12, 19, 3, 19),
          (14, 2.5, 14, 7.5),
          (8, 9.5, 8, 14.5),
          (16, 16.5, 16, 21.5),
        ]);
      case 'audius':
        final hex = Path()
          ..moveTo(12, 2.5)
          ..lineTo(20.2, 7.2)
          ..lineTo(20.2, 16.8)
          ..lineTo(12, 21.5)
          ..lineTo(3.8, 16.8)
          ..lineTo(3.8, 7.2)
          ..close();
        canvas.drawPath(hex, stroke);
        final inner = Path()
          ..moveTo(9, 15.5)
          ..lineTo(12, 8)
          ..lineTo(15, 15.5);
        canvas.drawPath(inner, stroke);
        canvas.drawLine(const Offset(9.8, 13.3), const Offset(14.2, 13.3), stroke);
      case 'chevron-down':
        _drawPolyline(canvas, stroke, const [(6, 9), (12, 15), (18, 9)]);
      case 'chevron-left':
        _drawPolyline(canvas, stroke, const [(15, 18), (9, 12), (15, 6)]);
      case 'chevron-right':
        _drawPolyline(canvas, stroke, const [(9, 18), (15, 12), (9, 6)]);
      case 'close':
      case 'x':
        canvas.drawLine(const Offset(18, 6), const Offset(6, 18), stroke);
        canvas.drawLine(const Offset(6, 6), const Offset(18, 18), stroke);
      case 'copy':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8.5, 8.5, 12.5, 12.5),
            const Radius.circular(2.2),
          ),
          stroke,
        );
        final back = Path()
          ..moveTo(5.5, 15.5)
          ..lineTo(4.8, 15.5)
          ..quadraticBezierTo(3, 15.5, 3, 13.7)
          ..lineTo(3, 4.8)
          ..quadraticBezierTo(3, 3, 4.8, 3)
          ..lineTo(13.7, 3)
          ..quadraticBezierTo(15.5, 3, 15.5, 4.8)
          ..lineTo(15.5, 5.5);
        canvas.drawPath(back, stroke);
      case 'ellipsis':
        canvas.drawCircle(const Offset(5, 12), 1.6, fill);
        canvas.drawCircle(const Offset(12, 12), 1.6, fill);
        canvas.drawCircle(const Offset(19, 12), 1.6, fill);
      case 'folder':
        final folder = Path()
          ..moveTo(3, 6.5)
          ..quadraticBezierTo(3, 4.5, 5, 4.5)
          ..lineTo(9.2, 4.5)
          ..lineTo(11.3, 7)
          ..lineTo(19, 7)
          ..quadraticBezierTo(21, 7, 21, 9)
          ..lineTo(21, 17.5)
          ..quadraticBezierTo(21, 19.5, 19, 19.5)
          ..lineTo(5, 19.5)
          ..quadraticBezierTo(3, 19.5, 3, 17.5)
          ..close();
        canvas.drawPath(folder, stroke);
      case 'globe':
        canvas.drawCircle(const Offset(12, 12), 9.5, stroke);
        canvas.drawLine(const Offset(2.8, 12), const Offset(21.2, 12), stroke);
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(12, 12), width: 8.5, height: 19),
          stroke,
        );
      case 'hard-drive':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2.5, 13.5, 19, 6.5),
            const Radius.circular(2),
          ),
          stroke,
        );
        final top = Path()
          ..moveTo(3, 14)
          ..lineTo(5.6, 5.6)
          ..quadraticBezierTo(6.1, 4.2, 7.6, 4.2)
          ..lineTo(16.4, 4.2)
          ..quadraticBezierTo(17.9, 4.2, 18.4, 5.6)
          ..lineTo(21, 14);
        canvas.drawPath(top, stroke);
        canvas.drawCircle(const Offset(6.5, 16.8), 1.0, fill);
        canvas.drawCircle(const Offset(10, 16.8), 1.0, fill);
      case 'headphones':
        final arc = Path()
          ..moveTo(3.5, 18)
          ..lineTo(3.5, 12)
          ..arcToPoint(
            const Offset(20.5, 12),
            radius: const Radius.circular(8.5),
          )
          ..lineTo(20.5, 18);
        canvas.drawPath(arc, stroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 13.5, 3.6, 6.2),
            const Radius.circular(1.5),
          ),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(16.9, 13.5, 3.6, 6.2),
            const Radius.circular(1.5),
          ),
          stroke,
        );
      case 'heart':
        final heart = Path()
          ..moveTo(12, 20.4)
          ..cubicTo(6, 15.8, 3, 12.2, 3, 8.3)
          ..cubicTo(3, 5.3, 5.3, 3.2, 8.1, 3.2)
          ..cubicTo(9.8, 3.2, 11.2, 4.1, 12, 5.3)
          ..cubicTo(12.8, 4.1, 14.2, 3.2, 15.9, 3.2)
          ..cubicTo(18.7, 3.2, 21, 5.3, 21, 8.3)
          ..cubicTo(21, 12.2, 18, 15.8, 12, 20.4)
          ..close();
        canvas.drawPath(heart, stroke);
      case 'home':
        final house = Path()
          ..moveTo(3.5, 10.2)
          ..lineTo(12, 3.2)
          ..lineTo(20.5, 10.2)
          ..lineTo(20.5, 19.5)
          ..quadraticBezierTo(20.5, 20.8, 19.2, 20.8)
          ..lineTo(14.5, 20.8)
          ..lineTo(14.5, 14.5)
          ..lineTo(9.5, 14.5)
          ..lineTo(9.5, 20.8)
          ..lineTo(4.8, 20.8)
          ..quadraticBezierTo(3.5, 20.8, 3.5, 19.5)
          ..close();
        canvas.drawPath(house, stroke);
      case 'layers':
        final topPoly = Path()
          ..moveTo(12, 2.8)
          ..lineTo(21, 7.3)
          ..lineTo(12, 11.8)
          ..lineTo(3, 7.3)
          ..close();
        canvas.drawPath(topPoly, stroke);
        _drawPolyline(canvas, stroke, const [(3, 12), (12, 16.5), (21, 12)]);
        _drawPolyline(canvas, stroke, const [
          (3, 16.7),
          (12, 21.2),
          (21, 16.7),
        ]);
      case 'lyrics':
        canvas.drawCircle(const Offset(12, 7), 2.8, stroke);
        canvas.drawLine(const Offset(12, 9.8), const Offset(12, 16.5), stroke);
        canvas.drawLine(const Offset(7, 15), const Offset(7, 18.5), stroke);
        canvas.drawLine(const Offset(17, 15), const Offset(17, 18.5), stroke);
        canvas.drawLine(const Offset(8.5, 20.5), const Offset(15.5, 20.5), stroke);
        canvas.drawLine(const Offset(4, 6), const Offset(6.5, 6), stroke);
        canvas.drawLine(const Offset(4, 10), const Offset(6.5, 10), stroke);
      case 'mini-player':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2.5, 4, 19, 16),
            const Radius.circular(2.4),
          ),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(11.5, 11.5, 7.2, 5.2),
            const Radius.circular(1.3),
          ),
          fill,
        );
      case 'minus':
        canvas.drawLine(const Offset(5, 12), const Offset(19, 12), stroke);
      case 'music':
        canvas.drawLine(const Offset(9, 18), const Offset(9, 5), stroke);
        canvas.drawLine(const Offset(20, 16), const Offset(20, 3.2), stroke);
        canvas.drawLine(const Offset(9, 5), const Offset(20, 3.2), stroke);
        canvas.drawCircle(const Offset(6.2, 18), 2.8, stroke);
        canvas.drawCircle(const Offset(17.2, 16), 2.8, stroke);
      case 'palette':
        final pal = Path()
          ..moveTo(12, 2.5)
          ..cubicTo(6.6, 2.5, 2.5, 6.6, 2.5, 12)
          ..cubicTo(2.5, 17.4, 6.6, 21.5, 12, 21.5)
          ..cubicTo(13.4, 21.5, 14.3, 20.6, 14.3, 19.4)
          ..cubicTo(14.3, 18.8, 14.0, 18.2, 13.7, 17.8)
          ..cubicTo(13.4, 17.4, 13.2, 16.9, 13.2, 16.3)
          ..cubicTo(13.2, 15.1, 14.1, 14.2, 15.3, 14.2)
          ..lineTo(17.6, 14.2)
          ..cubicTo(19.9, 14.2, 21.5, 12.6, 21.5, 10.3)
          ..cubicTo(21.5, 5.9, 17.2, 2.5, 12, 2.5)
          ..close();
        canvas.drawPath(pal, stroke);
        canvas.drawCircle(const Offset(8, 10), 1.3, fill);
        canvas.drawCircle(const Offset(11.5, 7), 1.3, fill);
        canvas.drawCircle(const Offset(15.8, 8.2), 1.3, fill);
      case 'panel-left-close':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 3, 18, 18),
            const Radius.circular(2.4),
          ),
          stroke,
        );
        canvas.drawLine(const Offset(9, 3), const Offset(9, 21), stroke);
        _drawPolyline(canvas, stroke, const [(16, 15), (13, 12), (16, 9)]);
      case 'pause':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 5, 4.2, 14),
            const Radius.circular(1.3),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13.8, 5, 4.2, 14),
            const Radius.circular(1.3),
          ),
          fill,
        );
      case 'play':
        final playPath = Path()
          ..moveTo(6.5, 4.4)
          ..lineTo(19.5, 12)
          ..lineTo(6.5, 19.6)
          ..close();
        canvas.drawPath(playPath, fill);
        canvas.drawPath(
          playPath,
          stroke..strokeWidth = 1.2,
        );
      case 'queue':
        _drawLines(canvas, stroke, const [
          (4, 6, 19, 6),
          (4, 12, 12, 12),
          (4, 18, 10, 18),
          (18, 10.5, 18, 18),
        ]);
        canvas.drawLine(const Offset(18, 10.5), const Offset(21, 12), stroke);
        canvas.drawCircle(const Offset(15.8, 18), 2.3, stroke);
      case 'repeat':
        _drawPolyline(canvas, stroke, const [(17, 2.5), (20.5, 6), (17, 9.5)]);
        final rTop = Path()
          ..moveTo(3.5, 11)
          ..lineTo(3.5, 9)
          ..quadraticBezierTo(3.5, 6, 6.5, 6)
          ..lineTo(20, 6);
        canvas.drawPath(rTop, stroke);
        _drawPolyline(canvas, stroke, const [(7, 21.5), (3.5, 18), (7, 14.5)]);
        final rBot = Path()
          ..moveTo(20.5, 13)
          ..lineTo(20.5, 15)
          ..quadraticBezierTo(20.5, 18, 17.5, 18)
          ..lineTo(4, 18);
        canvas.drawPath(rBot, stroke);
      case 'repeat-one':
        _drawPolyline(canvas, stroke, const [(17, 2.5), (20.5, 6), (17, 9.5)]);
        final roTop = Path()
          ..moveTo(3.5, 11)
          ..lineTo(3.5, 9)
          ..quadraticBezierTo(3.5, 6, 6.5, 6)
          ..lineTo(20, 6);
        canvas.drawPath(roTop, stroke);
        _drawPolyline(canvas, stroke, const [(7, 21.5), (3.5, 18), (7, 14.5)]);
        final roBot = Path()
          ..moveTo(20.5, 13)
          ..lineTo(20.5, 15)
          ..quadraticBezierTo(20.5, 18, 17.5, 18)
          ..lineTo(4, 18);
        canvas.drawPath(roBot, stroke);
        _drawPolyline(canvas, stroke, const [(10.8, 10.6), (12.2, 9.4), (12.2, 14.6)]);
      case 'search':
        canvas.drawCircle(const Offset(10.8, 10.8), 7.2, stroke);
        canvas.drawLine(const Offset(16.1, 16.1), const Offset(20.8, 20.8), stroke);
      case 'settings':
        canvas.drawCircle(const Offset(12, 12), 3.1, stroke);
        canvas.drawCircle(const Offset(12, 12), 6.9, stroke);
        for (var i = 0; i < 8; i++) {
          final rad = i * math.pi / 4;
          final x1 = 12 + 7.2 * math.cos(rad);
          final y1 = 12 + 7.2 * math.sin(rad);
          final x2 = 12 + 10.0 * math.cos(rad);
          final y2 = 12 + 10.0 * math.sin(rad);
          canvas.drawLine(Offset(x1, y1), Offset(x2, y2), stroke..strokeWidth = 2.2);
        }
      case 'shuffle':
        _drawPolyline(canvas, stroke, const [(16.5, 3.5), (20.5, 3.5), (20.5, 7.5)]);
        _drawPolyline(canvas, stroke, const [(16.5, 20.5), (20.5, 20.5), (20.5, 16.5)]);
        canvas.drawLine(const Offset(4, 19.5), const Offset(20, 4), stroke);
        canvas.drawLine(const Offset(4, 4.5), const Offset(9.5, 10), stroke);
        canvas.drawLine(const Offset(14.5, 14), const Offset(20, 19.5), stroke);
      case 'skip-back':
        canvas.drawLine(const Offset(5.5, 5.5), const Offset(5.5, 18.5), stroke);
        final backTri = Path()
          ..moveTo(18.5, 5.5)
          ..lineTo(9, 12)
          ..lineTo(18.5, 18.5)
          ..close();
        canvas.drawPath(backTri, fill);
      case 'skip-forward':
        final fwdTri = Path()
          ..moveTo(5.5, 5.5)
          ..lineTo(15, 12)
          ..lineTo(5.5, 18.5)
          ..close();
        canvas.drawPath(fwdTri, fill);
        canvas.drawLine(const Offset(18.5, 5.5), const Offset(18.5, 18.5), stroke);
      case 'soundcloud':
        _drawLines(canvas, stroke, const [
          (3, 14, 3, 17.5),
          (6, 12, 6, 17.5),
          (9, 10.5, 9, 17.5),
        ]);
        final cloud = Path()
          ..moveTo(11.8, 17.5)
          ..lineTo(11.8, 7.8)
          ..cubicTo(13.2, 6.9, 15.8, 7.2, 16.8, 9.8)
          ..cubicTo(19.6, 9.8, 21.3, 11.7, 21.3, 14.0)
          ..cubicTo(21.3, 16.0, 19.8, 17.5, 17.7, 17.5)
          ..close();
        canvas.drawPath(cloud, fill);
      case 'spytify_mark':
        final crown = Path()
          ..moveTo(6.2, 12.2)
          ..lineTo(8.3, 5.2)
          ..lineTo(12, 6.8)
          ..lineTo(15.7, 5.2)
          ..lineTo(17.8, 12.2)
          ..close();
        canvas.drawPath(crown, fill);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2.4, 11.8, 19.2, 2.5),
            const Radius.circular(1.25),
          ),
          fill,
        );
        canvas.drawCircle(const Offset(8.5, 17.4), 2.2, stroke);
        canvas.drawCircle(const Offset(15.5, 17.4), 2.2, stroke);
        canvas.drawLine(const Offset(10.7, 17.4), const Offset(13.3, 17.4), stroke);
      case 'square':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4.5, 4.5, 15, 15),
            const Radius.circular(2.4),
          ),
          stroke,
        );
      case 'trending-up':
        _drawPolyline(canvas, stroke, const [
          (2.5, 17),
          (9, 10.5),
          (14, 15),
          (21.5, 7.5),
        ]);
        _drawPolyline(canvas, stroke, const [(16, 7.5), (21.5, 7.5), (21.5, 13)]);
      case 'user':
        canvas.drawCircle(const Offset(12, 7.8), 3.9, stroke);
        final shoulders = Path()
          ..moveTo(4.5, 20.5)
          ..cubicTo(4.5, 16.3, 7.9, 14, 12, 14)
          ..cubicTo(16.1, 14, 19.5, 16.3, 19.5, 20.5);
        canvas.drawPath(shoulders, stroke);
      case 'volume':
        final spk = Path()
          ..moveTo(11, 5.2)
          ..lineTo(6.3, 9)
          ..lineTo(3, 9)
          ..lineTo(3, 15)
          ..lineTo(6.3, 15)
          ..lineTo(11, 18.8)
          ..close();
        canvas.drawPath(spk, stroke);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12.2, 12), radius: 4.5),
          -math.pi / 4,
          math.pi / 2,
          false,
          stroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12.2, 12), radius: 8.0),
          -math.pi / 3.4,
          math.pi / 1.7,
          false,
          stroke,
        );
      case 'volume-x':
        final spkX = Path()
          ..moveTo(11, 5.2)
          ..lineTo(6.3, 9)
          ..lineTo(3, 9)
          ..lineTo(3, 15)
          ..lineTo(6.3, 15)
          ..lineTo(11, 18.8)
          ..close();
        canvas.drawPath(spkX, stroke);
        canvas.drawLine(const Offset(16, 9.2), const Offset(21, 14.8), stroke);
        canvas.drawLine(const Offset(21, 9.2), const Offset(16, 14.8), stroke);
      case 'youtube':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2.4, 5.2, 19.2, 13.6),
            const Radius.circular(4.2),
          ),
          stroke,
        );
        final ytTri = Path()
          ..moveTo(10, 8.8)
          ..lineTo(15.8, 12)
          ..lineTo(10, 15.2)
          ..close();
        canvas.drawPath(ytTri, fill);
    }

    canvas.restore();
  }

  static void _drawLines(
    Canvas canvas,
    Paint paint,
    List<(double, double, double, double)> segs,
  ) {
    for (final s in segs) {
      canvas.drawLine(Offset(s.$1, s.$2), Offset(s.$3, s.$4), paint);
    }
  }

  static void _drawPolyline(
    Canvas canvas,
    Paint paint,
    List<(double, double)> pts,
  ) {
    if (pts.isEmpty) return;
    final path = Path()..moveTo(pts.first.$1, pts.first.$2);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].$1, pts[i].$2);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SpyVectorIconPainter oldDelegate) =>
      oldDelegate.name != name || oldDelegate.color != color;
}
