import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

class VisualizerStrip extends StatefulWidget {
  const VisualizerStrip({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<VisualizerStrip> createState() => _VisualizerStripState();
}

class _VisualizerStripState extends State<VisualizerStrip> {
  static const int _barCols = 36;
  static const int _dotCols = 32;
  static const int _dotRows = 7;
  final List<double> _barPeaks = List.filled(_barCols, 0);
  final List<double> _dotPeaks = List.filled(_dotCols, 0);

  List<double> _barLevels(Float32List bins) {
    final n = bins.length;
    final out = List<double>.filled(_barCols, 0);
    if (n == 0) return out;
    for (var i = 0; i < _barCols; i++) {
      final mirror = _barCols - 1 - i;
      final src = (i < mirror ? i : mirror) * n ~/ (_barCols ~/ 2);
      final env =
          0.32 + 0.68 * math.pow(math.sin(math.pi * (i + 0.5) / _barCols), 2);
      out[i] = (bins[src % n] * env).clamp(0.0, 1.0).toDouble();
    }
    return out;
  }

  List<double> _dotLevels(Float32List bins) {
    final n = bins.length;
    final out = List<double>.filled(_dotCols, 0);
    if (n == 0) return out;
    for (var i = 0; i < _dotCols; i++) {
      final mirror = _dotCols - 1 - i;
      final src = (i < mirror ? i : mirror) * n ~/ (_dotCols ~/ 2);
      final env =
          0.30 + 0.70 * math.pow(math.sin(math.pi * (i + 0.5) / _dotCols), 2);
      out[i] = (bins[src % n] * env).clamp(0.0, 1.0).toDouble();
    }
    return out;
  }

  void _updatePeaks(List<double> levels, List<double> peaks) {
    for (var i = 0; i < levels.length; i++) {
      final decayed = math.max(0.0, peaks[i] - 0.018);
      peaks[i] = math.max(decayed, levels[i]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final snap = c.snapshot;
    final remaining = snap.queueLen > 0
        ? (snap.queueLen - snap.queueIndex - 1).clamp(0, 999)
        : 0;
    final bins = snap.spectrumLevels;
    final style = c.visualizerStyle;
    final playing = snap.isPlaying && c.isAppVisible;

    final barLevels = _barLevels(bins);
    final dotLevels = _dotLevels(bins);
    if (playing) {
      _updatePeaks(barLevels, _barPeaks);
      _updatePeaks(dotLevels, _dotPeaks);
    }

    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: p.isLight
            ? p.surface
            : (p.mode == SpyThemeMode.liquidGlassDark
                  ? const Color(0xD909090D)
                  : p.surface),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.accent.withValues(alpha: 0.24)),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.monitor_heart_outlined,
              size: 14,
              color: p.accent,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'Chờ phát',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: p.surfaceElevated,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: p.border),
            ),
            child: Text(
              remaining > 0 ? '$remaining' : '—',
              style: TextStyle(fontSize: 10, color: p.textSecondary),
            ),
          ),
          const Spacer(),
          Tooltip(
            message: 'Đổi kiểu sóng âm',
            child: InkWell(
              onTap: c.cycleVisualizerStyle,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 224,
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.isLight
                      ? const Color(0xB8FFFFFF)
                      : const Color(0xB814141E),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: switch (style) {
                      'dots' => _LedMatrixPainter(
                        levels: dotLevels,
                        peaks: _dotPeaks,
                        playing: playing,
                        accent: p.accent,
                        idleColor: p.textMuted.withValues(alpha: 0.35),
                        cols: _dotCols,
                        rows: _dotRows,
                      ),
                      'ribbon' => _RibbonPainter(
                        bins: bins,
                        playing: playing,
                        accent: p.accent,
                        idleColor: p.textMuted.withValues(alpha: 0.45),
                      ),
                      _ => _SpectrumBarsPainter(
                        levels: barLevels,
                        peaks: _barPeaks,
                        playing: playing,
                        accent: p.accent,
                        idleColor: p.textMuted.withValues(alpha: 0.40),
                      ),
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpectrumBarsPainter extends CustomPainter {
  _SpectrumBarsPainter({
    required this.levels,
    required this.peaks,
    required this.playing,
    required this.accent,
    required this.idleColor,
  });

  final List<double> levels;
  final List<double> peaks;
  final bool playing;
  final Color accent;
  final Color idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final n = levels.length;
    if (n == 0) return;
    final midY = size.height / 2;
    final maxH = size.height * 0.86;
    final slot = size.width / n;
    final barW = math.max(2.0, slot * 0.56);
    final barPaint = Paint()
      ..color = playing ? accent : idleColor
      ..style = PaintingStyle.fill;
    final peakPaint = Paint()
      ..color = playing ? accent.withValues(alpha: 0.95) : idleColor
      ..style = PaintingStyle.fill;
    for (var i = 0; i < n; i++) {
      final env = 0.30 + 0.70 * math.pow(math.sin(math.pi * (i + 0.5) / n), 2);
      final amp = playing ? levels[i] : 0.10 * env;
      final h = math.max(2.0, amp * maxH);
      final left = i * slot + (slot - barW) / 2;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(left + barW / 2, midY),
          width: barW,
          height: h,
        ),
        Radius.circular(barW / 2),
      );
      canvas.drawRRect(rrect, barPaint);
      final peak = playing
          ? math.min(1.0, math.max(amp, peaks.length > i ? peaks[i] : amp))
          : amp;
      final peakY = math.min(size.height - 2, midY + peak * maxH / 2 + 2.2);
      canvas.drawCircle(Offset(left + barW / 2, peakY), 1.25, peakPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrumBarsPainter oldDelegate) {
    return playing || oldDelegate.playing || accent != oldDelegate.accent;
  }
}

class _LedMatrixPainter extends CustomPainter {
  _LedMatrixPainter({
    required this.levels,
    required this.peaks,
    required this.playing,
    required this.accent,
    required this.idleColor,
    required this.cols,
    required this.rows,
  });

  final List<double> levels;
  final List<double> peaks;
  final bool playing;
  final Color accent;
  final Color idleColor;
  final int cols;
  final int rows;

  @override
  void paint(Canvas canvas, Size size) {
    if (cols <= 0 || rows <= 0) return;
    final cellW = size.width / cols;
    final cellH = size.height / rows;
    final radius = math.min(cellW, cellH) * 0.30;
    final centerRow = (rows - 1) / 2;
    final activePaint = Paint()..color = playing ? accent : idleColor;
    final peakPaint = Paint()
      ..color = playing ? accent : idleColor
      ..style = PaintingStyle.fill;
    for (var c = 0; c < cols; c++) {
      final amp = playing ? levels[c] : 0.12;
      final lit = playing ? amp * (rows / 2) : 0.8;
      final peak = playing
          ? math.max(amp, c < peaks.length ? peaks[c] : amp)
          : amp;
      for (var r = 0; r < rows; r++) {
        final dist = (r - centerRow).abs();
        final on = dist <= lit;
        final center = Offset((c + 0.5) * cellW, (r + 0.5) * cellH);
        final paint = on ? activePaint : Paint()
          ..color = idleColor.withValues(alpha: playing ? 0.16 : 0.22);
        final rr = RRect.fromRectAndRadius(
          Rect.fromCircle(center: center, radius: radius),
          Radius.circular(radius * 0.6),
        );
        canvas.drawRRect(rr, paint);
        if (playing && (dist - lit).abs() < 0.55 && peak > 0.05) {
          canvas.drawCircle(center, radius * 0.42, peakPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LedMatrixPainter oldDelegate) {
    return playing || oldDelegate.playing || accent != oldDelegate.accent;
  }
}

class _RibbonPainter extends CustomPainter {
  _RibbonPainter({
    required this.bins,
    required this.playing,
    required this.accent,
    required this.idleColor,
  });

  final Float32List bins;
  final bool playing;
  final Color accent;
  final Color idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final paint = Paint()
      ..color = playing ? accent : idleColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final n = playing && bins.isNotEmpty ? bins.length : 2;
    final stepX = size.width / (n - 1);
    List<Offset> wave(double sign, double scale) {
      return List<Offset>.generate(n, (i) {
        final amp = playing ? bins[i].clamp(0.0, 1.0) * scale : 0.0;
        final env = math.sin(math.pi * (i + 0.5) / n).clamp(0.25, 1.0);
        return Offset(i * stepX, midY + sign * amp * env * size.height * 0.42);
      });
    }

    for (final sign in [1.0, -1.0]) {
      final points = wave(sign, 1.0);
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
        path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      }
      final last = points.last;
      path.lineTo(last.dx, last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RibbonPainter oldDelegate) {
    return playing || oldDelegate.playing || accent != oldDelegate.accent;
  }
}
