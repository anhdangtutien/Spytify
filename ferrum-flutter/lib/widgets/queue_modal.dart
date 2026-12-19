import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

Future<void> showQueueModal(
  BuildContext context,
  FerrumController controller,
) async {
  await controller.loadQueue();
  if (controller.smartDjTracks.isEmpty) {
    await controller.loadSmartDj(controller.selectedMood);
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _QueueDialog(controller: controller),
  );
}

Future<void> showCreateAlbumFromQueueDialog(
  BuildContext context,
  FerrumController controller,
  List<TrackItem> tracks,
) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) =>
        _CreateAlbumFromQueueDialog(controller: controller, tracks: tracks),
  );
}

class _QueueDialog extends StatelessWidget {
  const _QueueDialog({required this.controller});

  final FerrumController controller;

  String _fmtDuration(BigInt secs) {
    final total = secs.toInt();
    if (total <= 0) return '3:30';
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final p = c.palette;
        final snap = c.snapshot;
        final items = c.queue;
        final suggestions = c.smartDjTracks;
        final featured = suggestions.isNotEmpty ? suggestions.first : null;
        final restSuggestions = suggestions.length > 1
            ? suggestions.sublist(1)
            : <TrackItem>[];
        final repeatLabel = switch (snap.repeatMode) {
          'one' => 'Lặp 1',
          'off' => 'Không lặp',
          _ => 'Lặp tất cả',
        };

        return Dialog(
          alignment: Alignment.centerRight,
          insetPadding: const EdgeInsets.only(left: 24, top: 8, bottom: 8),
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(18),
            ),
            side: BorderSide(color: p.border),
          ),
          child: SizedBox(
            width: 440,
            height: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.queue_music_rounded,
                          size: 16,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Hàng đợi & Smart DJ',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                                InkWell(
                                  onTap: () => showRemoteModal(context, c),
                                  borderRadius: BorderRadius.circular(999),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0EA5E9)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: const Color(0xFF38BDF8)
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: const Text(
                                      'PC Remote',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF38BDF8),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              'Smart DJ tự động nối tiếp · ${items.length} bài trong hàng đợi',
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: c.toggleShuffle,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: snap.shuffle
                                ? p.accent.withValues(alpha: 0.16)
                                : p.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: snap.shuffle ? p.accent : p.border,
                            ),
                          ),
                          child: Text(
                            'FRESH',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: snap.shuffle ? p.accent : p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Làm mới gợi ý Smart DJ',
                        onPressed: () => c.loadSmartDj(c.selectedMood),
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(28, 28),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: p.textSecondary,
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(28, 28),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 17,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.border),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.playlist_play_rounded,
                            size: 15,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'TIẾP THEO TRONG: KHÁM PHÁ BÀI MỚI (${items.length})',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: p.textSecondary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (items.isNotEmpty) ...[
                            InkWell(
                              onTap: () => showCreateAlbumFromQueueDialog(
                                context,
                                c,
                                items,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: p.accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: p.accent.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.playlist_add_rounded,
                                      size: 13,
                                      color: p.accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Lưu thành Album',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: p.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          InkWell(
                            onTap: c.cycleRepeatMode,
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                repeatLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: snap.repeatMode == 'off'
                                      ? p.textMuted
                                      : p.accent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (items.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: p.background.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            'Đã phát hết bài trong album này. Smart DJ sẽ phát tiếp bài gợi ý bên dưới.',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            color: p.background.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.border),
                          ),
                          child: ReorderableListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            buildDefaultDragHandles: false,
                            itemCount: items.length,
                            onReorderItem: (oldIndex, newIndex) {
                              if (newIndex == oldIndex) return;
                              c.reorderQueue(oldIndex, newIndex);
                            },
                            itemBuilder: (context, index) {
                              final track = items[index];
                              final active =
                                  index == snap.queueIndex &&
                                  track.id == snap.trackId;
                              return Material(
                                key: ValueKey('queue_item_${track.id}_$index'),
                                type: MaterialType.transparency,
                                child: ListTile(
                                  dense: true,
                                  onTap: () => c.playQueueIndex(index),
                                  leading: active
                                      ? Icon(
                                          Icons.graphic_eq_rounded,
                                          size: 17,
                                          color: p.accent,
                                        )
                                      : Text(
                                          '${index + 1}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: p.textMuted,
                                          ),
                                        ),
                                  title: Text(
                                    track.title,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: active ? p.accent : p.textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${track.artist} · ${sourceBadgeText(track.source, album: track.album)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textSecondary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ReorderableDragStartListener(
                                        index: index,
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Icon(
                                            Icons.drag_indicator_rounded,
                                            size: 16,
                                            color: p.textMuted,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Xóa khỏi hàng chờ',
                                        onPressed: () =>
                                            c.removeFromQueue(index),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 16,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: p.accent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'SMART DJ GỢI Ý BÀI TIẾP THEO',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                          if (suggestions.isNotEmpty)
                            OutlinedButton(
                              onPressed: () async {
                                for (final s in suggestions) {
                                  await c.enqueueTrack(s);
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.textPrimary,
                                side: BorderSide(color: p.border),
                                minimumSize: const Size(0, 28),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              child: const Text(
                                '+ Thêm tất cả',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (featured != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: SpyCoverImage(
                                        url: featured.coverArt,
                                        assetPath:
                                            refArtFor(featured.title) ??
                                            refArtFor(featured.artist),
                                        fallback: Container(
                                          color: p.surfaceElevated,
                                          alignment: Alignment.center,
                                          child: Icon(
                                            Icons.music_note_rounded,
                                            size: 20,
                                            color: p.accent,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: p.surface,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            border: Border.all(color: p.border),
                                          ),
                                          child: Text(
                                            'Smart DJ Selection',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              color: p.textSecondary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          featured.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          featured.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: p.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: () => c.playTrack(
                                        featured,
                                        queue: suggestions,
                                      ),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: p.isLight
                                            ? const Color(0xFF111827)
                                            : Colors.white,
                                        foregroundColor: p.isLight
                                            ? Colors.white
                                            : const Color(0xFF09090B),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Phát ngay',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => c.enqueueTrack(featured),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: p.textPrimary,
                                        side: BorderSide(color: p.border),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      child: const Text(
                                        '+ Thêm vào hàng đợi',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (restSuggestions.isNotEmpty) ...[
                        Text(
                          'GỢI Ý TƯƠNG TỰ CHO GU NHẠC CỦA BẠN:',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: p.textMuted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...restSuggestions
                            .take(10)
                            .map(
                              (track) => InkWell(
                                onTap: () =>
                                    c.playTrack(track, queue: suggestions),
                                borderRadius: BorderRadius.circular(10),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: SizedBox(
                                          width: 34,
                                          height: 34,
                                          child: SpyCoverImage(
                                            url: track.coverArt,
                                            assetPath:
                                                refArtFor(track.title) ??
                                                refArtFor(track.artist),
                                            fallback: Container(
                                              color: p.surfaceElevated,
                                              alignment: Alignment.center,
                                              child: Icon(
                                                Icons.music_note_rounded,
                                                size: 16,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              track.artist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        _fmtDuration(track.durationSecs),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.textMuted,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: () => c.enqueueTrack(track),
                                        customBorder: const CircleBorder(),
                                        child: Container(
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(color: p.border),
                                          ),
                                          alignment: Alignment.center,
                                          child: Icon(
                                            Icons.add_rounded,
                                            size: 14,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ],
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

class _CreateAlbumFromQueueDialog extends StatefulWidget {
  const _CreateAlbumFromQueueDialog({
    required this.controller,
    required this.tracks,
  });

  final FerrumController controller;
  final List<TrackItem> tracks;

  @override
  State<_CreateAlbumFromQueueDialog> createState() =>
      _CreateAlbumFromQueueDialogState();
}

class _CreateAlbumFromQueueDialogState
    extends State<_CreateAlbumFromQueueDialog> {
  final TextEditingController _nameCtrl = TextEditingController(
    text: 'Hàng đợi của tôi',
  );
  final TextEditingController _descCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() => _busy = true);
    final c = widget.controller;
    await c.createAlbum(name);
    final albumId = c.selectedAlbumId;
    if (albumId != null) {
      for (final track in widget.tracks) {
        await c.addTrackToAlbum(albumId, track);
      }
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'Đã tạo Album "$name" với ${widget.tracks.length} bài hát.',
          style: const TextStyle(fontSize: 12),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.playlist_add_rounded,
                      size: 16,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tạo Album từ hàng đợi',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '${widget.tracks.length} bài hát trong hàng đợi sẽ được lưu thành album mới.',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
              const SizedBox(height: 14),
              Text(
                'Tên Album *',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                decoration: const InputDecoration(
                  hintText: 'Nhập tên Album...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Mô tả (Tùy chọn)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _descCtrl,
                maxLines: 2,
                style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                decoration: const InputDecoration(
                  hintText: 'Danh sách phát từ hàng đợi Smart DJ...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textSecondary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Hủy'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    icon: const Icon(Icons.check_rounded, size: 15),
                    label: Text(_busy ? 'Đang lưu...' : 'Tạo Album'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
