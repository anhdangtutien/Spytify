import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

Future<void> showQueueModal(
  BuildContext context,
  FerrumController controller,
) async {
  await controller.loadQueue();
  await controller.loadSmartDjForCurrentTrack();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.56),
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
    builder: (_) =>
        _CreateAlbumFromQueueDialog(controller: controller, tracks: tracks),
  );
}

class _QueueDialog extends StatefulWidget {
  const _QueueDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_QueueDialog> createState() => _QueueDialogState();
}

class _QueueDialogState extends State<_QueueDialog> {
  bool _showYouTube = true;
  bool _showSoundCloud = true;
  bool _showAudius = true;
  bool _showSpytify = true;
  bool _showLocal = true;

  bool _isSourceEnabled(TrackSource source) {
    return switch (source) {
      TrackSource.youTube => _showYouTube,
      TrackSource.soundCloud => _showSoundCloud,
      TrackSource.audius => _showAudius,
      TrackSource.catalog => _showSpytify,
      TrackSource.local => _showLocal,
    };
  }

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
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final snap = c.snapshot;
        final items = c.queue;
        var ytCount = 0;
        var scCount = 0;
        var auCount = 0;
        var spytifyCount = 0;
        var localCount = 0;
        final filteredEntries = <({int origIndex, TrackItem track})>[];
        for (var i = 0; i < items.length; i++) {
          final t = items[i];
          switch (t.source) {
            case TrackSource.youTube:
              ytCount++;
            case TrackSource.soundCloud:
              scCount++;
            case TrackSource.audius:
              auCount++;
            case TrackSource.catalog:
              spytifyCount++;
            case TrackSource.local:
              localCount++;
          }
          if (_isSourceEnabled(t.source)) {
            filteredEntries.add((origIndex: i, track: t));
          }
        }
        final allSourcesEnabled =
            _showYouTube &&
            _showSoundCloud &&
            _showAudius &&
            _showSpytify &&
            _showLocal;
        final canClearQueue =
            items.isNotEmpty && !(snap.hasTrack && items.length <= 1);
        final suggestions = c.similarTracks.isNotEmpty
            ? c.similarTracks
            : c.smartDjTracks;
        final featured = suggestions.isNotEmpty ? suggestions.first : null;
        final restSuggestions = suggestions.length > 1
            ? suggestions.sublist(1)
            : <TrackItem>[];
        final repeatLabel = switch (snap.repeatMode) {
          'one' => tr('Lặp 1', 'Repeat one'),
          'off' => tr('Không lặp', 'No repeat'),
          _ => tr('Lặp tất cả', 'Repeat all'),
        };

        return Dialog(
          alignment: Alignment.centerRight,
          insetPadding: const EdgeInsets.only(left: 24, top: 8, bottom: 8),
          backgroundColor: p.dialogSurface,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(18),
            ),
            side: BorderSide(color: p.border),
          ),
          child: SizedBox(
            width: 468,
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
                          borderRadius: BorderRadius.circular(14),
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
                            Text(
                              tr('Hàng chờ', 'Queue'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: spyDisplayStyle(p, size: 24),
                            ),
                            Text(
                              tr(
                                'Smart DJ tự động nối tiếp · ${items.length} bài trong hàng đợi',
                                'Smart DJ continues automatically · ${items.length} songs in the queue',
                              ),
                              style: TextStyle(
                                fontSize: 13,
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
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: snap.shuffle ? p.accent : p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: tr(
                          'Làm mới gợi ý Smart DJ',
                          'Refresh Smart DJ picks',
                        ),
                        onPressed: () =>
                            c.loadSmartDjForCurrentTrack(force: true),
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                                  tr(
                                    'Tiếp theo (${items.length})',
                                    'Up next (${items.length})',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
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
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: snap.repeatMode == 'off'
                                          ? p.textMuted
                                          : p.accent,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton(
                                onPressed: canClearQueue
                                    ? c.clearUpcomingQueue
                                    : null,
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 26),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  side: BorderSide(color: p.borderStrong),
                                  shape: const StadiumBorder(),
                                ),
                                child: Text(
                                  tr('Xoá hết', 'Clear all'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: canClearQueue
                                        ? p.textPrimary
                                        : p.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _QueueSourceFilterChip(
                                palette: p,
                                iconName: 'youtube',
                                label: 'YouTube',
                                count: ytCount,
                                selected: _showYouTube,
                                onTap: () => setState(
                                  () => _showYouTube = !_showYouTube,
                                ),
                              ),
                              _QueueSourceFilterChip(
                                palette: p,
                                iconName: 'soundcloud',
                                label: 'SoundCloud',
                                count: scCount,
                                selected: _showSoundCloud,
                                onTap: () => setState(
                                  () => _showSoundCloud = !_showSoundCloud,
                                ),
                              ),
                              _QueueSourceFilterChip(
                                palette: p,
                                iconName: 'audius',
                                label: 'Audius',
                                count: auCount,
                                selected: _showAudius,
                                onTap: () =>
                                    setState(() => _showAudius = !_showAudius),
                              ),
                              _QueueSourceFilterChip(
                                palette: p,
                                iconName: 'spytify_mark',
                                label: 'Spytify',
                                count: spytifyCount,
                                selected: _showSpytify,
                                onTap: () => setState(
                                  () => _showSpytify = !_showSpytify,
                                ),
                              ),
                              if (localCount > 0)
                                _QueueSourceFilterChip(
                                  palette: p,
                                  iconName: 'hard-drive',
                                  label: 'Local',
                                  count: localCount,
                                  selected: _showLocal,
                                  onTap: () =>
                                      setState(() => _showLocal = !_showLocal),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: filteredEntries.isEmpty
                                  ? null
                                  : () => showCreateAlbumFromQueueDialog(
                                      context,
                                      c,
                                      filteredEntries
                                          .map((e) => e.track)
                                          .toList(),
                                    ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 30),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                backgroundColor: p.surfaceElevated.withValues(
                                  alpha: 0.45,
                                ),
                                side: BorderSide(color: p.borderStrong),
                                shape: const StadiumBorder(),
                              ),
                              icon: Icon(
                                Icons.create_new_folder_outlined,
                                size: 14,
                                color: filteredEntries.isEmpty
                                    ? p.textMuted
                                    : p.textPrimary,
                              ),
                              label: Text(
                                tr('Tạo album', 'Create album'),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: filteredEntries.isEmpty
                                      ? p.textMuted
                                      : p.textPrimary,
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
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            tr(
                              'Đã phát hết bài trong album này. Smart DJ sẽ phát tiếp bài gợi ý bên dưới.',
                              'You played every song in this album. Smart DJ continues with the picks below.',
                            ),
                            style: TextStyle(fontSize: 14, color: p.textMuted),
                          ),
                        )
                      else if (filteredEntries.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: p.background.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            tr(
                              'Không có bài hát nào thuộc nguồn đã chọn.',
                              'No songs from the chosen source.',
                            ),
                            style: TextStyle(fontSize: 14, color: p.textMuted),
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            color: p.background.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: p.border),
                          ),
                          child: ReorderableListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            buildDefaultDragHandles: false,
                            itemCount: filteredEntries.length,
                            onReorderItem: (oldIndex, newIndex) {
                              if (newIndex == oldIndex) return;
                              if (allSourcesEnabled) {
                                c.reorderQueue(oldIndex, newIndex);
                                return;
                              }
                              final safeNew = newIndex > oldIndex
                                  ? newIndex - 1
                                  : newIndex;
                              final origOld =
                                  filteredEntries[oldIndex].origIndex;
                              final origNew =
                                  filteredEntries[safeNew].origIndex;
                              if (origOld != origNew) {
                                c.reorderQueue(origOld, origNew);
                              }
                            },
                            itemBuilder: (context, index) {
                              final entry = filteredEntries[index];
                              final track = entry.track;
                              final origIndex = entry.origIndex;
                              final active =
                                  origIndex == snap.queueIndex &&
                                  track.id == snap.trackId;
                              return Material(
                                key: ValueKey(
                                  'queue_item_${track.id}_$origIndex',
                                ),
                                type: MaterialType.transparency,
                                child: ListTile(
                                  dense: true,
                                  onTap: () => c.playQueueIndex(origIndex),
                                  leading: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 18,
                                        child: Center(
                                          child: active
                                              ? Icon(
                                                  Icons.graphic_eq_rounded,
                                                  size: 16,
                                                  color: p.accent,
                                                )
                                              : Text(
                                                  '${origIndex + 1}',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    color: p.textMuted,
                                                  ),
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      buildTrackArtwork(
                                        url: track.coverArt,
                                        palette: p,
                                        size: 36,
                                        radius: 7,
                                        active: active,
                                      ),
                                    ],
                                  ),
                                  title: Text(
                                    track.title,
                                    style: TextStyle(
                                      fontSize: 14,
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
                                      fontSize: 13,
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
                                        tooltip: tr(
                                          'Xóa khỏi hàng chờ',
                                          'Remove from queue',
                                        ),
                                        onPressed: () =>
                                            c.removeFromQueue(origIndex),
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
                              tr('Smart DJ gợi ý', 'Smart DJ picks'),
                              style: TextStyle(
                                fontSize: 13,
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
                              child: Text(
                                tr('+ Thêm tất cả', '+ Add all'),
                                style: TextStyle(fontSize: 13),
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
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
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
                                              fontSize: 13,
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
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          featured.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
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
                                        backgroundColor: p.textPrimary,
                                        foregroundColor: p.canvas,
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
                                      label: Text(
                                        tr('Phát ngay', 'Play now'),
                                        style: TextStyle(
                                          fontSize: 14,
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
                                      child: Text(
                                        tr(
                                          '+ Thêm vào hàng đợi',
                                          '+ Add to queue',
                                        ),
                                        style: TextStyle(fontSize: 14),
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
                          tr('Hợp gu của bạn', 'Your taste'),
                          style: TextStyle(
                            fontSize: 13,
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
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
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
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              track.artist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      (track.source == TrackSource.youTube &&
                                              track.durationSecs == BigInt.zero)
                                          ? Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFDC2626),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: const Text(
                                                'LIVE',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.4,
                                                  color: Colors.white,
                                                  height: 1.0,
                                                ),
                                              ),
                                            )
                                          : Text(
                                              _fmtDuration(track.durationSecs),
                                              style: TextStyle(
                                                fontSize: 13,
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
    text: tr('Hàng đợi của tôi', 'My queue'),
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
      final desc = _descCtrl.text.trim();
      if (desc.isNotEmpty) {
        await c.updateAlbumDetails(albumId, name: name, description: desc);
      }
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
          tr(
            'Đã tạo Album "$name" với ${widget.tracks.length} bài hát.',
            'Created album "$name" with ${widget.tracks.length} songs.',
          ),
          style: const TextStyle(fontSize: 14),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final inputFill = p.surfaceElevated;

    InputDecoration fieldDecoration(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 14, color: p.textMuted),
      filled: true,
      fillColor: inputFill,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: p.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: p.accent, width: 1.4),
      ),
    );

    return Dialog(
      child: SizedBox(
        width: 440,
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        p.accent.withValues(alpha: 0.14),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: p.accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.35),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.playlist_add_rounded,
                          size: 18,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(
                                'Tạo Album từ hàng đợi',
                                'Create album from queue',
                              ),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                tr(
                                  '${widget.tracks.length} bài hát sẽ được lưu',
                                  '${widget.tracks.length} songs will be saved',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: IconButton.styleFrom(
                          minimumSize: const Size(30, 30),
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
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        tr('Tên Album *', 'Album name *'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _nameCtrl,
                        style: TextStyle(fontSize: 14, color: p.textPrimary),
                        decoration: fieldDecoration(
                          tr('Nhập tên Album...', 'Enter album name...'),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        tr('Mô tả (Tùy chọn)', 'Description (optional)'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _descCtrl,
                        maxLines: 3,
                        minLines: 2,
                        style: TextStyle(fontSize: 14, color: p.textPrimary),
                        decoration: fieldDecoration(
                          tr(
                            'Danh sách phát từ hàng đợi Smart DJ...',
                            'Playlist from the Smart DJ queue...',
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => Navigator.of(context).pop(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.textSecondary,
                              side: BorderSide(color: p.border),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 11,
                              ),
                            ),
                            child: Text(
                              tr('Hủy', 'Cancel'),
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.icon(
                            onPressed: _busy ? null : _save,
                            style: FilledButton.styleFrom(
                              backgroundColor: p.accent,
                              foregroundColor: p.onAccent,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 11,
                              ),
                            ),
                            icon: _busy
                                ? SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: p.onAccent,
                                    ),
                                  )
                                : const Icon(Icons.check_rounded, size: 16),
                            label: Text(
                              _busy
                                  ? tr('Đang lưu...', 'Saving...')
                                  : tr('Tạo Album', 'Create album'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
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

class _QueueSourceFilterChip extends StatelessWidget {
  const _QueueSourceFilterChip({
    required this.palette,
    required this.iconName,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final String iconName;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final fg = selected ? p.textPrimary : p.textMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
        decoration: BoxDecoration(
          color: selected
              ? p.surfaceElevated.withValues(alpha: 0.55)
              : p.background.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? p.borderStrong : p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: selected
                    ? (p.isLight ? p.textPrimary : Colors.white)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: selected
                      ? (p.isLight ? p.textPrimary : Colors.white)
                      : p.borderStrong,
                ),
              ),
              alignment: Alignment.center,
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 11,
                      color: p.surfaceElevated,
                    )
                  : null,
            ),
            const SizedBox(width: 6),
            SpyIcon(iconName, size: 13, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: fg,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '($count)',
              style: TextStyle(
                fontSize: 13,
                color: selected ? p.textSecondary : p.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
