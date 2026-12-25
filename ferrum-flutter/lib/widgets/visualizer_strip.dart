import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

class VisualizerStrip extends StatefulWidget {
  const VisualizerStrip({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<VisualizerStrip> createState() => _VisualizerStripState();
}

class _VisualizerStripState extends State<VisualizerStrip>
    with SingleTickerProviderStateMixin {
  static const int _barCount = 36;
  static const int _dotCols = 32;
  static const int _dotRows = 7;
  static const int _points = 72;

  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  final Float64List _barHeights = Float64List(_barCount);
  final Float64List _barPeaks = Float64List(_barCount);
  final Float64List _barEnv = Float64List(_barCount);
  final Float64List _normXs = Float64List(_points);
  final Float64List _edges = Float64List(_points);
  final Float64List _mainY = Float64List(_points);
  final Float64List _ghostY = Float64List(_points);

  double _energy = 0.08;
  double _bass = 0.05;
  double _treble = 0.05;
  double _phase = 0.0;
  double _maxBarMotion = 0.0;
  int _paintVersion = 0;

  String _lastTrackId = '';
  String _lastTitle = '';
  String _lastArtist = '';
  bool _lastIsPlaying = false;
  int _lastQueueLen = 0;
  int _lastQueueIndex = 0;
  String _lastStyle = '';
  bool _lastLowPower = false;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < _barCount; i++) {
      final norm = i / (_barCount - 1);
      _barEnv[i] = 0.55 + 0.45 * math.sin(norm * math.pi);
      _barHeights[i] = 2.6 + _barEnv[i] * 2.2;
      _barPeaks[i] = _barHeights[i];
    }
    for (var i = 0; i < _points; i++) {
      final normX = i / (_points - 1);
      _normXs[i] = normX;
      _edges[i] = math.sin(normX * math.pi);
    }
    final snap = widget.controller.snapshot;
    _lastTrackId = snap.trackId;
    _lastTitle = snap.title;
    _lastArtist = snap.artist;
    _lastIsPlaying = snap.isPlaying;
    _lastQueueLen = snap.queueLen;
    _lastQueueIndex = snap.queueIndex;
    _lastStyle = widget.controller.visualizerStyle;
    _lastLowPower = widget.controller.profile.lowPowerEffects;

    _ticker = createTicker(_onTick);
    widget.controller.addListener(_onControllerUpdate);
    _stepSimulation(0.016);
    _syncTicker();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdate);
    _ticker.dispose();
    super.dispose();
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    _syncTicker();
    final c = widget.controller;
    final snap = c.snapshot;
    final lowPower = c.profile.lowPowerEffects;
    if (snap.trackId != _lastTrackId ||
        snap.title != _lastTitle ||
        snap.artist != _lastArtist ||
        snap.isPlaying != _lastIsPlaying ||
        snap.queueLen != _lastQueueLen ||
        snap.queueIndex != _lastQueueIndex ||
        c.visualizerStyle != _lastStyle ||
        lowPower != _lastLowPower) {
      _lastTrackId = snap.trackId;
      _lastTitle = snap.title;
      _lastArtist = snap.artist;
      _lastIsPlaying = snap.isPlaying;
      _lastQueueLen = snap.queueLen;
      _lastQueueIndex = snap.queueIndex;
      _lastStyle = c.visualizerStyle;
      _lastLowPower = lowPower;
      setState(() {});
    }
  }

  bool get _isActivePlaying =>
      widget.controller.snapshot.isPlaying && widget.controller.isAppVisible;

  bool get _isLowPower => widget.controller.profile.lowPowerEffects;

  bool get _shouldAnimate =>
      widget.controller.rustReady &&
      widget.controller.isAppVisible &&
      (_isActivePlaying ||
          !_isLowPower ||
          _energy > 0.085 ||
          _maxBarMotion > 0.08);

  void _syncTicker() {
    if (_shouldAnimate) {
      if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    final dt = dtRaw.clamp(0.001, 0.1);
    _stepSimulation(dt);
    if (mounted) {
      setState(() {
        _paintVersion++;
      });
    }
    if (!_shouldAnimate) {
      _ticker.stop();
    }
  }

  void _stepSimulation(double dt) {
    final c = widget.controller;
    final snap = c.snapshot;
    final playing = snap.isPlaying && c.isAppVisible;
    final bins = snap.spectrumLevels;
    final style = c.visualizerStyle;

    var targetEnergy = 0.08;
    var targetBass = 0.05;
    var targetTreble = 0.05;

    if (playing) {
      var hasRealFreq = false;
      if (bins.isNotEmpty) {
        final len = math.min(64, bins.length);
        var sum = 0.0;
        var bSum = 0.0;
        var tSum = 0.0;
        for (var i = 0; i < len; i++) {
          final val = bins[i].clamp(0.0, 1.0);
          sum += val;
          if (i < 8) bSum += val;
          if (i > 24) tSum += val;
        }
        if (sum > 0.08) {
          hasRealFreq = true;
          targetEnergy = (sum / len * 1.4).clamp(0.0, 1.0);
          targetBass = (bSum / math.min(8, len) * 1.35).clamp(0.0, 1.0);
          final tCount = math.max(1, len - 24);
          targetTreble = (tSum / tCount * 1.6).clamp(0.0, 1.0);
        }
      }

      if (!hasRealFreq) {
        final timeSecs = snap.positionSec > 0
            ? snap.positionSec
            : DateTime.now().millisecondsSinceEpoch / 1000.0;
        final beatPhase = (timeSecs * 2.06) % 1.0;
        final kick = math.pow(math.max(0.0, 1 - beatPhase * 3.5), 2.2);
        final snarePhase = (timeSecs * 2.06 + 0.5) % 1.0;
        final snare = math.pow(math.max(0.0, 1 - snarePhase * 4.0), 2.0);
        final flutter = math.sin(timeSecs * 14) * 0.2 + 0.2;

        targetBass = 0.25 + kick * 0.65;
        targetTreble = 0.2 + snare * 0.5 + flutter * 0.3;
        targetEnergy = math.min(1.0, targetBass * 0.6 + targetTreble * 0.4);
      }
    }

    const attackSpeed = 0.35;
    final decaySpeed = playing ? 0.08 : 0.05;
    _energy +=
        (targetEnergy - _energy) *
        (targetEnergy > _energy ? attackSpeed : decaySpeed);
    _bass +=
        (targetBass - _bass) * (targetBass > _bass ? attackSpeed : decaySpeed);
    _treble +=
        (targetTreble - _treble) *
        (targetTreble > _treble ? attackSpeed : decaySpeed);

    final speedMult = playing ? (1.9 + _energy * 2.6) : 0.85;
    _phase += dt * speedMult;

    var maxMotion = 0.0;
    if (style == 'bars' || style == 'dots') {
      final maxH = style == 'bars' ? 22.0 : 21.0;
      final minIdleBase = style == 'bars' ? 2.4 : 2.0;
      final count = style == 'bars' ? _barCount : _dotCols;
      final hasBins = playing && bins.isNotEmpty && targetEnergy > 0.12;

      for (var i = 0; i < count; i++) {
        final mirrorDist = ((i / (count - 1)) * 2 - 1).abs();
        double targetH;
        if (!playing) {
          if (_isLowPower) {
            targetH = minIdleBase;
          } else {
            final idleWave = 0.5 + 0.5 * math.sin(i * 0.42 - _phase * 1.4);
            targetH =
                minIdleBase + (1 - mirrorDist * 0.55) * (1.8 + idleWave * 2.6);
          }
        } else if (hasBins) {
          final binIdx = math.min(
            bins.length - 1,
            ((i / count) * math.min(48, bins.length)).floor(),
          );
          final raw = bins[binIdx].clamp(0.0, 1.0);
          targetH = math.max(3.0, (raw * 0.88 + _energy * 0.22) * maxH * _barEnv[i]);
        } else {
          final harmonicA =
              0.5 + 0.5 * math.sin(i * 0.65 - _phase * 3.1 + _bass * 2.2);
          final harmonicB = 0.5 + 0.5 * math.cos(i * 1.15 + _phase * 2.4);
          final harmonicC = 0.5 + 0.5 * math.sin(i * 1.9 - _phase * 4.1);
          final bandEnergy =
              _bass * (1 - mirrorDist * 0.45) * harmonicA * 0.58 +
              _treble * harmonicB * 0.34 +
              _energy * harmonicC * 0.36;
          targetH = math.max(
            3.2,
            math.min(maxH, (2.6 + bandEnergy * (maxH - 2.6)) * _barEnv[i]),
          );
        }

        final prevH = _barHeights[i];
        final rate = targetH > prevH ? 0.38 : (playing ? 0.16 : 0.12);
        final nextH = prevH + (targetH - prevH) * rate;
        _barHeights[i] = nextH;
        maxMotion = math.max(maxMotion, (nextH - targetH).abs());

        if (nextH >= _barPeaks[i]) {
          _barPeaks[i] = nextH;
        } else {
          _barPeaks[i] = math.max(nextH, _barPeaks[i] - dt * 11.5);
        }
      }
    } else {
      const midY = 14.0;
      const height = 28.0;
      final amp = playing
          ? math.max(2.2, _energy * (height * 0.4))
          : (_isLowPower ? 0.0 : (3.6 + 1.1 * math.sin(_phase * 0.9)));
      final ghostAmp = amp * 0.68;

      for (var i = 0; i < _points; i++) {
        final normX = _normXs[i];
        final w1 = math.sin(normX * 9.0 - _phase * 3.2);
        final w2 =
            math.cos(normX * 17.0 + _phase * 2.1) * (0.35 + _treble * 0.45);
        final w3 =
            math.sin(normX * 4.0 - _phase * 1.5) * (0.5 + _bass * 0.6);
        _mainY[i] =
            midY + (w1 * 0.5 + w2 * 0.3 + w3 * 0.4) * amp * _edges[i];
        final ghost =
            math.sin(normX * 13.0 + _phase * 2.6) *
            math.cos(normX * 5.0 - _phase);
        _ghostY[i] = midY + ghost * ghostAmp * _edges[i];
      }
    }
    _maxBarMotion = maxMotion;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final snap = c.snapshot;
    final remaining = snap.queueLen > 0
        ? (snap.queueLen - snap.queueIndex - 1).clamp(0, 999)
        : 0;
    final style = c.visualizerStyle;
    final playing = snap.isPlaying && c.isAppVisible;
    final hasTrack = snap.hasTrack && snap.title.trim().isNotEmpty;
    final trackTitle = snap.title.trim();
    final trackArtist = snap.artist.trim();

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
              playing
                  ? Icons.graphic_eq_rounded
                  : (hasTrack
                        ? Icons.pause_rounded
                        : Icons.monitor_heart_outlined),
              size: 14,
              color: p.accent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: hasTrack
                      ? Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: trackTitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              if (trackArtist.isNotEmpty)
                                TextSpan(
                                  text: ' • $trackArtist',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: p.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : Text(
                          'Chờ phát',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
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
              ],
            ),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: 'Đổi kiểu sóng âm',
            child: InkWell(
              onTap: () {
                c.cycleVisualizerStyle();
                _stepSimulation(0.016);
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 240,
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                decoration: BoxDecoration(
                  color: p.isLight
                      ? const Color(0xB8FFFFFF)
                      : const Color(0xFF0A0A0E),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: switch (style) {
                      'dots' => _LedMatrixPainter(
                        barHeights: _barHeights,
                        barPeaks: _barPeaks,
                        playing: playing,
                        accent: p.accent,
                        isLight: p.isLight,
                        cols: _dotCols,
                        rows: _dotRows,
                        paintVersion: _paintVersion,
                      ),
                      'ribbon' => _RibbonPainter(
                        mainY: _mainY,
                        ghostY: _ghostY,
                        playing: playing,
                        energy: _energy,
                        accent: p.accent,
                        isLight: p.isLight,
                        paintVersion: _paintVersion,
                      ),
                      _ => _SpectrumBarsPainter(
                        barHeights: _barHeights,
                        barPeaks: _barPeaks,
                        playing: playing,
                        accent: p.accent,
                        isLight: p.isLight,
                        paintVersion: _paintVersion,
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
    required this.barHeights,
    required this.barPeaks,
    required this.playing,
    required this.accent,
    required this.isLight,
    required this.paintVersion,
  });

  final Float64List barHeights;
  final Float64List barPeaks;
  final bool playing;
  final Color accent;
  final bool isLight;
  final int paintVersion;

  @override
  void paint(Canvas canvas, Size size) {
    final n = barHeights.length;
    if (n == 0) return;
    final midY = size.height / 2;
    const maxH = 22.0;
    const barW = 3.0;
    const gap = 3.0;
    final totalW = n * barW + (n - 1) * gap;
    final startX = (size.width - totalW) * 0.5;

    final horizonPaint = Paint()
      ..color = isLight
          ? const Color(0x141F242D)
          : const Color(0x0FFFFFFF);
    canvas.drawRect(
      Rect.fromLTWH(startX, midY - 0.5, totalW, 1.0),
      horizonPaint,
    );

    final edgeColor = isLight
        ? accent.withValues(alpha: 0.86)
        : const Color(0xE0FFFFFF);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0.0, 0.24, 0.76, 1.0],
      colors: [edgeColor, accent, accent, edgeColor],
    ).createShader(Rect.fromLTWH(0, 3, size.width, size.height - 6));

    final peakPaint = Paint()
      ..color = (isLight ? accent : Colors.white).withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < n; i++) {
      final h = barHeights[i].clamp(2.5, maxH);
      final x = startX + i * (barW + gap);
      final alpha = playing
          ? (0.72 + (h / maxH) * 0.28).clamp(0.0, 1.0)
          : (isLight ? 0.68 : 0.62);

      final barPaint = Paint()
        ..shader = shader
        ..color = Colors.white.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x + barW / 2, midY),
            width: barW,
            height: h,
          ),
          const Radius.circular(1.5),
        ),
        barPaint,
      );

      if (playing && barPeaks[i] - h > 1.2) {
        final peakHalf = barPeaks[i] * 0.5;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, midY - peakHalf - 1.5, barW, 1.5),
            const Radius.circular(0.75),
          ),
          peakPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, midY + peakHalf, barW, 1.5),
            const Radius.circular(0.75),
          ),
          peakPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrumBarsPainter oldDelegate) {
    return oldDelegate.paintVersion != paintVersion ||
        oldDelegate.playing != playing ||
        oldDelegate.accent != accent ||
        oldDelegate.isLight != isLight;
  }
}

class _LedMatrixPainter extends CustomPainter {
  _LedMatrixPainter({
    required this.barHeights,
    required this.barPeaks,
    required this.playing,
    required this.accent,
    required this.isLight,
    required this.cols,
    required this.rows,
    required this.paintVersion,
  });

  final Float64List barHeights;
  final Float64List barPeaks;
  final bool playing;
  final Color accent;
  final bool isLight;
  final int cols;
  final int rows;
  final int paintVersion;

  @override
  void paint(Canvas canvas, Size size) {
    const maxH = 21.0;
    const dotW = 3.0;
    const dotH = 2.0;
    const colGap = 3.5;
    const rowGap = 1.5;
    final totalW = cols * dotW + (cols - 1) * colGap;
    final totalH = rows * dotH + (rows - 1) * rowGap;
    final startX = (size.width - totalW) * 0.5;
    final startY = (size.height - totalH) * 0.5;
    final centerRow = (rows - 1) / 2;

    final unlitPaint = Paint()
      ..color = isLight
          ? const Color(0x1C1F242D)
          : const Color(0x14FFFFFF)
      ..style = PaintingStyle.fill;

    for (var c = 0; c < cols; c++) {
      final x = startX + c * (dotW + colGap);
      final normH = math.min(1.0, barHeights[c] / maxH);
      final litHalf = playing
          ? (normH * centerRow * 1.15).round()
          : (normH > 0.22 ? 1 : 0);
      final peakRowDist = math.min(
        centerRow,
        ((barPeaks[c] / maxH) * centerRow).roundToDouble(),
      );

      for (var r = 0; r < rows; r++) {
        final y = startY + r * (dotH + rowGap);
        final distFromCenter = (r - centerRow).abs();
        final isLit = distFromCenter <= litHalf;
        final isPeak =
            playing && distFromCenter == peakRowDist && peakRowDist > litHalf;

        final Paint paint;
        if (isLit || isPeak) {
          final base =
              (isPeak || distFromCenter >= centerRow) && !isLight
                  ? Colors.white
                  : accent;
          final alpha = isPeak
              ? 0.92
              : (0.55 + (1 - distFromCenter / (centerRow + 1)) * 0.45);
          paint = Paint()
            ..color = base.withValues(alpha: alpha)
            ..style = PaintingStyle.fill;
        } else {
          paint = unlitPaint;
        }

        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, dotW, dotH),
            const Radius.circular(1.0),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LedMatrixPainter oldDelegate) {
    return oldDelegate.paintVersion != paintVersion ||
        oldDelegate.playing != playing ||
        oldDelegate.accent != accent ||
        oldDelegate.isLight != isLight;
  }
}

class _RibbonPainter extends CustomPainter {
  _RibbonPainter({
    required this.mainY,
    required this.ghostY,
    required this.playing,
    required this.energy,
    required this.accent,
    required this.isLight,
    required this.paintVersion,
  });

  final Float64List mainY;
  final Float64List ghostY;
  final bool playing;
  final double energy;
  final Color accent;
  final bool isLight;
  final int paintVersion;

  Path _traceSmoothWave(Float64List ys, double step, double width) {
    final path = Path()..moveTo(0, ys[0]);
    for (var i = 1; i < ys.length - 1; i++) {
      final xc = (i * step + (i + 1) * step) * 0.5;
      final yc = (ys[i] + ys[i + 1]) * 0.5;
      path.quadraticBezierTo(i * step, ys[i], xc, yc);
    }
    path.lineTo(width, ys[ys.length - 1]);
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final pts = mainY.length;
    if (pts < 3) return;
    final step = size.width / (pts - 1);
    final midY = size.height / 2;

    canvas.drawLine(
      Offset(0, midY),
      Offset(size.width, midY),
      Paint()
        ..color = isLight
            ? const Color(0x171F242D)
            : const Color(0x12FFFFFF)
        ..strokeWidth = 1.0,
    );

    final mainPath = _traceSmoothWave(mainY, step, size.width);
    final fillPath = Path.from(mainPath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final gradTopY = isLight ? midY - size.height * 0.42 : 0.0;
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.55, 1.0],
        colors: [
          accent.withValues(alpha: isLight ? 0.11 : 0.21),
          accent.withValues(alpha: isLight ? 0.025 : 0.07),
          accent.withValues(alpha: 0.0),
        ],
      ).createShader(
        Rect.fromLTRB(0, gradTopY, size.width, size.height),
      );
    canvas.drawPath(fillPath, fillPaint);

    final ghostPath = _traceSmoothWave(ghostY, step, size.width);
    canvas.drawPath(
      ghostPath,
      Paint()
        ..color = accent.withValues(alpha: isLight ? 0.28 : 0.34)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isLight ? 1.15 : 1.25
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawPath(
      mainPath,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = isLight ? 1.9 : 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (playing && energy > 0.35) {
      final from = (pts * 0.25).floor();
      final to = (pts * 0.75).floor();
      final core = Path()..moveTo(from * step, mainY[from]);
      for (var i = from + 1; i < to; i++) {
        final xc = (i * step + (i + 1) * step) * 0.5;
        final yc = (mainY[i] + mainY[i + 1]) * 0.5;
        core.quadraticBezierTo(i * step, mainY[i], xc, yc);
      }
      canvas.drawPath(
        core,
        Paint()
          ..color = (isLight ? accent : Colors.white).withValues(alpha: 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RibbonPainter oldDelegate) {
    return oldDelegate.paintVersion != paintVersion ||
        oldDelegate.playing != playing ||
        oldDelegate.accent != accent ||
        oldDelegate.isLight != isLight;
  }
}
