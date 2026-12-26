import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/listening_waves.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/karaoke_controls.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Ô "Sóng nền" trong phần Giao diện, bấm để mở màn chọn sóng.
class SpyWaveTile extends StatelessWidget {
  const SpyWaveTile({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final next = c.waves.next;
    final shape = BorderRadius.circular(16);
    return Semantics(
      button: true,
      child: Material(
        color: p.surface,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showWavePicker(context, c),
          borderRadius: shape,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(color: p.borderStrong),
            ),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 112,
                    height: 72,
                    color: p.canvas,
                    child: SpyGrainWave(
                      controller: c,
                      wave: c.waves.selected,
                      preview: true,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.waves.selected.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        !p.isGlass
                            ? tr(
                                'Chỉ hiện với nền Đen hoặc Trắng',
                                'Shows on the Black and White themes',
                              )
                            : next == null
                            ? tr('Đã mở cả 8 kiểu', 'All 8 waves unlocked')
                            : _nextLabel(c.waves, next),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 24,
                  color: p.textSecondary,
                ),
                const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _nextLabel(ListeningWaves waves, SpyWave next) {
  final left = listeningTimeLabel(next.minutes - waves.minutes);
  return tr(
    'Còn $left để mở ${next.label}',
    '$left left to unlock ${next.label}',
  );
}

/// Màn chọn sóng nền toàn màn hình, nền phía sau là chính kiểu đang xem.
Future<void> showWavePicker(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  barrierColor: controller.palette.canvas,
  builder: (_) => _WavePickerDialog(controller: controller),
);

class _WavePickerDialog extends StatefulWidget {
  const _WavePickerDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_WavePickerDialog> createState() => _WavePickerDialogState();
}

class _WavePickerDialogState extends State<_WavePickerDialog> {
  late SpyWave _shown = widget.controller.waves.selected;

  void _pick(SpyWave wave) {
    setState(() => _shown = wave);
    if (widget.controller.waves.isUnlocked(wave)) {
      widget.controller.setWave(wave);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final p = c.palette;
        final size = MediaQuery.sizeOf(context);
        final phone = size.width < 700;
        final waves = c.waves;
        final next = waves.next;
        final locked = !waves.isUnlocked(_shown);
        final muted = TextStyle(fontSize: 15, color: p.textSecondary);
        final status = !p.isGlass
            ? tr(
                'Giao diện Giáng sinh không có sóng nền. Kiểu bạn chọn sẽ hiện khi đổi về nền Đen hoặc Trắng.',
                'Christmas themes have no wave. Your pick shows once you switch to Black or White.',
              )
            : locked
            ? tr(
                'Đang xem thử ${_shown.label}. Nghe đủ ${listeningTimeLabel(_shown.minutes)} để dùng.',
                'Previewing ${_shown.label}. Listen for ${listeningTimeLabel(_shown.minutes)} to use it.',
              )
            : tr(
                'Bạn đã nghe ${listeningTimeLabel(waves.minutes)}. Chỉ tính lúc nhạc đang phát.',
                "You've listened for ${listeningTimeLabel(waves.minutes)}. Only playing time counts.",
              );

        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KaraokeBackButton(
              controller: c,
              size: 48,
              tooltip: tr('Đóng', 'Close'),
              onTap: () => Navigator.of(context).pop(),
            ),
            SizedBox(height: phone ? 12 : 24),
            Text(
              tr('Sóng nền', 'Waves').toUpperCase(),
              style: spyDisplayStyle(
                p,
                size: phone ? 48 : 72,
                weight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SpyGlass(
                palette: p,
                blurEnabled: !c.profile.lowPowerEffects,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      next == null
                          ? tr('Bạn đã mở cả 8 kiểu', 'All 8 waves unlocked')
                          : _nextLabel(waves, next),
                      style: spyDisplayStyle(p, size: 22),
                    ),
                    const SizedBox(height: 12),
                    _Progress(
                      palette: p,
                      value: next == null ? 1 : waves.minutes / next.minutes,
                      height: 10,
                    ),
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(status, style: muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );

        return Dialog(
          insetPadding: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(),
          backgroundColor: p.canvas,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: SpyGrainWave(
                  controller: c,
                  wave: _shown,
                  prominent: true,
                ),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final inset = phone ? 16.0 : 48.0;
                    final gap = phone ? 12.0 : 14.0;
                    final columns = phone ? 2 : 4;
                    final inner = (box.maxWidth - inset * 2).clamp(0.0, 1344.0);
                    final cardWidth = (inner - gap * (columns - 1)) / columns;
                    return SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: phone ? 12 : 32,
                            ),
                            child: SizedBox(
                              width: inner,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  header,
                                  SizedBox(height: phone ? 120 : 40),
                                  Wrap(
                                    spacing: gap,
                                    runSpacing: gap,
                                    children: [
                                      for (final wave in SpyWave.values)
                                        SizedBox(
                                          width: cardWidth,
                                          child: _WaveCard(
                                            controller: c,
                                            wave: wave,
                                            shown: wave == _shown,
                                            onTap: () => _pick(wave),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WaveCard extends StatelessWidget {
  const _WaveCard({
    required this.controller,
    required this.wave,
    required this.shown,
    required this.onTap,
  });

  final FerrumController controller;
  final SpyWave wave;

  /// Đang hiện ở nền phía sau, có thể chỉ là xem thử.
  final bool shown;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final waves = controller.waves;
    final unlocked = waves.isUnlocked(wave);
    final using = waves.selected == wave;
    final shape = BorderRadius.circular(24);
    final tag = using
        ? tr('Đang dùng', 'In use')
        : unlocked
        ? tr('Đã mở', 'Unlocked')
        : listeningTimeLabel(wave.minutes);
    final tagInk = using ? p.onAccent : p.textPrimary;
    return Semantics(
      button: true,
      selected: using,
      child: Material(
        color: p.dialogSurface,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: using
                    ? p.accent
                    : shown
                    ? p.textPrimary
                    : p.borderStrong,
                width: using || shown ? 3 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 108,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: p.canvas,
                        child: ExcludeSemantics(
                          child: Opacity(
                            opacity: unlocked ? 1 : 0.42,
                            child: SpyGrainWave(
                              controller: controller,
                              wave: wave,
                              preview: true,
                            ),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.topLeft,
                        child: Container(
                          height: 30,
                          margin: const EdgeInsets.all(10),
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          decoration: BoxDecoration(
                            color: using ? p.accent : p.canvas,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: using ? p.accent : p.borderStrong,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!unlocked) ...[
                                Icon(
                                  Icons.lock_rounded,
                                  size: 14,
                                  color: tagInk,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Text(
                                tag,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: tagInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 11, 16, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        wave.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        wave.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: p.textSecondary),
                      ),
                      const SizedBox(height: 9),
                      _Progress(
                        palette: p,
                        value: unlocked ? 1 : waves.minutes / wave.minutes,
                        height: 4,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.palette,
    required this.value,
    required this.height,
  });

  final SpyPalette palette;
  final double value;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LinearProgressIndicator(
      value: value.clamp(0.0, 1.0),
      minHeight: height,
      borderRadius: BorderRadius.circular(height / 2),
      color: palette.accent,
      backgroundColor: palette.borderStrong,
    ),
  );
}

/// Báo vừa nghe đủ giờ để mở một kiểu sóng, ở góc trên của app.
class WaveUnlockNotice extends StatelessWidget {
  const WaveUnlockNotice({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final wave = c.unlockedWave!;
    final phone = MediaQuery.sizeOf(context).width < 700;
    final title = tr('Đã mở ${wave.label}', '${wave.label} unlocked');
    return Positioned(
      top: phone ? MediaQuery.paddingOf(context).top + 12 : 84,
      right: phone ? 12 : 28,
      left: phone ? 12 : null,
      width: phone ? null : 372,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(wave),
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * -8),
            child: child,
          ),
        ),
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Material(
            color: p.dialogSurface,
            borderRadius: BorderRadius.circular(28),
            elevation: 12,
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: p.borderStrong),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: spyDisplayStyle(p, size: 24)),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      'Bạn vừa nghe đủ ${listeningTimeLabel(wave.minutes)}.',
                      "You've listened for ${listeningTimeLabel(wave.minutes)}.",
                    ),
                    style: TextStyle(fontSize: 15, color: p.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SpyPillButton(
                        palette: p,
                        label: tr('Dùng ngay', 'Use it now'),
                        primary: true,
                        onTap: () => c.setWave(wave),
                      ),
                      SpyPillButton(
                        palette: p,
                        label: tr('Để sau', 'Later'),
                        onTap: c.dismissUnlockedWave,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
