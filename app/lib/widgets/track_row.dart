import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/row_drag.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

String trackSourceName(TrackSource source) => switch (source) {
  TrackSource.youTube => 'YouTube',
  TrackSource.audius => 'Audius',
  TrackSource.soundCloud => 'SoundCloud',
  TrackSource.local => tr('Trên máy', 'On this device'),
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
        content: Text(
          controller.statusNotice ??
              tr(
                'Đã thêm vào cuối hàng chờ.',
                'Added to the end of the queue.',
              ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
}

enum _TrackAction {
  favorite,
  queue,
  album,
  download,
  remove,
  adminEdit,
  adminDelete,
}

/// Bài đã tải vẫn mở được hộp tải xuống, để lấy thêm video hoặc bản không lời.
String downloadLabel(FerrumController controller, TrackItem track) =>
    controller.isTrackDownloaded(track)
    ? tr('Đã tải, bấm để tải thêm', 'Downloaded, tap for more')
    : tr('Tải xuống', 'Download');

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
    this.onAdminEdit,
    this.onAdminDelete,
    this.reorderIndex,
    this.note,
    this.time,
  });

  /// Chiều cao cố định, để tính chỗ thả khi kéo sắp xếp.
  static const double height = 60;

  final FerrumController controller;
  final TrackItem track;
  final int number;
  final VoidCallback onPlay;
  final bool compact;

  /// Bỏ bài khỏi album đang mở; để trống ở những danh sách khác.
  final VoidCallback? onRemove;

  /// Hành động quản trị Spytify Artist: sửa hoặc yêu cầu sửa nội dung bài hát.
  final VoidCallback? onAdminEdit;

  /// Hành động quản trị Spytify Artist: xóa bài hát khỏi danh mục.
  final VoidCallback? onAdminDelete;

  /// Cho phép kéo thả đổi vị trí bài hát khi khác null.
  final int? reorderIndex;

  /// Chữ thay cho tên nguồn nhạc, ví dụ tên album.
  final String? note;

  /// Lúc nghe bài, chỉ có ở mục Nghe gần đây.
  final String? time;

  Future<void> _openMenu(BuildContext anchor, BuildContext context) async {
    final action = await showSpyAnchoredPopover<_TrackAction>(
      anchorContext: anchor,
      palette: controller.palette,
      alignRight: true,
      items: [
        if (compact && time != null)
          SpyPopoverItem(
            value: _TrackAction.favorite,
            label: controller.favoriteIds.contains(track.id)
                ? tr('Bỏ yêu thích', 'Unlike')
                : tr('Yêu thích', 'Like'),
            icon: controller.favoriteIds.contains(track.id)
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
          ),
        SpyPopoverItem(
          value: _TrackAction.queue,
          label: tr('Thêm vào hàng chờ', 'Add to queue'),
          icon: Icons.queue_music_rounded,
        ),
        SpyPopoverItem(
          value: _TrackAction.album,
          label: tr('Thêm vào album', 'Add to album'),
          icon: Icons.library_add_outlined,
        ),
        if (compact)
          SpyPopoverItem(
            value: _TrackAction.download,
            label: downloadLabel(controller, track),
            icon: controller.isTrackDownloaded(track)
                ? Icons.check_rounded
                : Icons.download_rounded,
          ),
        if (onRemove != null)
          SpyPopoverItem(
            value: _TrackAction.remove,
            label: tr('Bỏ khỏi album này', 'Remove from this album'),
            icon: Icons.playlist_remove_rounded,
          ),
        if (onAdminEdit != null || onAdminDelete != null) ...[
          const SpyPopoverItem.divider(),
          const SpyPopoverItem.header('Admin'),
          if (onAdminEdit != null)
            SpyPopoverItem(
              value: _TrackAction.adminEdit,
              label: tr('Sửa / Yêu cầu sửa nội dung', 'Edit / Request changes'),
              icon: Icons.edit_note_rounded,
            ),
          if (onAdminDelete != null)
            SpyPopoverItem(
              value: _TrackAction.adminDelete,
              label: tr('Xóa bài hát', 'Delete song'),
              icon: Icons.delete_outline_rounded,
              danger: true,
            ),
        ],
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _TrackAction.favorite:
        await controller.toggleFavorite(track);
      case _TrackAction.queue:
        await enqueueWithNotice(context, controller, track);
      case _TrackAction.album:
        await showAddToAlbumDialog(context, controller, track);
      case _TrackAction.download:
        await showDownloadOptionsModal(context, controller, track);
      case _TrackAction.remove:
        onRemove?.call();
      case _TrackAction.adminEdit:
        onAdminEdit?.call();
      case _TrackAction.adminDelete:
        onAdminDelete?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final active = c.snapshot.hasTrack && c.snapshot.trackId == track.id;
    final favorite = c.favoriteIds.contains(track.id);
    final downloaded = c.isTrackDownloaded(track);
    final source = note ?? trackSourceName(track.source);
    final muted = TextStyle(fontSize: 14, color: p.textSecondary);

    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onPlay,
        child: Container(
          height: height,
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
              ],
              buildTrackArtwork(
                url: track.coverArt,
                palette: p,
                size: 46,
                radius: 14,
                active: active,
              ),
              const SizedBox(width: 14),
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
                    Row(
                      children: [
                        // Màn hẹp không có nút tải nên vòng tròn tải / dấu tick nằm ở đây.
                        if (compact && c.isTrackDownloading(track)) ...[
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.accent,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ] else if (compact &&
                            c.isTrackQueuedForDownload(track)) ...[
                          Icon(
                            Icons.hourglass_top_rounded,
                            size: 14,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 4),
                        ] else if (compact && downloaded) ...[
                          Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: p.accent,
                            semanticLabel: tr('Đã tải', 'Downloaded'),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            compact && time == null
                                ? '${track.artist}, $source'
                                : track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (time != null && time!.isNotEmpty) ...[
                const SizedBox(width: 10),
                SizedBox(
                  width: compact ? null : 124,
                  child: Text(time!, maxLines: 1, style: muted),
                ),
              ],
              if (!compact) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: note == null ? 92 : 168,
                  child: Text(
                    source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ),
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
              if (!compact || time == null)
                IconButton(
                  tooltip: favorite
                      ? tr('Bỏ yêu thích', 'Unlike')
                      : tr('Yêu thích', 'Like'),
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
                  tooltip: c.isTrackDownloading(track)
                      ? tr('Đang tải xuống...', 'Downloading...')
                      : c.isTrackQueuedForDownload(track)
                      ? tr('Đang chờ tải...', 'Queued for download...')
                      : downloadLabel(c, track),
                  onPressed: () => showDownloadOptionsModal(context, c, track),
                  iconSize: 20,
                  color: downloaded ? p.accent : p.textPrimary,
                  icon: c.isTrackDownloading(track)
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.accent,
                          ),
                        )
                      : c.isTrackQueuedForDownload(track)
                      ? Icon(
                          Icons.hourglass_top_rounded,
                          size: 18,
                          color: p.textSecondary,
                        )
                      : Icon(
                          downloaded
                              ? Icons.check_rounded
                              : Icons.download_rounded,
                        ),
                ),
              Builder(
                builder: (anchor) => IconButton(
                  tooltip: tr('Thêm lựa chọn', 'More options'),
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
    if (reorderIndex != null) {
      return SpyRowDragListener(
        index: reorderIndex!,
        child: row,
      );
    }
    return row;
  }
}
