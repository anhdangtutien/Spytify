import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

String trackSourceName(TrackSource source) => switch (source) {
  TrackSource.youTube => 'YouTube',
  TrackSource.audius => 'Audius',
  TrackSource.soundCloud => 'SoundCloud',
  TrackSource.local => 'Trên máy',
  TrackSource.catalog => 'Spytify',
};

/// Thêm bài vào cuối hàng chờ rồi báo lại bằng dòng thông báo ngắn.
Future<void> enqueueWithNotice(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) async {
  final messenger = ScaffoldMessenger.of(context);
  await controller.enqueueTrack(track);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(controller.statusNotice ?? 'Đã thêm vào cuối hàng chờ.'),
        duration: const Duration(seconds: 2),
      ),
    );
}

enum _TrackAction { queue, album, download, remove }

/// Một dòng bài hát, dùng chung cho máy tính và điện thoại ([compact]).
class SpyTrackRow extends StatelessWidget {
  const SpyTrackRow({
    super.key,
    required this.controller,
    required this.track,
    required this.number,
    required this.onPlay,
    this.compact = false,
    this.onRemove,
  });

  final FerrumController controller;
  final TrackItem track;
  final int number;
  final VoidCallback onPlay;
  final bool compact;

  /// Bỏ bài khỏi album đang mở; để trống ở những danh sách khác.
  final VoidCallback? onRemove;

  Future<void> _openMenu(BuildContext anchor, BuildContext context) async {
    final action = await showSpyAnchoredPopover<_TrackAction>(
      anchorContext: anchor,
      palette: controller.palette,
      alignRight: true,
      items: [
        const SpyPopoverItem(
          value: _TrackAction.queue,
          label: 'Thêm vào hàng chờ',
          icon: Icons.queue_music_rounded,
        ),
        const SpyPopoverItem(
          value: _TrackAction.album,
          label: 'Thêm vào album',
          icon: Icons.library_add_outlined,
        ),
        if (compact)
          const SpyPopoverItem(
            value: _TrackAction.download,
            label: 'Tải xuống',
            icon: Icons.download_rounded,
          ),
        if (onRemove != null)
          const SpyPopoverItem(
            value: _TrackAction.remove,
            label: 'Bỏ khỏi album này',
            icon: Icons.playlist_remove_rounded,
          ),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _TrackAction.queue:
        await enqueueWithNotice(context, controller, track);
      case _TrackAction.album:
        await showAddToAlbumDialog(context, controller, track);
      case _TrackAction.download:
        await showDownloadOptionsModal(context, controller, track);
      case _TrackAction.remove:
        onRemove?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final active = c.snapshot.hasTrack && c.snapshot.trackId == track.id;
    final favorite = c.favoriteIds.contains(track.id);
    final source = trackSourceName(track.source);
    final muted = TextStyle(fontSize: 14, color: p.textSecondary);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onPlay,
        child: Container(
          height: 60,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: [
              if (!compact) ...[
                SizedBox(
                  width: 28,
                  child: Center(
                    child: active
                        ? Icon(
                            Icons.graphic_eq_rounded,
                            size: 20,
                            color: p.accent,
                          )
                        : Text('$number', style: muted),
                  ),
                ),
                const SizedBox(width: 12),
                buildTrackArtwork(
                  url: track.coverArt,
                  palette: p,
                  size: 46,
                  radius: 14,
                  active: active,
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: active ? p.accent : p.textPrimary,
                      ),
                    ),
                    Text(
                      compact ? '${track.artist}, $source' : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ],
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 12),
                SizedBox(width: 92, child: Text(source, style: muted)),
                SizedBox(
                  width: 56,
                  child: Text(
                    formatTrackDuration(track.durationSecs.toInt()),
                    textAlign: TextAlign.right,
                    style: muted.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              IconButton(
                tooltip: favorite ? 'Bỏ yêu thích' : 'Yêu thích',
                onPressed: () => c.toggleFavorite(track),
                iconSize: 20,
                color: favorite ? p.accent : p.textPrimary,
                icon: Icon(
                  favorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                ),
              ),
              if (!compact)
                IconButton(
                  tooltip: 'Tải xuống',
                  onPressed: () => showDownloadOptionsModal(context, c, track),
                  iconSize: 20,
                  color: p.textPrimary,
                  icon: const Icon(Icons.download_rounded),
                ),
              Builder(
                builder: (anchor) => IconButton(
                  tooltip: 'Thêm lựa chọn',
                  onPressed: () => _openMenu(anchor, context),
                  iconSize: 20,
                  color: p.textPrimary,
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
