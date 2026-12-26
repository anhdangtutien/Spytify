import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/cover_pixels.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart' show SpySeekBar;
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Cỡ cửa sổ trình phát ghim. Phải khớp với MiniPlayerSize trong
/// windows/runner/flutter_window.cpp.
const Size kMiniPlayerSize = Size(420, 124);

/// Trình phát ghim nổi trên các cửa sổ khác. Hạt pixel mang màu ảnh bìa tan dần từ góc phải trên.
///
/// Không dùng Tooltip ở đây: cửa sổ quá thấp nên nhãn luôn bị cắt.
class SpyMiniPlayer extends StatelessWidget {
  const SpyMiniPlayer({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final playing = snap.hasTrack;
    final duration = snap.durationSec.toDouble();
    return Scaffold(
      backgroundColor: p.canvas,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => Win32Bridge.dragWindow(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CoverCornerPixels(
              url: playing ? snap.coverArt : null,
              assetPath: playing ? refArtFor(snap.title) : null,
              fallback: p.accent,
              isLight: p.isLight,
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: ColoredBox(
                        color: p.surfaceElevated,
                        child: playing
                            ? SpyCoverImage(
                                url: snap.coverArt,
                                assetPath: refArtFor(snap.title),
                                fit: BoxFit.cover,
                                fallback: _logo(c),
                              )
                            : _logo(c),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 6, 4),
                    child: Column(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(child: _buildTitle(c, p, playing)),
                              _button(
                                p,
                                label: tr('Mở cửa sổ lớn', 'Open full window'),
                                icon: Icons.open_in_full_rounded,
                                size: 16,
                                backed: true,
                                onTap: c.toggleFloatingMiniPlayer,
                              ),
                              _button(
                                p,
                                label: c.minimizeToTray
                                    ? tr('Thu xuống khay', 'Hide to tray')
                                    : tr('Đóng ứng dụng', 'Close app'),
                                icon: Icons.close_rounded,
                                size: 18,
                                backed: true,
                                onTap: () => c.minimizeToTray
                                    ? Win32Bridge.hideToTray()
                                    : Win32Bridge.closeWindow(),
                              ),
                            ],
                          ),
                        ),
                        _buildControls(context, c, p, playing),
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: SpySeekBar(
                            palette: p,
                            progress: duration > 0
                                ? snap.positionSec / duration
                                : 0,
                            durationSecs: snap.durationSec.toInt(),
                            enabled: playing && duration > 0,
                            onSeek: c.seekTo,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _logo(FerrumController c) =>
      Center(child: SpyGrainLogo(controller: c, width: 88));

  Widget _buildTitle(FerrumController c, SpyPalette p, bool playing) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        playing ? c.snapshot.title : tr('Chưa phát bài nào', 'Nothing playing'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          height: 1.25,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      if (playing)
        Text(
          c.nowPlayingCredit,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, height: 1.25, color: p.textSecondary),
        ),
    ],
  );

  Widget _buildControls(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
    bool playing,
  ) {
    final muted = c.snapshot.volume <= 0.01;
    final isPlaying = c.snapshot.isPlaying;
    final liked = playing && c.favoriteIds.contains(c.snapshot.trackId);
    return Row(
      children: [
        _button(
          p,
          label: tr('Bài trước', 'Previous song'),
          icon: Icons.skip_previous_rounded,
          onTap: playing ? c.prevTrack : null,
        ),
        const SizedBox(width: 4),
        Semantics(
          button: true,
          label: isPlaying ? tr('Tạm dừng', 'Pause') : tr('Phát', 'Play'),
          child: Material(
            color: playing ? p.textPrimary : p.surfaceElevated,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: playing ? c.togglePause : null,
              child: SizedBox.square(
                dimension: 44,
                child: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 26,
                  color: playing ? p.canvas : p.textMuted,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        _button(
          p,
          label: tr('Bài tiếp', 'Next song'),
          icon: Icons.skip_next_rounded,
          onTap: playing ? c.nextTrack : null,
        ),
        const Spacer(),
        _button(
          p,
          label: liked
              ? tr('Bỏ khỏi yêu thích', 'Remove from liked songs')
              : tr('Thêm vào yêu thích', 'Add to liked songs'),
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          size: 20,
          color: liked ? p.accent : null,
          onTap: playing ? c.toggleCurrentTrackFavorite : null,
        ),
        _button(
          p,
          label: muted ? tr('Bật tiếng', 'Unmute') : tr('Tắt tiếng', 'Mute'),
          icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          size: 20,
          onTap: c.toggleMute,
        ),
        SizedBox(
          width: 66,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: p.textPrimary,
              inactiveTrackColor: p.textPrimary.withValues(alpha: 0.24),
              thumbColor: p.textPrimary,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: c.snapshot.volume.clamp(0.0, 1.0),
              semanticFormatterCallback: (v) => tr(
                'Âm lượng ${(v * 100).round()}%',
                'Volume ${(v * 100).round()}%',
              ),
              onChanged: c.setVolume,
            ),
          ),
        ),
      ],
    );
  }

  Widget _button(
    SpyPalette p, {
    required String label,
    required IconData icon,
    required VoidCallback? onTap,
    double size = 24,
    Color? color,
    bool backed = false,
  }) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    child: InkResponse(
      onTap: onTap,
      radius: 20,
      child: SizedBox.square(
        dimension: 40,
        child: Center(
          // Đệm nền để biểu tượng vẫn rõ khi nằm trên hạt màu.
          child: Container(
            width: 30,
            height: 30,
            decoration: backed
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.canvas.withValues(alpha: 0.72),
                  )
                : null,
            child: Icon(
              icon,
              size: size,
              color: onTap == null ? p.textMuted : color ?? p.textPrimary,
            ),
          ),
        ),
      ),
    ),
  );
}
