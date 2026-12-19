import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

class PlayerBar extends StatefulWidget {
  const PlayerBar({
    super.key,
    required this.controller,
    required this.onOpenLocalPrompt,
  });

  final FerrumController controller;
  final VoidCallback onOpenLocalPrompt;

  @override
  State<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends State<PlayerBar> {
  final LayerLink _nextAnchorLink = LayerLink();
  OverlayEntry? _nextOverlay;
  Timer? _hideNextTimer;

  String _formatDuration(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final m = safe ~/ 60;
    final s = safe % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _sourceLabel(String raw) {
    return switch (raw.toLowerCase()) {
      'youtube' => 'YOUTUBE',
      'audius' => 'AUDIUS',
      'soundcloud' => 'SOUNDCLOUD',
      'local' => 'LOSSLESS',
      'catalog' => 'SPYTIFY',
      _ => raw.toUpperCase(),
    };
  }

  void _showNextPopover() {
    _hideNextTimer?.cancel();
    if (_nextOverlay != null || !mounted) return;
    final c = widget.controller;
    final nextIdx = c.snapshot.queueIndex + 1;
    if (nextIdx >= c.queue.length) return;

    _nextOverlay = OverlayEntry(
      builder: (_) => _NextTrackPopover(
        anchorLink: _nextAnchorLink,
        controller: c,
        onEnter: () => _hideNextTimer?.cancel(),
        onExit: _scheduleHideNextPopover,
        onDismiss: _removeNextPopover,
      ),
    );
    Overlay.of(context).insert(_nextOverlay!);
  }

  void _scheduleHideNextPopover() {
    _hideNextTimer?.cancel();
    _hideNextTimer = Timer(const Duration(milliseconds: 140), () {
      _removeNextPopover();
    });
  }

  void _removeNextPopover() {
    _hideNextTimer?.cancel();
    _nextOverlay?.remove();
    _nextOverlay = null;
  }

  @override
  void dispose() {
    _removeNextPopover();
    super.dispose();
  }

  Widget _buildNextButton({
    required SpyPalette p,
    required bool enabled,
    required String nextTooltip,
  }) {
    return CompositedTransformTarget(
      link: _nextAnchorLink,
      child: MouseRegion(
        onEnter: (_) => _showNextPopover(),
        onExit: (_) => _scheduleHideNextPopover(),
        child: IconButton(
          tooltip: nextTooltip,
          onPressed: enabled ? widget.controller.nextTrack : null,
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const Size(28, 28),
            padding: EdgeInsets.zero,
          ),
          icon: SpyIcon(
            'skip-forward',
            size: 16,
            color: enabled ? p.textSecondary : p.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _playerIconButton({
    required SpyPalette palette,
    required String tooltip,
    required String icon,
    VoidCallback? onPressed,
    Color? color,
    double size = 15,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(28, 28),
        padding: EdgeInsets.zero,
      ),
      icon: SpyIcon(icon, size: size, color: color ?? palette.textSecondary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final p = controller.palette;
    final snap = controller.snapshot;
    final dur = snap.durationSec.toInt();
    final pos = snap.positionSec.floor();
    final progress = (snap.hasTrack && dur > 0)
        ? (snap.positionSec / dur).clamp(0.0, 1.0)
        : 0.0;
    final canSeek = snap.hasTrack && dur > 0;
    final isFav =
        snap.trackId.isNotEmpty &&
        controller.favoriteIds.contains(snap.trackId);

    TrackItem? currentTrackItem() {
      if (!snap.hasTrack) return null;
      for (final t in controller.queue) {
        if (t.id == snap.trackId) return t;
      }
      return TrackItem(
        id: snap.trackId.isNotEmpty ? snap.trackId : snap.title,
        title: snap.title,
        artist: snap.artist,
        album: snap.source.toUpperCase(),
        durationSecs: BigInt.from(dur),
        pathOrUrl: snap.trackId,
        coverArt: (snap.coverArt == null || snap.coverArt!.isEmpty)
            ? null
            : snap.coverArt,
        source: switch (snap.source) {
          'youtube' => TrackSource.youTube,
          'audius' => TrackSource.audius,
          'soundcloud' => TrackSource.soundCloud,
          'local' => TrackSource.local,
          _ => TrackSource.catalog,
        },
      );
    }

    final nextQueueIdx = snap.queueIndex + 1;
    final nextTooltip = (nextQueueIdx < controller.queue.length)
        ? 'Bài tiếp theo: ${controller.queue[nextQueueIdx].title} · ${controller.queue[nextQueueIdx].artist}'
        : 'Bài tiếp';

    if (controller.miniPlayerMode) {
      return Container(
        height: 54,
        decoration: BoxDecoration(
          color: p.chrome,
          border: Border(top: BorderSide(color: p.border)),
        ),
        child: Column(
          children: [
            _TopProgressLine(palette: p, progress: progress),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    SizedBox(
                      width: 240,
                      child: Row(
                        children: [
                          buildTrackArtwork(
                            url: snap.coverArt,
                            palette: p,
                            size: 34,
                            radius: 7,
                            active: snap.isPlaying,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  snap.hasTrack
                                      ? snap.title
                                      : 'Chưa phát bài nào',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  snap.hasTrack
                                      ? snap.artist
                                      : 'Spytify Ferrum',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: p.textMuted,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          if (snap.hasTrack)
                            IconButton(
                              tooltip: isFav ? 'Bỏ yêu thích' : 'Yêu thích',
                              onPressed: controller.toggleCurrentTrackFavorite,
                              style: IconButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                minimumSize: const Size(24, 24),
                                padding: EdgeInsets.zero,
                              ),
                              icon: Icon(
                                isFav
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 14,
                                color: isFav ? p.accent : p.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Trộn bài',
                            onPressed: controller.toggleShuffle,
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: const Size(26, 26),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              Icons.shuffle_rounded,
                              size: 14,
                              color: snap.shuffle ? p.accent : p.textMuted,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Bài trước',
                            onPressed: snap.queueLen > 1
                                ? controller.prevTrack
                                : null,
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: const Size(26, 26),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              size: 18,
                              color: snap.queueLen > 1
                                  ? p.textSecondary
                                  : p.textMuted,
                            ),
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: snap.hasTrack
                                ? controller.togglePause
                                : widget.onOpenLocalPrompt,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: p.textPrimary,
                                shape: BoxShape.circle,
                              ),
                              child: snap.isLoading
                                  ? SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: p.canvas,
                                      ),
                                    )
                                  : Icon(
                                      snap.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 17,
                                      color: p.canvas,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _buildNextButton(
                            p: p,
                            enabled: snap.queueLen > 1,
                            nextTooltip: nextTooltip,
                          ),
                          IconButton(
                            tooltip: 'Chế độ lặp: ${snap.repeatMode}',
                            onPressed: controller.cycleRepeatMode,
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: const Size(26, 26),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              snap.repeatMode == 'one'
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              size: 14,
                              color: snap.repeatMode == 'off'
                                  ? p.textMuted
                                  : p.accent,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${_formatDuration(pos)} / ${_formatDuration(dur)}',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: p.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: p.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            '${controller.crossfadeSecs}s •',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                        ),
                        if (snap.source.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Phát chế độ Rạp hát (3 chế độ phóng to)',
                            child: InkWell(
                              onTap: controller.toggleMiniTheatre,
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: p.accent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: p.accent.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.live_tv_rounded,
                                      size: 11,
                                      color: p.accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _sourceLabel(snap.source),
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 64,
                          child: Slider(
                            min: 0,
                            max: 1,
                            value: snap.volume.clamp(0.0, 1.0),
                            onChanged: controller.setVolume,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Mở rộng PlayerBar',
                          onPressed: controller.toggleMiniPlayerMode,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(26, 26),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            Icons.keyboard_arrow_up_rounded,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final barBody = Container(
      height: 52,
      decoration: BoxDecoration(
        color: p.chrome,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 8,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) {
                    if (!canSeek) return;
                    final frac =
                        (details.localPosition.dx / constraints.maxWidth).clamp(
                          0.0,
                          1.0,
                        );
                    controller.seekTo((frac * dur).round());
                  },
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: _TopProgressLine(palette: p, progress: progress),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Row(
                          children: [
                            buildTrackArtwork(
                              url: snap.coverArt,
                              palette: p,
                              size: 32,
                              radius: 6,
                              fallbackIcon: snap.isLoading
                                  ? Icons.downloading_rounded
                                  : (snap.hasTrack
                                        ? Icons.music_note_rounded
                                        : Icons.disc_full_outlined),
                              active: snap.isPlaying,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    snap.hasTrack
                                        ? snap.title
                                        : 'Chưa phát bài hát',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: snap.hasTrack
                                          ? p.textSecondary
                                          : p.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    snap.hasTrack ? snap.artist : '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (snap.hasTrack) ...[
                              IconButton(
                                tooltip: 'Tải xuống Offline (Chọn định dạng)',
                                onPressed: () {
                                  final item = currentTrackItem();
                                  if (item != null) {
                                    showDownloadOptionsModal(
                                      context,
                                      controller,
                                      item,
                                    );
                                  }
                                },
                                style: IconButton.styleFrom(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  minimumSize: const Size(28, 28),
                                  padding: EdgeInsets.zero,
                                ),
                                icon: Icon(
                                  Icons.download_rounded,
                                  size: 16,
                                  color: p.textMuted,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Thêm vào Album',
                                onPressed: () {
                                  final item = currentTrackItem();
                                  if (item != null) {
                                    showAddToAlbumDialog(
                                      context,
                                      controller,
                                      item,
                                    );
                                  }
                                },
                                style: IconButton.styleFrom(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  minimumSize: const Size(28, 28),
                                  padding: EdgeInsets.zero,
                                ),
                                icon: Icon(
                                  Icons.create_new_folder_outlined,
                                  size: 16,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _playerIconButton(
                        palette: p,
                        tooltip: 'Trộn bài',
                        icon: 'shuffle',
                        size: 15,
                        color: snap.shuffle ? p.accent : p.textMuted,
                        onPressed: controller.toggleShuffle,
                      ),
                      _playerIconButton(
                        palette: p,
                        tooltip: 'Bài trước',
                        icon: 'skip-back',
                        size: 17,
                        onPressed: snap.queueLen > 1
                            ? controller.prevTrack
                            : null,
                      ),
                      const SizedBox(width: 2),
                      _PlayButtonHover(
                        enabled: snap.hasTrack,
                        isPlaying: snap.isPlaying,
                        palette: p,
                        onTap: snap.hasTrack ? controller.togglePause : null,
                      ),
                      const SizedBox(width: 2),
                      _buildNextButton(
                        p: p,
                        enabled: snap.queueLen > 1,
                        nextTooltip: nextTooltip,
                      ),
                      _playerIconButton(
                        palette: p,
                        tooltip: 'Chế độ lặp: ${snap.repeatMode}',
                        icon: snap.repeatMode == 'one'
                            ? 'repeat-one'
                            : 'repeat',
                        size: 15,
                        color: snap.repeatMode == 'off'
                            ? p.textMuted
                            : p.accent,
                        onPressed: controller.cycleRepeatMode,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _formatDuration(pos),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary.withValues(alpha: 0.9),
                        ),
                      ),
                      Text(
                        ' / ',
                        style: TextStyle(fontSize: 10, color: p.textMuted),
                      ),
                      Text(
                        _formatDuration(dur),
                        style: TextStyle(fontSize: 10, color: p.textMuted),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: 'Cài đặt âm thanh (EQ, Crossfade, Sóng nhạc, Hẹn giờ)',
                              child: InkWell(
                                onTap: () =>
                                    showEqualizerModal(context, controller),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.surfaceElevated.withValues(
                                      alpha: 0.6,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: controller.crossfadeSecs > 0
                                          ? p.accent.withValues(alpha: 0.45)
                                          : p.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SpyIcon(
                                        'audio-settings',
                                        size: 15,
                                        color: controller.crossfadeSecs > 0
                                            ? p.accent
                                            : p.textMuted,
                                      ),
                                      if (controller.crossfadeSecs > 0) ...[
                                        const SizedBox(width: 4),
                                        Text(
                                          '${controller.crossfadeSecs}s',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: p.accent,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            _playerIconButton(
                              palette: p,
                              tooltip: 'Lời bài hát & Karaoke',
                              icon: 'lyrics',
                              size: 16,
                              color: controller.karaokeOpen
                                  ? p.accent
                                  : p.textSecondary,
                              onPressed: controller.toggleKaraokeOverlay,
                            ),
                            _playerIconButton(
                              palette: p,
                              tooltip: 'Hàng chờ phát',
                              icon: 'queue',
                              size: 16,
                              onPressed: () =>
                                  showQueueModal(context, controller),
                            ),
                            IconButton(
                              tooltip: 'Mini Player nổi',
                              onPressed: controller.toggleFloatingMiniPlayer,
                              iconSize: 16,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 30,
                                minHeight: 30,
                              ),
                              color: controller.floatingMiniPlayer
                                  ? p.accent
                                  : p.textSecondary,
                              icon: const Icon(
                                Icons.picture_in_picture_alt_rounded,
                              ),
                            ),
                            if (snap.hasTrack && snap.source.isNotEmpty) ...[
                              const SizedBox(width: 4),
                              Tooltip(
                                message:
                                    'Phát chế độ Rạp hát (3 chế độ phóng to)',
                                child: InkWell(
                                  onTap: controller.toggleMiniTheatre,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: controller.miniTheatreOpen
                                          ? p.accent.withValues(alpha: 0.24)
                                          : p.accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: p.accent.withValues(alpha: 0.48),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.live_tv_rounded,
                                          size: 12,
                                          color: p.accent,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          _sourceLabel(snap.source),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.4,
                                            color: p.accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 4),
                            _playerIconButton(
                              palette: p,
                              tooltip: snap.volume <= 0.01
                                  ? 'Bật tiếng (M)'
                                  : 'Tắt tiếng (M)',
                              icon: snap.volume <= 0.01 ? 'volume-x' : 'volume',
                              size: 16,
                              onPressed: controller.toggleMute,
                            ),
                            SizedBox(
                              width: 58,
                              height: 24,
                              child: Slider(
                                min: 0,
                                max: 1,
                                value: snap.volume.clamp(0.0, 1.0),
                                onChanged: controller.setVolume,
                              ),
                            ),
                            _playerIconButton(
                              palette: p,
                              tooltip: 'Thu nhỏ thanh phát nhạc',
                              icon: 'chevron-down',
                              size: 16,
                              onPressed: () =>
                                  controller.setPlayerBarOpen(false),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (!p.isGlass) return barBody;
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: barBody,
      ),
    );
  }
}

class _TopProgressLine extends StatelessWidget {
  const _TopProgressLine({required this.palette, required this.progress});

  final SpyPalette palette;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 3,
      width: double.infinity,
      color: palette.isLight
          ? const Color(0x140F172A)
          : const Color(0x14FFFFFF),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: progress.clamp(0.0, 1.0),
        child: Container(
          decoration: BoxDecoration(
            color: palette.accent,
            boxShadow: [
              BoxShadow(
                color: palette.accent.withValues(alpha: 0.7),
                blurRadius: 8,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NextTrackPopover extends StatelessWidget {
  const _NextTrackPopover({
    required this.anchorLink,
    required this.controller,
    required this.onEnter,
    required this.onExit,
    required this.onDismiss,
  });

  final LayerLink anchorLink;
  final FerrumController controller;
  final VoidCallback onEnter;
  final VoidCallback onExit;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final nextIdx = controller.snapshot.queueIndex + 1;
    if (nextIdx >= controller.queue.length) {
      return const SizedBox.shrink();
    }
    final nextTrack = controller.queue[nextIdx];

    return CompositedTransformFollower(
      link: anchorLink,
      showWhenUnlinked: false,
      targetAnchor: Alignment.topCenter,
      followerAnchor: Alignment.bottomCenter,
      offset: const Offset(0, -10),
      child: Material(
        color: Colors.transparent,
        child: MouseRegion(
          onEnter: (_) => onEnter(),
          onExit: (_) => onExit(),
          child: Container(
            width: 268,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.42),
                  blurRadius: 32,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.only(bottom: 7),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'BÀI TIẾP THEO',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: p.accent,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          'Smart DJ',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    buildTrackArtwork(
                      url: nextTrack.coverArt,
                      palette: p,
                      size: 40,
                      radius: 8,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nextTrack.title,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            nextTrack.artist,
                            style: TextStyle(fontSize: 10, color: p.textMuted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () {
                        onDismiss();
                        controller.nextTrack();
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: p.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 16,
                          color: p.onAccent,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayButtonHover extends StatefulWidget {
  const _PlayButtonHover({
    required this.enabled,
    required this.isPlaying,
    required this.palette,
    required this.onTap,
  });

  final bool enabled;
  final bool isPlaying;
  final SpyPalette palette;
  final VoidCallback? onTap;

  @override
  State<_PlayButtonHover> createState() => _PlayButtonHoverState();
}

class _PlayButtonHoverState extends State<_PlayButtonHover> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final hovered = _hovered && widget.enabled;
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: hovered ? 1.08 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: widget.enabled ? p.textPrimary : p.surfaceElevated,
              shape: BoxShape.circle,
              boxShadow: hovered
                  ? [
                      BoxShadow(
                        color: p.accent.withValues(alpha: 0.45),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            alignment: Alignment.center,
            child: SpyIcon(
              widget.isPlaying ? 'pause' : 'play',
              size: 13,
              color: widget.enabled ? p.canvas : p.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
