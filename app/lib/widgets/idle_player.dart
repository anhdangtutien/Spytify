import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Viên kính thay cho trình phát khi chưa có bài hoặc khi trình phát bị thu lại.
class IdlePlayer extends StatelessWidget {
  const IdlePlayer({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final title = !snap.hasTrack
        ? tr('Chưa phát bài hát', 'Nothing playing')
        : (snap.artist.isEmpty ? snap.title : '${snap.title}, ${snap.artist}');
    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        height: ShellMetrics.idlePlayerHeight,
        child: SpyGlass(
          palette: p,
          blurEnabled: !c.profile.lowPowerEffects,
          radius: ShellMetrics.idlePlayerHeight / 2,
          rim: 5,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (snap.hasTrack)
                IconButton(
                  tooltip: snap.isPlaying
                      ? tr('Tạm dừng', 'Pause')
                      : tr('Phát', 'Play'),
                  onPressed: c.togglePause,
                  padding: EdgeInsets.zero,
                  iconSize: 20,
                  color: p.textPrimary,
                  icon: Icon(
                    snap.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                )
              else
                const SizedBox(width: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                onPressed: () => c.setPlayerBarOpen(true),
                style: TextButton.styleFrom(
                  foregroundColor: p.textPrimary,
                  textStyle: const TextStyle(
                    fontFamily: kSpyTextFont,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
                label: Text(tr('Mở thanh phát nhạc', 'Open player bar')),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
