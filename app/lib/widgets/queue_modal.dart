import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/row_drag.dart';
import 'package:spytify_ferrum/widgets/side_panel.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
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
    barrierColor: SpySidePanel.barrier(context),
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

/// Lưới lựa chọn đều cột, hiện đủ mọi mục nên không phải vuốt ngang để tìm.
class _Choices extends StatelessWidget {
  const _Choices({
    required this.palette,
    required this.columns,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final SpyPalette palette;
  final int columns;
  final List<(String, String)> options;
  final String value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    const gap = 6.0;
    return Column(
      children: [
        for (var at = 0; at < options.length; at += columns) ...[
          if (at > 0) const SizedBox(height: gap),
          Row(
            children: [
              for (final (i, (id, label))
                  in options.skip(at).take(columns).indexed) ...[
                if (i > 0) const SizedBox(width: gap),
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: id == value,
                    child: Material(
                      color: id == value ? p.textPrimary : SpySidePanel.fill(p),
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: onChanged == null ? null : () => onChanged!(id),
                        child: SizedBox(
                          height: 44,
                          child: Center(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: id == value ? p.canvas : p.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _QueueDialog extends StatefulWidget {
  const _QueueDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_QueueDialog> createState() => _QueueDialogState();
}

typedef _QueueEntry = ({int index, TrackItem track});

String _sourceLabel(TrackSource source) => switch (source) {
  TrackSource.youTube => 'YouTube',
  TrackSource.soundCloud => 'SoundCloud',
  TrackSource.audius => 'Audius',
  TrackSource.catalog => 'Spytify',
  TrackSource.local => tr('Trên máy', 'Local'),
};

String _clock(BigInt seconds) {
  final s = seconds.toInt();
  return s <= 0 ? '' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

class _QueueDialogState extends State<_QueueDialog> {
  /// null = tất cả nguồn
  TrackSource? _source;
  bool _addingAll = false;

  /// Đang tìm bài của dòng nhạc vừa chọn.
  bool _findingGenre = false;
  int _genreSeq = 0;

  /// Đang dùng chuột: thay vuốt để xóa bằng nút xóa. Nhích ngang 1 điểm ảnh đã
  /// thành vuốt nên cú kéo đổi thứ tự bị cướp mất.
  bool _mouse = false;

  Future<void> _addAll(List<TrackItem> tracks) async {
    setState(() => _addingAll = true);
    for (final track in tracks) {
      await widget.controller.enqueueTrack(track);
    }
    if (mounted) setState(() => _addingAll = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final snap = c.snapshot;
    final items = c.queue;
    final phone = SpySidePanel.isPhone(context);
    final at =
        snap.hasTrack && snap.queueIndex >= 0 && snap.queueIndex < items.length
        ? snap.queueIndex
        : -1;
    final now = at >= 0 ? items[at] : null;
    final upcoming = <_QueueEntry>[
      for (var i = at + 1; i < items.length; i++) (index: i, track: items[i]),
    ];
    final counts = <TrackSource, int>{};
    for (final e in upcoming) {
      counts[e.track.source] = (counts[e.track.source] ?? 0) + 1;
    }
    // Hết bài của nguồn đang lọc thì trở về xem tất cả.
    final source = counts.containsKey(_source) ? _source : null;
    final shown = source == null
        ? upcoming
        : [
            for (final e in upcoming)
              if (e.track.source == source) e,
          ];
    final minutes =
        upcoming.fold<int>(0, (n, e) => n + e.track.durationSecs.toInt()) ~/ 60;
    final queued = {for (final t in items) t.id};
    final picks = [
      for (final t
          in c.similarTracks.isNotEmpty ? c.similarTracks : c.smartDjTracks)
        if (!queued.contains(t.id) &&
            matchesSmartDjLanguage(t, c.smartDjLanguage))
          t,
    ];
    final side = phone ? 14.0 : 16.0;
    final swipe = phone && !_mouse;

    return SpySidePanel(
      controller: c,
      child: MouseRegion(
        opaque: false,
        onEnter: (_) => setState(() => _mouse = true),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side + 2, 12, side - 4, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Hàng chờ', 'Queue'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: spyDisplayStyle(p, size: 30),
                    ),
                  ),
                  SpySmallPill(
                    label: tr('Lưu album', 'Save album'),
                    icon: Icons.add_rounded,
                    height: 44,
                    background: SpySidePanel.fill(p),
                    foreground: p.textPrimary,
                    onTap: items.isEmpty
                        ? null
                        : () =>
                              showCreateAlbumFromQueueDialog(context, c, items),
                  ),
                  const SizedBox(width: 8),
                  SpyRoundButton(
                    tooltip: tr('Đóng', 'Close'),
                    icon: Icons.close_rounded,
                    background: SpySidePanel.fill(p),
                    foreground: p.textPrimary,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  if (now != null)
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: side - 4),
                      sliver: SliverToBoxAdapter(
                        child: _NowPlayingCard(controller: c, track: now),
                      ),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side + 2, 12, side - 4, 6),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          Text(
                            tr('Bạn chọn', 'Your picks'),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr(
                                '${upcoming.length} bài, $minutes phút',
                                '${upcoming.length} songs, $minutes min',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                          if (upcoming.isNotEmpty)
                            SpySmallPill(
                              label: tr('Xóa hết', 'Clear all'),
                              background: SpySidePanel.fill(p),
                              foreground: p.textPrimary,
                              onTap: c.clearUpcomingQueue,
                            ),
                        ],
                      ),
                    ),
                  ),
                  // Chỉ một nguồn thì không cần lọc.
                  if (counts.length > 1)
                    SliverToBoxAdapter(
                      child: _filters(p, counts, source, side),
                    ),
                  if (shown.isEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side + 2, 8, side + 2, 18),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          tr(
                            'Chưa có bài nào. Bấm dấu cộng ở phần Smart DJ để thêm.',
                            'Nothing here yet. Tap plus under Smart DJ to add songs.',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.45,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side - 6, 4, side - 6, 12),
                      sliver: SliverReorderableList(
                        itemCount: shown.length,
                        onReorderItem: (from, to) {
                          if (source != null || from == to) return;
                          c.reorderQueue(shown[from].index, shown[to].index);
                        },
                        proxyDecorator: (_, index, _) => _LiftedRow(
                          palette: p,
                          child: _QueueTrackRow(
                            palette: p,
                            track: shown[index].track,
                            phone: swipe,
                            lifted: true,
                            dragIndex: index,
                          ),
                        ),
                        itemBuilder: (context, i) => _queueRow(
                          shown[i],
                          dragIndex: source == null ? i : null,
                          phone: swipe,
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side - 6, 0, side - 6, 8),
                    sliver: SliverToBoxAdapter(child: _smartDj(p, picks)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _queueRow(
    _QueueEntry entry, {
    required int? dragIndex,
    required bool phone,
  }) {
    final c = widget.controller;
    final p = c.palette;
    final key = ValueKey('q-${entry.index}-${entry.track.id}');
    Future<void> remove() => c.removeFromQueue(entry.index);
    final track = _QueueTrackRow(
      palette: p,
      track: entry.track,
      phone: phone,
      mixed: c.isMixedQueueTrack(entry.track),
      dragIndex: dragIndex,
      onTap: () => c.playQueueIndex(entry.index),
      onRemove: remove,
    );
    // Ngoài tay nắm, kéo ở bất kỳ chỗ nào trên dòng cũng được.
    final row = SpyRowDragListener(
      key: phone ? null : key,
      index: dragIndex ?? 0,
      enabled: dragIndex != null,
      child: track,
    );
    if (!phone) return row;
    return Dismissible(
      key: key,
      direction: DismissDirection.endToStart,
      // Bài tự rời danh sách khi hàng chờ đổi, không để Dismissible giữ chỗ.
      confirmDismiss: (_) async {
        await remove();
        return false;
      },
      background: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.accent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.delete_rounded, size: 20, color: p.onAccent),
                  const SizedBox(width: 6),
                  Text(
                    tr('Xóa', 'Delete'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.onAccent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      child: Semantics(
        customSemanticsActions: {
          CustomSemanticsAction(
            label: tr('Bỏ khỏi hàng chờ', 'Remove from queue'),
          ): remove,
        },
        child: row,
      ),
    );
  }

  Widget _filters(
    SpyPalette p,
    Map<TrackSource, int> counts,
    TrackSource? selected,
    double side,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(horizontal: side - 4),
    child: Row(
      children: [
        for (final value in <TrackSource?>[
          null,
          for (final s in TrackSource.values)
            if (counts.containsKey(s)) s,
        ]) ...[
          if (value != null) const SizedBox(width: 6),
          SpySmallPill(
            label: value == null
                ? tr('Tất cả', 'All')
                : '${_sourceLabel(value)} ${counts[value]}',
            selected: value == selected,
            background: value == selected
                ? p.textPrimary
                : SpySidePanel.fill(p),
            foreground: value == selected ? p.canvas : p.textPrimary,
            onTap: () => setState(() => _source = value),
          ),
        ],
      ],
    ),
  );

  Future<void> _pickGenre(String code) async {
    if (code == widget.controller.smartDjLanguage) return;
    final seq = ++_genreSeq;
    setState(() => _findingGenre = true);
    await widget.controller.setSmartDjLanguage(code);
    if (mounted && seq == _genreSeq) setState(() => _findingGenre = false);
  }

  /// Bài app gợi ý để nối tiếp. Bấm dấu cộng thì bài lên phần Bạn chọn.
  Widget _smartDj(SpyPalette p, List<TrackItem> picks) {
    final c = widget.controller;
    final mode = c.queuePlayMode;
    final genre = c.smartDjLanguage;
    final genreName = smartDjLanguageLabel(genre, vi: c.locale != 'en');
    final busy = c.queueMixBusy || _findingGenre;
    final note = _findingGenre
        ? genre == 'auto'
              ? tr('Đang tìm bài hợp gu bạn', 'Finding songs you may like')
              : tr('Đang tìm nhạc $genreName', 'Finding $genreName songs')
        : switch (mode) {
            'fresh' => tr(
              'Trộn bài và thêm bài mới cùng gu',
              'Shuffled, with new songs you may like',
            ),
            'mix' => tr(
              'Xen bài gợi ý vào giữa hàng chờ',
              'Suggestions blended into your queue',
            ),
            _ => tr('Phát đúng thứ tự hàng chờ', 'Plays your queue in order'),
          };
    final label = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: p.textSecondary,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: SpySidePanel.fill(p),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 10, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Smart DJ', style: spyDisplayStyle(p, size: 24)),
                        const SizedBox(height: 2),
                        Text(
                          note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (busy)
                    SizedBox.square(
                      dimension: 44,
                      child: Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.accent,
                          ),
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: tr(
                        'Làm mới gợi ý Smart DJ',
                        'Refresh Smart DJ picks',
                      ),
                      onPressed: () =>
                          c.loadSmartDjForCurrentTrack(force: true),
                      color: p.textPrimary,
                      iconSize: 20,
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
              child: _Choices(
                palette: p,
                columns: 3,
                options: [
                  ('normal', tr('Tuần tự', 'In order')),
                  ('fresh', tr('Bài mới', 'Fresh')),
                  ('mix', tr('Xen kẽ', 'Blend')),
                ],
                value: mode,
                onChanged: c.queueMixBusy ? null : c.setQueuePlayMode,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
              child: Text(tr('Dòng nhạc', 'Music style'), style: label),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _Choices(
                palette: p,
                columns: 3,
                options: [
                  for (final code in kSmartDjLanguages)
                    (code, smartDjLanguageLabel(code, vi: c.locale != 'en')),
                ],
                value: genre,
                onChanged: _pickGenre,
              ),
            ),
            if (picks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 14, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(
                          '${picks.length} bài gợi ý',
                          '${picks.length} suggestions',
                        ),
                        style: label,
                      ),
                    ),
                    SpySmallPill(
                      label: tr('Thêm hết', 'Add all'),
                      icon: Icons.add_rounded,
                      background: SpySidePanel.fill(p),
                      foreground: p.textPrimary,
                      onTap: _addingAll ? null : () => _addAll(picks),
                    ),
                  ],
                ),
              ),
            if (picks.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                child: Text(
                  _findingGenre
                      ? tr('Chờ một chút nhé.', 'One moment.')
                      : genre == 'auto'
                      ? tr('Chưa có gợi ý mới.', 'No new suggestions yet.')
                      : tr(
                          'Chưa tìm được bài $genreName nào. Bấm làm mới hoặc chọn dòng nhạc khác.',
                          'No $genreName songs found yet. Refresh or pick another style.',
                        ),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.45,
                    color: p.textSecondary,
                  ),
                ),
              )
            else
              for (final track in picks)
                _QueueTrackRow(
                  key: ValueKey('dj-${track.id}'),
                  palette: p,
                  track: track,
                  phone: true,
                  onAdd: () => c.enqueueTrack(track),
                ),
          ],
        ),
      ),
    );
  }
}

/// Bài đang phát: ảnh bìa trải rộng, tên lớn, thanh chạy và nút lặp.
class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({required this.controller, required this.track});

  final FerrumController controller;
  final TrackItem track;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final repeats = snap.repeatMode != 'off';
    final total = snap.durationSec.toInt();
    final progress = total <= 0
        ? 0.0
        : (snap.positionSec / total).clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: 148,
        child: Stack(
          fit: StackFit.expand,
          children: [
            SpyArt(
              palette: p,
              url: track.coverArt,
              label: track.title,
              radius: 0,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xE6000000), Color(0x59000000)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Đang phát', 'Now playing'),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Flexible(
                                child: Text(
                                  track.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: spyDisplayStyle(
                                    p,
                                    size: 26,
                                  ).copyWith(color: Colors.white, height: 1.1),
                                ),
                              ),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SpyRoundButton(
                          tooltip: switch (snap.repeatMode) {
                            'one' => tr('Lặp 1 bài', 'Repeat one'),
                            'off' => tr('Không lặp', 'No repeat'),
                            _ => tr('Lặp tất cả', 'Repeat all'),
                          },
                          icon: snap.repeatMode == 'one'
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          background: repeats
                              ? Colors.white
                              : Colors.black.withValues(alpha: 0.5),
                          foreground: repeats ? Colors.black : Colors.white,
                          onTap: c.cycleRepeatMode,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      color: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.32),
                    ),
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

/// Bài đang được kéo: nổi lên, hơi nghiêng, có vạch chỗ sẽ thả.
class _LiftedRow extends StatelessWidget {
  const _LiftedRow({required this.palette, required this.child});

  final SpyPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Transform.rotate(
          angle: -0.012,
          child: Material(
            color: p.textPrimary,
            elevation: 10,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
        ),
        Positioned(
          left: 6,
          right: 6,
          top: -2,
          child: Container(
            height: 3,
            decoration: BoxDecoration(
              color: p.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ],
    );
  }
}

class _QueueTrackRow extends StatelessWidget {
  const _QueueTrackRow({
    super.key,
    required this.palette,
    required this.track,
    required this.phone,
    this.mixed = false,
    this.lifted = false,
    this.dragIndex,
    this.onTap,
    this.onRemove,
    this.onAdd,
  });

  final SpyPalette palette;
  final TrackItem track;

  /// Điện thoại vuốt để xóa nên không có nút xóa.
  final bool phone;

  /// Bài do Smart DJ chèn vào.
  final bool mixed;
  final bool lifted;
  final int? dragIndex;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final strong = lifted ? p.canvas : p.textPrimary;
    final soft = lifted ? p.canvas.withValues(alpha: 0.72) : p.textSecondary;
    final clock = _clock(track.durationSecs);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
        child: Row(
          children: [
            buildTrackArtwork(
              url: track.coverArt,
              palette: p,
              size: 44,
              radius: 12,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: strong,
                    ),
                  ),
                  Text(
                    [
                      if (mixed) tr('Gợi ý', 'Suggested'),
                      track.artist,
                      if (onAdd == null) _sourceLabel(track.source),
                    ].join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: soft),
                  ),
                ],
              ),
            ),
            if (clock.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(clock, style: TextStyle(fontSize: 14, color: soft)),
            ],
            if (onAdd != null)
              Padding(
                padding: const EdgeInsets.only(left: 8, right: 4),
                child: SpyRoundButton(
                  tooltip: tr('Đưa lên phần Bạn chọn', 'Add to your picks'),
                  icon: Icons.add_rounded,
                  background: p.canvas.withValues(alpha: 0.5),
                  foreground: p.textPrimary,
                  onTap: onAdd,
                ),
              ),
            if (dragIndex != null)
              Tooltip(
                message: tr('Kéo để đổi thứ tự', 'Drag to reorder'),
                child: ReorderableDragStartListener(
                  index: dragIndex!,
                  child: SizedBox(
                    width: 40,
                    height: 44,
                    child: Icon(
                      Icons.drag_handle_rounded,
                      size: 22,
                      color: soft,
                    ),
                  ),
                ),
              ),
            if (!phone && onAdd == null)
              IconButton(
                tooltip: tr('Bỏ khỏi hàng chờ', 'Remove from queue'),
                onPressed: onRemove,
                color: soft,
                disabledColor: soft,
                iconSize: 18,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close_rounded),
              ),
          ],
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
