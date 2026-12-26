import 'dart:math' as math;

import 'package:spytify_ferrum/widgets/spy_mark.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Icon gọi theo tên: icon chức năng đổi theo bộ icon đang chọn, logo các nền
/// tảng nhạc và logo Spytify thì giữ nguyên.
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

  /// Icon chức năng, vẽ theo bộ icon người dùng chọn.
  static const Map<String, IconData> _glyphs = {
    'audio-lines': Icons.graphic_eq_rounded,
    'audio-settings': Icons.tune_rounded,
    'chevron-down': Icons.keyboard_arrow_down_rounded,
    'chevron-left': Icons.chevron_left_rounded,
    'chevron-right': Icons.chevron_right_rounded,
    'close': Icons.close_rounded,
    'copy': Icons.copy_rounded,
    'ellipsis': Icons.more_horiz_rounded,
    'folder': Icons.folder_open_rounded,
    'globe': Icons.language_rounded,
    'hard-drive': Icons.storage_rounded,
    'headphones': Icons.headphones_rounded,
    'heart': Icons.favorite_border_rounded,
    'home': Icons.home_outlined,
    'layers': Icons.layers_outlined,
    'lyrics': Icons.mic_none_rounded,
    'mini-player': Icons.picture_in_picture_alt_rounded,
    'minus': Icons.remove_rounded,
    'music': Icons.music_note_rounded,
    'palette': Icons.palette_outlined,
    'panel-left-close': Icons.keyboard_double_arrow_left_rounded,
    'pause': Icons.pause_rounded,
    'play': Icons.play_arrow_rounded,
    'queue': Icons.queue_music_rounded,
    'repeat': Icons.repeat_rounded,
    'repeat-one': Icons.repeat_one_rounded,
    'search': Icons.search_rounded,
    'settings': Icons.settings_outlined,
    'shuffle': Icons.shuffle_rounded,
    'skip-back': Icons.skip_previous_rounded,
    'skip-forward': Icons.skip_next_rounded,
    'square': Icons.crop_square_rounded,
    'trending-up': Icons.trending_up_rounded,
    'user': Icons.person_outline_rounded,
    'volume': Icons.volume_up_rounded,
    'volume-x': Icons.volume_off_rounded,
    'x': Icons.close_rounded,
  };

  static const Set<String> _brands = {
    'audius',
    'soundcloud',
    'spotify',
    'youtube',
  };

  @override
  Widget build(BuildContext context) {
    final glyph = _glyphs[name];
    if (glyph != null) {
      return Icon(
        glyph,
        size: size,
        color: color,
        semanticLabel: semanticLabel,
      );
    }
    if (_brands.contains(name)) {
      return Semantics(
        label: semanticLabel,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(size),
            painter: _SpyVectorIconPainter(name: name, color: color),
          ),
        ),
      );
    }
    if (name == 'spytify_mark') {
      return SpyMark(size: size, color: color, semanticLabel: semanticLabel);
    }
    return Image.asset(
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
      case 'audius':
        // Authentic Audius hollow-triangle ribbon logo with open lower-left gap
        final ribbon = Path()
          ..moveTo(12.0, 2.8)
          ..lineTo(21.4, 19.6)
          ..lineTo(7.4, 19.6)
          ..lineTo(9.4, 16.3)
          ..lineTo(15.8, 16.3)
          ..lineTo(12.0, 9.4)
          ..lineTo(6.6, 19.0)
          ..lineTo(2.8, 19.0)
          ..close();
        canvas.drawPath(ribbon, fill);
      case 'spotify':
        canvas.drawCircle(const Offset(12, 12), 9.2, stroke);
        final waveStroke = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7
          ..strokeCap = StrokeCap.round;
        final w1 = Path()
          ..moveTo(7.2, 9.4)
          ..quadraticBezierTo(12.2, 7.6, 17.2, 9.7);
        final w2 = Path()
          ..moveTo(7.9, 12.6)
          ..quadraticBezierTo(12.1, 11.1, 16.3, 12.8);
        final w3 = Path()
          ..moveTo(8.7, 15.6)
          ..quadraticBezierTo(11.9, 14.4, 15.2, 15.7);
        canvas.drawPath(w1, waveStroke);
        canvas.drawPath(w2, waveStroke);
        canvas.drawPath(w3, waveStroke);
        break;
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

  @override
  bool shouldRepaint(covariant _SpyVectorIconPainter oldDelegate) =>
      oldDelegate.name != name || oldDelegate.color != color;
}
