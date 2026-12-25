import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';

/// Nút tròn bằng kính ở góc trên, dùng để rời karaoke.
class KaraokeBackButton extends StatelessWidget {
  const KaraokeBackButton({
    super.key,
    required this.controller,
    required this.tooltip,
    required this.onTap,
    this.size = 52,
  });

  final FerrumController controller;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    return SizedBox.square(
      dimension: size,
      child: SpyGlass(
        palette: p,
        blurEnabled: !controller.profile.lowPowerEffects,
        radius: size / 2,
        child: Material(
          type: MaterialType.transparency,
          child: Tooltip(
            message: tooltip,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(
                child: Icon(
                  Icons.chevron_left_rounded,
                  size: 26,
                  color: p.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tên bài và ca sĩ đang phát.
class KaraokeTitle extends StatelessWidget {
  const KaraokeTitle({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final s = controller.snapshot;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.hasTrack ? s.title : tr('Chưa chọn bài hát', 'No song selected'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        if (s.hasTrack && s.artist.isNotEmpty)
          Text(
            s.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          ),
      ],
    );
  }
}

class KaraokeIconButton extends StatelessWidget {
  const KaraokeIconButton({
    super.key,
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.size = 26,
  });

  final SpyPalette palette;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    style: IconButton.styleFrom(
      fixedSize: const Size.square(48),
      padding: EdgeInsets.zero,
    ),
    icon: Icon(
      icon,
      size: size,
      color: onTap == null
          ? palette.textMuted
          : active
          ? palette.accent
          : palette.textPrimary,
    ),
  );
}

class KaraokePlayButton extends StatelessWidget {
  const KaraokePlayButton({
    super.key,
    required this.controller,
    this.size = 52,
  });

  final FerrumController controller;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final s = controller.snapshot;
    return IconButton(
      tooltip: s.isPlaying ? tr('Tạm dừng', 'Pause') : tr('Phát', 'Play'),
      onPressed: s.hasTrack ? controller.togglePause : null,
      style: IconButton.styleFrom(
        fixedSize: Size.square(size),
        padding: EdgeInsets.zero,
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        disabledBackgroundColor: p.surfaceElevated,
        disabledForegroundColor: p.textMuted,
      ),
      icon: s.isLoading
          ? SizedBox.square(
              dimension: size * 0.42,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: p.onAccent,
              ),
            )
          : Icon(
              s.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: size * 0.56,
            ),
    );
  }
}

/// Thời gian đã phát, thanh tua và thời lượng.
class KaraokeProgress extends StatelessWidget {
  const KaraokeProgress({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final s = c.snapshot;
    final total = s.durationSec.toInt();
    final style = TextStyle(
      fontSize: 15,
      color: p.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        Text(
          c.isLiveStream
              ? tr('Trực tiếp', 'Live')
              : formatTrackTime(s.positionSec.floor()),
          style: style,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SpySeekBar(
            palette: p,
            progress: total > 0 ? s.positionSec / total : 0,
            durationSecs: total,
            enabled: s.hasTrack && total > 0 && !c.isLiveStream,
            onSeek: c.seekTo,
          ),
        ),
        if (!c.isLiveStream) ...[
          const SizedBox(width: 12),
          Text(formatTrackTime(total), style: style),
        ],
      ],
    );
  }
}

/// Nút bật tắt hình viên thuốc, đảo màu khi đang bật.
class KaraokeToggle extends StatelessWidget {
  const KaraokeToggle({
    super.key,
    required this.palette,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.tooltip,
    this.showLabel = true,
  });

  final SpyPalette palette;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final foreground = onTap == null
        ? p.textMuted
        : selected
        ? p.canvas
        : p.textPrimary;
    final pill = Semantics(
      button: true,
      toggled: selected,
      label: showLabel ? null : label,
      child: Material(
        color: selected ? p.textPrimary : p.textPrimary.withValues(alpha: 0.12),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: showLabel ? 18 : 13),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22, color: foreground),
                  if (showLabel) ...[
                    const SizedBox(width: 8),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: foreground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final hint = tooltip ?? (showLabel ? null : label);
    return hint == null ? pill : Tooltip(message: hint, child: pill);
  }
}

class KaraokeVocalToggle extends StatelessWidget {
  const KaraokeVocalToggle({
    super.key,
    required this.controller,
    required this.label,
    this.showLabel = true,
  });

  final FerrumController controller;
  final String label;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final s = controller.snapshot;
    return KaraokeToggle(
      palette: controller.palette,
      label: label,
      icon: Icons.mic_none_rounded,
      selected: s.vocalCut,
      showLabel: showLabel,
      onTap: () => controller.setEq10Bands(
        enabled: s.eqEnabled,
        gains: List<double>.generate(
          10,
          (i) => i < s.eqBands.length ? s.eqBands[i].toDouble() : 0.0,
        ),
        vocalCut: !s.vocalCut,
      ),
    );
  }
}

/// Chỉnh lời sớm hoặc muộn hơn nhạc, mỗi lần nửa giây.
class KaraokeOffsetStepper extends StatelessWidget {
  const KaraokeOffsetStepper({
    super.key,
    required this.palette,
    required this.value,
    required this.onChanged,
    this.showPrefix = true,
  });

  final SpyPalette palette;
  final double value;
  final ValueChanged<double> onChanged;
  final bool showPrefix;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final sign = value > 0 ? '+' : '';
    final number = value.toStringAsFixed(1);
    final amount = tr(
      '$sign${number.replaceAll('.', ',')} giây',
      '$sign$number s',
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: p.textPrimary.withValues(alpha: 0.12),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KaraokeIconButton(
            palette: p,
            tooltip: tr('Lời chậm lại 0,5 giây', 'Lyrics 0.5 s later'),
            icon: Icons.remove_rounded,
            size: 20,
            onTap: () => onChanged(value - 0.5),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Text(
              showPrefix ? tr('Lời $amount', 'Lyrics $amount') : amount,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          KaraokeIconButton(
            palette: p,
            tooltip: tr('Lời nhanh lên 0,5 giây', 'Lyrics 0.5 s earlier'),
            icon: Icons.add_rounded,
            size: 20,
            onTap: () => onChanged(value + 0.5),
          ),
        ],
      ),
    );
  }
}

/// Nút âm lượng, bấm để mở thanh kéo phía trên.
class KaraokeVolumeButton extends StatelessWidget {
  const KaraokeVolumeButton({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final volume = c.snapshot.volume.clamp(0.0, 1.0);
    return MenuAnchor(
      alignmentOffset: const Offset(-96, 14),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.dialogSurface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: p.borderStrong),
          ),
        ),
      ),
      menuChildren: [
        ListenableBuilder(
          listenable: c,
          builder: (context, _) => SizedBox(
            width: 240,
            child: Slider(
              value: c.snapshot.volume.clamp(0.0, 1.0),
              onChanged: c.setVolume,
              activeColor: p.textPrimary,
              inactiveColor: p.textPrimary.withValues(alpha: 0.24),
            ),
          ),
        ),
      ],
      builder: (context, menu, _) => KaraokeIconButton(
        palette: p,
        tooltip: tr(
          'Âm lượng (${(volume * 100).round()}%)',
          'Volume (${(volume * 100).round()}%)',
        ),
        icon: volume <= 0.01
            ? Icons.volume_off_rounded
            : volume < 0.5
            ? Icons.volume_down_rounded
            : Icons.volume_up_rounded,
        size: 22,
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}
