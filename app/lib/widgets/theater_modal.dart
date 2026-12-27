import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/karaoke_controls.dart';
import 'package:spytify_ferrum/widgets/karaoke_lyrics.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';

/// Trình phát toàn màn hình trên điện thoại, có lời chạy kiểu karaoke.
Future<void> showTheaterModal(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  barrierColor: controller.palette.canvas,
  builder: (_) => _TheaterDialog(controller: controller),
);

class _TheaterDialog extends StatefulWidget {
  const _TheaterDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_TheaterDialog> createState() => _TheaterDialogState();
}

class _TheaterDialogState extends State<_TheaterDialog> {
  double _offsetSec = 0;
  late String _trackId = widget.controller.snapshot.trackId;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final id = widget.controller.snapshot.trackId;
    if (!mounted || id == _trackId) return;
    setState(() {
      _trackId = id;
      _offsetSec = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final p = c.palette;
        final s = c.snapshot;
        // Máy thấp thì thu bìa lại để lời còn chỗ.
        final cover = (MediaQuery.sizeOf(context).height * 0.2).clamp(
          96.0,
          220.0,
        );
        return Dialog(
          insetPadding: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(),
          backgroundColor: p.canvas,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (p.isGlass)
                IgnorePointer(
                  child: SpyGrainWave(controller: c, prominent: true),
                ),
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              KaraokeBackButton(
                                controller: c,
                                size: 48,
                                tooltip: tr('Đóng', 'Close'),
                                onTap: () {
                                  final nav = Navigator.of(context);
                                  if (nav.canPop()) nav.pop();
                                },
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: KaraokeTitle(controller: c)),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SpyGrainCover(
                            controller: c,
                            url: s.coverArt,
                            assetPath:
                                refArtFor(s.title) ?? refArtFor(s.artist),
                            size: cover,
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: KaraokeLyrics(
                              controller: c,
                              offsetSec: _offsetSec,
                              lineSize: 48,
                              sideSize: 22,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildPanel(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPanel() {
    final c = widget.controller;
    final p = c.palette;
    final s = c.snapshot;
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 36,
      rim: 6,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KaraokeProgress(controller: c),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Trộn bài', 'Shuffle'),
                  icon: Icons.shuffle_rounded,
                  size: 22,
                  active: s.shuffle,
                  onTap: c.toggleShuffle,
                ),
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Bài trước', 'Previous'),
                  icon: Icons.skip_previous_rounded,
                  size: 30,
                  onTap: c.prevTrack,
                ),
                KaraokePlayButton(controller: c, size: 60),
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Bài tiếp', 'Next'),
                  icon: Icons.skip_next_rounded,
                  size: 30,
                  onTap: c.nextTrack,
                ),
                KaraokeIconButton(
                  palette: p,
                  tooltip: tr('Chế độ lặp', 'Repeat'),
                  icon: s.repeatMode == 'one'
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 22,
                  active: s.repeatMode != 'off',
                  onTap: c.cycleRepeatMode,
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  KaraokeVocalToggle(
                    controller: c,
                    label: tr('Tách giọng', 'No vocals'),
                  ),
                  const SizedBox(width: 10),
                  KaraokeOffsetStepper(
                    palette: p,
                    value: _offsetSec,
                    showPrefix: false,
                    onChanged: (v) => setState(() => _offsetSec = v),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
