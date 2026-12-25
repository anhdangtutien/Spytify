import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

const List<String> _kBandLabels = [
  '32Hz',
  '64Hz',
  '125Hz',
  '250Hz',
  '500Hz',
  '1kHz',
  '2kHz',
  '4kHz',
  '8kHz',
  '16kHz',
];

Future<void> showEqualizerModal(
  BuildContext context,
  FerrumController controller,
) async {
  if (controller.eqPresets.isEmpty) {
    await controller.loadEqPresets();
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _EqualizerDialog(controller: controller),
  );
}

class _EqualizerDialog extends StatefulWidget {
  const _EqualizerDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_EqualizerDialog> createState() => _EqualizerDialogState();
}

class _EqualizerDialogState extends State<_EqualizerDialog> {
  final TextEditingController _hoursCtrl = TextEditingController(text: '0');
  final TextEditingController _minsCtrl = TextEditingController(text: '20');
  String _activePresetLabel = 'Cân bằng (Flat)';
  double _dspSpeed = 1.0;
  double _preampDb = 0.0;
  double _bassBoostPct = 0.0;
  bool _spatial3d = false;

  @override
  void dispose() {
    _hoursCtrl.dispose();
    _minsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final s = c.snapshot;
        final bands = List<double>.generate(
          10,
          (i) => i < s.eqBands.length ? s.eqBands[i].toDouble() : 0.0,
        );

        final leftColumn = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Cấu hình âm thanh',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: c.resetEq,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textSecondary,
                          side: BorderSide(color: p.border),
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text(
                          'Đặt Flat',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ...c.eqPresets.map((preset) {
                        final selected = _activePresetLabel == preset.label;
                        return InkWell(
                          onTap: () {
                            setState(() => _activePresetLabel = preset.label);
                            c.applyEqPreset(preset);
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? (p.isLight ? p.textPrimary : Colors.white)
                                  : p.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: selected ? p.textPrimary : p.border,
                              ),
                            ),
                            child: Text(
                              preset.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? (p.isLight
                                          ? Colors.white
                                          : const Color(0xFF09090B))
                                    : p.textPrimary,
                              ),
                            ),
                          ),
                        );
                      }),
                      FilterChip(
                        label: Text(
                          'Vocal Cut (Karaoke)',
                          style: TextStyle(
                            fontSize: 11,
                            color: s.vocalCut ? p.accent : p.textSecondary,
                          ),
                        ),
                        selected: s.vocalCut,
                        selectedColor: p.accent.withValues(alpha: 0.18),
                        backgroundColor: p.surfaceElevated,
                        side: BorderSide(
                          color: s.vocalCut ? p.accent : p.border,
                        ),
                        onSelected: (val) => c.setEq10Bands(
                          enabled: s.eqEnabled,
                          gains: bands,
                          vocalCut: val,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Chuyển bài mượt',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${c.crossfadeSecs}s',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final secs in const [0, 3, 5, 8, 12])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: InkWell(
                              onTap: () => c.setCrossfadeSecs(secs),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: c.crossfadeSecs == secs
                                      ? (p.isLight
                                            ? p.textPrimary
                                            : Colors.white)
                                      : p.surfaceElevated,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: c.crossfadeSecs == secs
                                        ? p.textPrimary
                                        : p.border,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  secs == 0 ? 'Tắt' : '${secs}s',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: c.crossfadeSecs == secs
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: c.crossfadeSecs == secs
                                        ? (p.isLight
                                              ? Colors.white
                                              : const Color(0xFF09090B))
                                        : p.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sóng nhạc động',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              'Kiểu: ${c.visualizerStyle}',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: c.visualizerStyle != 'off',
                        activeThumbColor: p.accent,
                        onChanged: (_) => c.cycleVisualizerStyle(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Tốc độ & Hiệu ứng DSP',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${_dspSpeed.toStringAsFixed(2)}x · ${_dspSpeed > 1.05 ? 'Nightcore' : (_dspSpeed < 0.95 ? 'Slowed' : 'Chuẩn')}',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final opt in const [
                        ('Chuẩn 1.0x', 1.0),
                        ('Nightcore 1.2x', 1.2),
                        ('Slowed', 0.85),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: InkWell(
                              onTap: () => setState(() => _dspSpeed = opt.$2),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: (_dspSpeed - opt.$2).abs() < 0.02
                                      ? (p.isLight
                                            ? p.textPrimary
                                            : Colors.white)
                                      : p.surfaceElevated,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: p.border),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  opt.$1,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: (_dspSpeed - opt.$2).abs() < 0.02
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: (_dspSpeed - opt.$2).abs() < 0.02
                                        ? (p.isLight
                                              ? Colors.white
                                              : const Color(0xFF09090B))
                                        : p.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: p.accent,
                      thumbColor: Colors.white,
                      inactiveTrackColor: p.borderStrong,
                      trackHeight: 2.5,
                    ),
                    child: Slider(
                      min: 0.75,
                      max: 1.50,
                      value: _dspSpeed.clamp(0.75, 1.50),
                      onChanged: (v) => setState(() => _dspSpeed = v),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final rightColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 110,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'Đáp tuyến tần số',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                      const Spacer(),
                      Text(
                        _activePresetLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: CustomPaint(
                      painter: _EqCurvePainter(
                        bands: bands,
                        accent: p.accent,
                        gridColor: p.border,
                        labelColor: p.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: p.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(10, (idx) {
                  final val = bands[idx];
                  return Expanded(
                    child: Column(
                      children: [
                        Text(
                          '${val >= 0 ? (val > 0 ? '+' : '') : ''}${val.round()}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: val.abs() >= 0.5
                                ? p.accent
                                : p.textSecondary,
                          ),
                        ),
                        SizedBox(
                          height: 148,
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: Slider(
                              min: -12,
                              max: 12,
                              divisions: 24,
                              value: val.clamp(-12.0, 12.0),
                              onChanged: (nextVal) {
                                final nextBands = List<double>.from(bands);
                                nextBands[idx] = nextVal;
                                setState(() => _activePresetLabel = 'Tùy chỉnh');
                                c.setEq10Bands(
                                  enabled: s.eqEnabled,
                                  gains: nextBands,
                                  vocalCut: s.vocalCut,
                                );
                              },
                            ),
                          ),
                        ),
                        Text(
                          _kBandLabels[idx],
                          style: TextStyle(fontSize: 10, color: p.textMuted),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Preamp',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${_preampDb.round()} dB',
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          min: -12,
                          max: 12,
                          value: _preampDb.clamp(-12, 12),
                          onChanged: (v) => setState(() => _preampDb = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Tăng âm trầm',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${_bassBoostPct.round()}%',
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          min: 0,
                          max: 100,
                          value: _bassBoostPct.clamp(0, 100),
                          onChanged: (v) {
                            setState(() => _bassBoostPct = v);
                            c.setQuickEq(
                              enabled: s.eqEnabled,
                              bassDb: (v / 100) * 6.0,
                              midDb: s.midDb,
                              trebleDb: s.trebleDb,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Âm thanh 3D',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                'Không gian vòm',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _spatial3d,
                          activeThumbColor: p.accent,
                          onChanged: (v) => setState(() => _spatial3d = v),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _SleepTimerCard(
              controller: c,
              palette: p,
              hoursCtrl: _hoursCtrl,
              minsCtrl: _minsCtrl,
            ),
          ],
        );

        return Dialog(
          backgroundColor: p.isLight ? Colors.white : const Color(0xFF101118),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: p.borderStrong),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960, maxHeight: 700),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Equalizer 10 dải & Hẹn giờ tắt',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: p.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: p.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: s.eqEnabled
                                          ? p.success
                                          : p.textMuted,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    s.eqEnabled ? 'Đang bật' : 'Đang tắt',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: () => c.setEq10Bands(
                          enabled: !s.eqEnabled,
                          gains: bands,
                          vocalCut: s.vocalCut,
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: p.isLight
                              ? p.textPrimary
                              : Colors.white,
                          foregroundColor: p.isLight
                              ? Colors.white
                              : const Color(0xFF09090B),
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          s.eqEnabled ? 'EQ: Bật' : 'EQ: Tắt',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: c.resetEq,
                        style: TextButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        icon: Icon(
                          Icons.restart_alt_rounded,
                          size: 15,
                          color: p.textSecondary,
                        ),
                        label: Text(
                          'Đặt lại',
                          style: TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(30, 30),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.border),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth < 700) {
                          return Column(
                            children: [
                              leftColumn,
                              const SizedBox(height: 12),
                              rightColumn,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(width: 300, child: leftColumn),
                            const SizedBox(width: 14),
                            Expanded(child: rightColumn),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EqCurvePainter extends CustomPainter {
  const _EqCurvePainter({
    required this.bands,
    required this.accent,
    required this.gridColor,
    required this.labelColor,
  });

  final List<double> bands;
  final Color accent;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), gridPaint);

    if (bands.isEmpty) return;
    final points = <Offset>[];
    for (var i = 0; i < bands.length; i++) {
      final x = (i / (bands.length - 1)) * size.width;
      final norm = (bands[i].clamp(-12.0, 12.0) / 12.0);
      final y = midY - norm * (size.height * 0.42);
      points.add(Offset(x, y));
    }

    final path = ui.Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final cx = (p0.dx + p1.dx) / 2;
      path.cubicTo(cx, p0.dy, cx, p1.dy, p1.dx, p1.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _EqCurvePainter oldDelegate) =>
      oldDelegate.bands != bands || oldDelegate.accent != accent;
}

class _SleepTimerCard extends StatelessWidget {
  const _SleepTimerCard({
    required this.controller,
    required this.palette,
    required this.hoursCtrl,
    required this.minsCtrl,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final TextEditingController hoursCtrl;
  final TextEditingController minsCtrl;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final rem = c.sleepEndsAt?.difference(DateTime.now());
    final statusText = switch (c.sleepMode) {
      SleepTimerMode.off => 'Đang tắt',
      SleepTimerMode.duration =>
        rem != null && rem.inSeconds > 0
            ? 'Còn ${rem.inMinutes + 1} phút'
            : 'Đang đếm ngược',
      SleepTimerMode.endOfTrack => 'Dừng khi hết bài hiện tại',
      SleepTimerMode.endOfAlbum => 'Dừng khi hết danh sách phát',
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bedtime_rounded, size: 15, color: p.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Hẹn giờ tắt nhạc',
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
              Flexible(
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: c.sleepMode == SleepTimerMode.off
                        ? p.textMuted
                        : p.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _SleepChip(
                  label: 'Tắt',
                  selected: c.sleepMode == SleepTimerMode.off,
                  palette: p,
                  onTap: c.cancelSleepTimer,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SleepChip(
                  label: '15p',
                  selected: false,
                  palette: p,
                  onTap: () => c.setSleepDurationMinutes(15),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SleepChip(
                  label: '30p',
                  selected: false,
                  palette: p,
                  onTap: () => c.setSleepDurationMinutes(30),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SleepChip(
                  label: '60p',
                  selected: false,
                  palette: p,
                  onTap: () => c.setSleepDurationMinutes(60),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SleepChip(
                  label: 'Hết bài',
                  selected: c.sleepMode == SleepTimerMode.endOfTrack,
                  palette: p,
                  onTap: () => c.setSleepMode(SleepTimerMode.endOfTrack),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SleepChip(
                  label: 'Hết album',
                  selected: c.sleepMode == SleepTimerMode.endOfAlbum,
                  palette: p,
                  onTap: () => c.setSleepMode(SleepTimerMode.endOfAlbum),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: TextField(
                    controller: hoursCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(fontSize: 12, color: p.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Giờ',
                      labelStyle: TextStyle(fontSize: 11, color: p.textMuted),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      filled: true,
                      fillColor: p.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: TextField(
                    controller: minsCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(fontSize: 12, color: p.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Phút',
                      labelStyle: TextStyle(fontSize: 11, color: p.textMuted),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      filled: true,
                      fillColor: p.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 34,
                child: FilledButton(
                  onPressed: () {
                    final h = int.tryParse(hoursCtrl.text.trim()) ?? 0;
                    final m = int.tryParse(minsCtrl.text.trim()) ?? 0;
                    c.setSleepCustom(h, m);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: const Text(
                    'Đặt giờ',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SleepChip extends StatelessWidget {
  const _SleepChip({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final SpyPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? palette.accent.withValues(alpha: 0.16)
              : palette.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? palette.accent : palette.border),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? palette.accent : palette.textPrimary,
          ),
        ),
      ),
    );
  }
}
