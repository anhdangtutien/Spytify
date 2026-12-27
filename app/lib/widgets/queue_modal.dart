import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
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
    barrierColor: Colors.black.withValues(alpha: 0.58),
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
  /// null = Tất cả nguồn
  TrackSource? _selectedSource;

  String _sourceLabel(TrackSource source) => switch (source) {
    TrackSource.youTube => 'YouTube',
    TrackSource.soundCloud => 'SoundCloud',
    TrackSource.audius => 'Audius',
    TrackSource.catalog => 'Spytify',
    TrackSource.local => tr('Trên máy', 'Local'),
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final snap = c.snapshot;
        final items = c.queue;
        final screen = MediaQuery.sizeOf(context);
        final isMobile = screen.width < 600;
        final isWideDesktop = screen.width >= 760;

        final activeIdx =
            snap.hasTrack &&
                snap.queueIndex >= 0 &&
                snap.queueIndex < items.length
            ? snap.queueIndex
            : -1;
        final nowTrack = activeIdx >= 0 ? items[activeIdx] : null;

        // Các bài tiếp theo (sau bài đang phát, hoặc toàn bộ nếu chưa phát)
        final upcomingStart = activeIdx >= 0 ? activeIdx + 1 : 0;
        var ytCount = 0;
        var scCount = 0;
        var auCount = 0;
        var spytifyCount = 0;
        var localCount = 0;
        final upcomingAll = <({int origIndex, TrackItem track})>[];
        final filteredUpcoming = <({int origIndex, TrackItem track})>[];

        for (var i = upcomingStart; i < items.length; i++) {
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
          final entry = (origIndex: i, track: t);
          upcomingAll.add(entry);
          if (_selectedSource == null || t.source == _selectedSource) {
            filteredUpcoming.add(entry);
          }
        }

        final canClearQueue = upcomingAll.isNotEmpty;
        final repeatLabel = switch (snap.repeatMode) {
          'one' => tr('Lặp 1 bài', 'Repeat one'),
          'off' => tr('Không lặp', 'No repeat'),
          _ => tr('Lặp tất cả', 'Repeat all'),
        };
        final repeatActive = snap.repeatMode != 'off';

        final filterTabs = <(TrackSource?, String, int)>[
          (null, tr('Tất cả', 'All'), upcomingAll.length),
          (TrackSource.youTube, 'YouTube', ytCount),
          (TrackSource.soundCloud, 'SoundCloud', scCount),
          (TrackSource.audius, 'Audius', auCount),
          (TrackSource.catalog, 'Spytify', spytifyCount),
          if (localCount > 0)
            (TrackSource.local, tr('Trên máy', 'Local'), localCount),
        ];

        final nextEntry = upcomingAll.isNotEmpty ? upcomingAll.first : null;
        final modalWidth = isMobile
            ? double.infinity
            : isWideDesktop
            ? (screen.width * 0.80).clamp(720.0, 820.0)
            : 476.0;
        final modalHeight = isMobile
            ? (screen.height * 0.85).clamp(420.0, 720.0)
            : isWideDesktop
            ? (screen.height * 0.80).clamp(520.0, 640.0)
            : (screen.height * 0.82).clamp(480.0, 660.0);

        final queueListColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isMobile)
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 2),
                  decoration: BoxDecoration(
                    color: p.borderStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            // Header (Be Vietnam Pro, clean plain-glyph controls)
            Padding(
              padding: EdgeInsets.fromLTRB(
                22,
                isMobile ? 10 : 20,
                14,
                14,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Hàng chờ', 'Queue'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr(
                            'Smart DJ · ${items.length} bài hát',
                            'Smart DJ · ${items.length} songs',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 1 nút chuyển vòng 3 chế độ: Tuần tự -> Fresh -> Mix
                  _PlainQueueAction(
                    palette: p,
                    label: switch (c.queuePlayMode) {
                      'mix' => 'Mix',
                      'fresh' => 'Fresh',
                      _ => tr('Tuần tự', 'Order'),
                    },
                    active: c.queuePlayMode != 'normal',
                    busy: c.queueMixBusy,
                    tooltip: switch (c.queuePlayMode) {
                      'mix' => tr(
                        'Mix: xen kẽ danh sách hiện tại và bài đề xuất Spytify (bấm để về Tuần tự)',
                        'Mix: interleaving your queue with Spytify picks (tap for In order)',
                      ),
                      'fresh' => tr(
                        'Fresh: trộn bài mới (bấm để chuyển sang Mix)',
                        'Fresh: shuffled playback (tap for Mix)',
                      ),
                      _ => tr(
                        'Tuần tự: phát theo danh sách hiện tại (bấm để chuyển sang Fresh)',
                        'In order: playing as listed (tap for Fresh)',
                      ),
                    },
                    onTap: c.cycleQueuePlayMode,
                  ),
                  IconButton(
                    tooltip: tr(
                      'Làm mới gợi ý Smart DJ',
                      'Refresh Smart DJ picks',
                    ),
                    onPressed: () => c.loadSmartDjForCurrentTrack(force: true),
                    color: p.textSecondary,
                    iconSize: 19,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                  IconButton(
                    tooltip: tr('Đóng', 'Close'),
                    onPressed: () => Navigator.of(context).pop(),
                    color: p.textSecondary,
                    iconSize: 20,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),

            // Now Playing Card (only in 1-column mode; wide desktop shows left panel)
            if (!isWideDesktop && nowTrack != null)
              Container(
                margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: p.surfaceElevated,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    buildTrackArtwork(
                      url: nowTrack.coverArt,
                      palette: p,
                      size: 48,
                      radius: 12,
                      active: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.graphic_eq_rounded,
                                size: 14,
                                color: p.accent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                tr(
                                  'Đang phát · ${_sourceLabel(nowTrack.source)}',
                                  'Now playing · ${_sourceLabel(nowTrack.source)}',
                                ),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            nowTrack.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            nowTrack.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

            // 1-row underline source filter tabs
            Container(
              height: 36,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  children: [
                    for (var idx = 0; idx < filterTabs.length; idx++) ...[
                      if (idx > 0) const SizedBox(width: 18),
                      Builder(
                        builder: (_) {
                          final (src, label, count) = filterTabs[idx];
                          final selected = _selectedSource == src;
                          return InkWell(
                            onTap: () => setState(() => _selectedSource = src),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: selected
                                        ? p.accent
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: selected
                                          ? p.textPrimary
                                          : p.textMuted,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$count',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Section label + Clear all
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 14, 4),
              child: Row(
                children: [
                  Text(
                    tr(
                      'TIẾP THEO · ${filteredUpcoming.length}',
                      'UP NEXT · ${filteredUpcoming.length}',
                    ),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: p.textMuted,
                    ),
                  ),
                  const Spacer(),
                  if (canClearQueue)
                    TextButton(
                      onPressed: c.clearUpcomingQueue,
                      style: TextButton.styleFrom(
                        foregroundColor: p.danger,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        tr('Xoá hết', 'Clear all'),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Upcoming Track List (Home TIẾP THEO style)
            Expanded(
              child: filteredUpcoming.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _selectedSource != null
                              ? tr(
                                  'Không có bài nào từ nguồn ${_sourceLabel(_selectedSource!)}.',
                                  'No songs from ${_sourceLabel(_selectedSource!)}.',
                                )
                              : tr(
                                  'Chưa có bài tiếp theo. Bật Mix để chèn đề xuất Spytify.',
                                  'No upcoming songs. Enable Mix for Spytify picks.',
                                ),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13.5, color: p.textMuted),
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                      buildDefaultDragHandles: false,
                      itemCount: filteredUpcoming.length,
                      onReorderItem: (oldIndex, newIndex) {
                        if (_selectedSource != null || oldIndex == newIndex) {
                          return;
                        }
                        final fromOrig = filteredUpcoming[oldIndex].origIndex;
                        final toOrig = filteredUpcoming[newIndex].origIndex;
                        c.reorderQueue(fromOrig, toOrig);
                      },
                      itemBuilder: (context, idx) {
                        final entry = filteredUpcoming[idx];
                        final track = entry.track;
                        final isMixed = c.isMixedQueueTrack(track);
                        return _QueueTrackRow(
                          key: ValueKey('q-${entry.origIndex}-${track.id}'),
                          palette: p,
                          track: track,
                          sourceLabel: _sourceLabel(track.source),
                          isMixed: isMixed,
                          dragIndex: _selectedSource == null ? idx : null,
                          onTap: () => c.playQueueIndex(entry.origIndex),
                          onRemove: () => c.removeFromQueue(entry.origIndex),
                        );
                      },
                    ),
            ),

            // Footer (Save as album + Repeat mode)
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                isMobile ? 16 + MediaQuery.paddingOf(context).bottom : 14,
              ),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  Flexible(
                    child: TextButton.icon(
                      onPressed: items.isEmpty
                          ? null
                          : () => showCreateAlbumFromQueueDialog(
                              context,
                              c,
                              items,
                            ),
                      style: TextButton.styleFrom(
                        foregroundColor: p.textSecondary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(
                        tr('Lưu thành album', 'Save as album'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: TextButton.icon(
                      onPressed: c.cycleRepeatMode,
                      style: TextButton.styleFrom(
                        foregroundColor: repeatActive
                            ? p.accent
                            : p.textSecondary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                      icon: Icon(
                        snap.repeatMode == 'one'
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        size: 18,
                      ),
                      label: Text(
                        repeatLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final heroTrack = nextEntry?.track ?? nowTrack;
        final heroIsNext = nextEntry != null;

        final modalBody = SizedBox(
          width: modalWidth,
          height: modalHeight,
          child: isWideDesktop
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left column: Next Up cover art & metadata
                    Container(
                      width: 286,
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                      decoration: BoxDecoration(
                        color: p.isLiquidGlass
                            ? p.textPrimary.withValues(alpha: 0.03)
                            : p.surfaceElevated.withValues(alpha: 0.42),
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(28),
                        ),
                        border: Border(right: BorderSide(color: p.border)),
                      ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              heroIsNext
                                  ? tr('BÀI TIẾP THEO', 'UP NEXT')
                                  : tr('ĐANG PHÁT', 'NOW PLAYING'),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (heroTrack != null) ...[
                              Center(
                                child: buildTrackArtwork(
                                  url: heroTrack.coverArt,
                                  palette: p,
                                  size: 236,
                                  radius: 20,
                                  active: true,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                heroTrack.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                heroTrack.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                heroTrack.album.trim().isNotEmpty
                                    ? '${heroTrack.album} · ${_sourceLabel(heroTrack.source)}'
                                    : _sourceLabel(heroTrack.source),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                ),
                              ),
                              if (heroIsNext) ...[
                                const SizedBox(height: 12),
                                TextButton.icon(
                                  onPressed: () =>
                                      c.playQueueIndex(nextEntry.origIndex),
                                  style: TextButton.styleFrom(
                                    foregroundColor: p.accent,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    tr('Phát ngay', 'Play now'),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ] else
                              Expanded(
                                child: Center(
                                  child: Text(
                                    tr('Chưa có bài hát', 'No track queued'),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                            const Spacer(),
                            if (heroIsNext && nowTrack != null) ...[
                              Divider(height: 20, color: p.border),
                              Row(
                                children: [
                                  buildTrackArtwork(
                                    url: nowTrack.coverArt,
                                    palette: p,
                                    size: 38,
                                    radius: 9,
                                    active: true,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tr('Đang phát', 'Now playing'),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: p.accent,
                                          ),
                                        ),
                                        Text(
                                          nowTrack.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      // Right column: Queue list
                      Expanded(child: queueListColumn),
                    ],
                  )
                : queueListColumn,
        );

        if (p.isLiquidGlass) {
          return Dialog(
            alignment: isMobile ? Alignment.bottomCenter : Alignment.center,
            insetPadding: isMobile
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            backgroundColor: Colors.transparent,
            child: SpyGlass(
              palette: p,
              blurEnabled: !c.profile.lowPowerEffects,
              radius: isMobile ? 30 : 28,
              rim: 6,
              child: Material(type: MaterialType.transparency, child: modalBody),
            ),
          );
        }

        return Dialog(
          alignment: isMobile ? Alignment.bottomCenter : Alignment.center,
          insetPadding: isMobile
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          backgroundColor: p.dialogSurface,
          shape: RoundedRectangleBorder(
            borderRadius: isMobile
                ? const BorderRadius.vertical(top: Radius.circular(30))
                : BorderRadius.circular(28),
            side: BorderSide(color: p.border),
          ),
          child: modalBody,
        );
      },
    );
  }
}

class _PlainQueueAction extends StatelessWidget {
  const _PlainQueueAction({
    required this.palette,
    required this.label,
    required this.active,
    required this.tooltip,
    required this.onTap,
    this.busy = false,
  });

  final SpyPalette palette;
  final String label;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) ...[
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: p.accent,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: active ? p.accent : p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueTrackRow extends StatefulWidget {
  const _QueueTrackRow({
    super.key,
    required this.palette,
    required this.track,
    required this.sourceLabel,
    required this.isMixed,
    required this.dragIndex,
    required this.onTap,
    required this.onRemove,
  });

  final SpyPalette palette;
  final TrackItem track;
  final String sourceLabel;
  final bool isMixed;
  final int? dragIndex;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  State<_QueueTrackRow> createState() => _QueueTrackRowState();
}

class _QueueTrackRowState extends State<_QueueTrackRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final t = widget.track;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              buildTrackArtwork(
                url: t.coverArt,
                palette: p,
                size: 44,
                radius: 11,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (widget.isMixed) ...[
                          Text(
                            'Mix · ',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            '${t.artist} · ${widget.sourceLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 120),
                opacity: _hovered ? 1.0 : 0.45,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.dragIndex != null)
                      ReorderableDragStartListener(
                        index: widget.dragIndex!,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: tr('Bỏ khỏi hàng chờ', 'Remove from queue'),
                      onPressed: widget.onRemove,
                      color: p.textSecondary,
                      iconSize: 17,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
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
