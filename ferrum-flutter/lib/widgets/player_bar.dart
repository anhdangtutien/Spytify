import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';
import 'package:spytify_ferrum/widgets/marquee_text.dart';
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
  final GlobalKey _volumeButtonKey = GlobalKey();
  OverlayEntry? _volumeOverlay;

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
      'catalog' => 'LOSSLESS',
      _ => raw.toUpperCase(),
    };
  }

  Widget _sourceBadgeIcon(String raw, {required double size, required Color color}) {
    return switch (raw.toLowerCase()) {
      'youtube' => SpyIcon('youtube', size: size, color: color),
      'soundcloud' => SpyIcon('soundcloud', size: size, color: color),
      'audius' => SpyIcon('audius', size: size, color: color),
      _ => Icon(Icons.album_outlined, size: size, color: color),
    };
  }

  Widget _buildLiveBadge({bool compact = false}) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 7,
        vertical: compact ? 1.5 : 2,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 4.5 : 5,
            height: compact ? 4.5 : 5,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'LIVE',
            style: TextStyle(
              fontSize: compact ? 9 : 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: Colors.white,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTheatreBadge({
    required SpyPalette p,
    required String source,
    required bool active,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    return Tooltip(
      message: 'Phát chế độ Rạp hát (3 chế độ phóng to)',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(compact ? 6 : 7),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: compact ? 3 : 5,
          ),
          decoration: BoxDecoration(
            color: p.accent.withValues(alpha: active ? 0.24 : 0.14),
            borderRadius: BorderRadius.circular(compact ? 6 : 7),
            border: Border.all(
              color: p.accent.withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sourceBadgeIcon(
                source,
                size: compact ? 11 : 13,
                color: p.accent,
              ),
              SizedBox(width: compact ? 4 : 6),
              Text(
                _sourceLabel(source),
                style: TextStyle(
                  fontSize: compact ? 9.5 : 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: p.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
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

  void _toggleVolumePopover() {
    if (_volumeOverlay != null) {
      _removeVolumePopover();
      return;
    }
    final box =
        _volumeButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final topLeft = box.localToGlobal(Offset.zero);
    final screenSize = MediaQuery.sizeOf(context);
    const popW = 46.0;
    const popH = 182.0;
    final left = (topLeft.dx + box.size.width / 2 - popW / 2).clamp(
      8.0,
      screenSize.width - popW - 8.0,
    );
    final bottom = (screenSize.height - topLeft.dy + 10.0).clamp(
      8.0,
      screenSize.height - popH - 8.0,
    );

    _volumeOverlay = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _removeVolumePopover,
            ),
          ),
          Positioned(
            left: left,
            bottom: bottom,
            width: popW,
            height: popH,
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final p = widget.controller.palette;
                final vol = widget.controller.snapshot.volume.clamp(0.0, 1.0);
                final pct = (vol * 100).round();
                return Material(
                  color: Colors.transparent,
                  child: Container(
                    width: popW,
                    height: popH,
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      color: p.isLight
                          ? Colors.white
                          : const Color(0xFF111114),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.borderStrong),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x99000000),
                          blurRadius: 24,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '$pct%',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: p.textSecondary,
                          ),
                        ),
                        _VerticalVolumeSlider(
                          palette: p,
                          value: vol,
                          onChanged: widget.controller.setVolume,
                        ),
                        IconButton(
                          tooltip: vol <= 0.01
                              ? 'Bật tiếng (M)'
                              : 'Tắt tiếng (M)',
                          onPressed: widget.controller.toggleMute,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(26, 26),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            vol <= 0.01
                                ? Icons.volume_off_rounded
                                : (vol < 0.5
                                      ? Icons.volume_down_rounded
                                      : Icons.volume_up_rounded),
                            size: 16,
                            color: vol <= 0.01 ? p.accent : p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
    Overlay.of(context).insert(_volumeOverlay!);
  }

  void _removeVolumePopover() {
    _volumeOverlay?.remove();
    _volumeOverlay = null;
  }

  Widget _buildVolumeTrigger(SpyPalette p, double volume) {
    final vol = volume.clamp(0.0, 1.0);
    final pct = (vol * 100).round();
    final iconData = vol <= 0.01
        ? Icons.volume_off_rounded
        : (vol < 0.5 ? Icons.volume_down_rounded : Icons.volume_up_rounded);
    return SizedBox(
      key: _volumeButtonKey,
      width: 28,
      height: 28,
      child: IconButton(
        tooltip: 'Âm lượng ($pct%)',
        onPressed: _toggleVolumePopover,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(28, 28),
          padding: EdgeInsets.zero,
        ),
        icon: Icon(
          iconData,
          size: 17,
          color: vol <= 0.01 ? p.accent : p.textSecondary,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _removeNextPopover();
    _removeVolumePopover();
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
          icon: Icon(
            Icons.skip_next_rounded,
            size: 19,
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
    final IconData data = switch (icon) {
      'shuffle' => Icons.shuffle_rounded,
      'skip-back' => Icons.skip_previous_rounded,
      'skip-forward' => Icons.skip_next_rounded,
      'repeat' => Icons.repeat_rounded,
      'repeat-one' => Icons.repeat_one_rounded,
      'audio-settings' => Icons.tune_rounded,
      'lyrics' => Icons.mic_none_rounded,
      'queue' => Icons.queue_music_rounded,
      'volume' => Icons.volume_up_rounded,
      'volume-x' => Icons.volume_off_rounded,
      'chevron-down' => Icons.keyboard_arrow_down_rounded,
      'download' => Icons.download_outlined,
      'heart' => Icons.favorite_border_rounded,
      _ => Icons.circle_outlined,
    };
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(28, 28),
        padding: EdgeInsets.zero,
      ),
      icon: Icon(data, size: size + 1.5, color: color ?? palette.textSecondary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final p = controller.palette;
    final snap = controller.snapshot;
    final dur = snap.durationSec.toInt();
    final pos = snap.positionSec.floor();
    final isLive =
        controller.isLiveStream ||
        (snap.hasTrack && snap.source.toLowerCase() == 'youtube' && dur == 0);
    final progress = isLive
        ? 1.0
        : ((snap.hasTrack && dur > 0)
              ? (snap.positionSec / dur).clamp(0.0, 1.0)
              : 0.0);
    final canSeek = !isLive && snap.hasTrack && dur > 0;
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
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 16,
              child: _InteractiveTopProgressBar(
                palette: p,
                progress: progress,
                durationSecs: dur,
                enabled: canSeek,
                onSeek: controller.seekTo,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 3),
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
                                snap.hasTrack
                                    ? MarqueeText(
                                        snap.title,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      )
                                    : Text(
                                        'Chưa phát bài nào',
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
                          if (isLive)
                            _buildLiveBadge(compact: true)
                          else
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
                          _buildTheatreBadge(
                            p: p,
                            source: snap.source,
                            active: controller.miniTheatreOpen,
                            onTap: controller.toggleMiniTheatre,
                            compact: true,
                          ),
                        ],
                        const SizedBox(width: 4),
                        _buildVolumeTrigger(p, snap.volume),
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
            height: 16,
            child: _InteractiveTopProgressBar(
              palette: p,
              progress: progress,
              durationSecs: dur,
              enabled: canSeek,
              onSeek: controller.seekTo,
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
                                  snap.hasTrack
                                      ? MarqueeText(
                                          snap.title,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: p.textSecondary,
                                          ),
                                        )
                                      : Text(
                                          'Chưa phát bài hát',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: p.textMuted,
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
                                tooltip: isFav ? 'Bỏ yêu thích' : 'Yêu thích',
                                onPressed:
                                    controller.toggleCurrentTrackFavorite,
                                style: IconButton.styleFrom(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  minimumSize: const Size(28, 28),
                                  padding: EdgeInsets.zero,
                                ),
                                icon: Icon(
                                  isFav
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 16,
                                  color: isFav ? p.accent : p.textMuted,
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
                                  Icons.file_download_outlined,
                                  size: 17,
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
                      if (isLive)
                        _buildLiveBadge()
                      else ...[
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
                                      Icon(
                                        Icons.tune_rounded,
                                        size: 15,
                                        color: controller.crossfadeSecs > 0
                                            ? p.accent
                                            : p.textMuted,
                                      ),
                                      if (controller.crossfadeSecs > 0) ...[
                                        const SizedBox(width: 5),
                                        Text(
                                          '${controller.crossfadeSecs}s',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.accent,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Container(
                                          width: 5,
                                          height: 5,
                                          decoration: BoxDecoration(
                                            color: p.accent,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Tooltip(
                              message: 'Karaoke & Lời bài hát đồng bộ',
                              child: InkWell(
                                onTap: controller.toggleKaraokeOverlay,
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: controller.karaokeOpen
                                        ? p.accent.withValues(alpha: 0.16)
                                        : (p.isLight
                                              ? const Color(0xFFF1F5F9)
                                              : const Color(0xFF1E1E26)),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: controller.karaokeOpen
                                          ? p.accent
                                          : Colors.transparent,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.mic_external_on_outlined,
                                    size: 16,
                                    color: controller.karaokeOpen
                                        ? p.accent
                                        : p.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            _playerIconButton(
                              palette: p,
                              tooltip: 'Hàng chờ phát',
                              icon: 'queue',
                              size: 15.5,
                              onPressed: () =>
                                  showQueueModal(context, controller),
                            ),
                            IconButton(
                              tooltip: 'Ghim Mini Player nổi',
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
                              icon: Icon(
                                controller.floatingMiniPlayer
                                    ? Icons.push_pin_rounded
                                    : Icons.push_pin_outlined,
                              ),
                            ),
                            if (snap.hasTrack && snap.source.isNotEmpty) ...[
                              const SizedBox(width: 4),
                              _buildTheatreBadge(
                                p: p,
                                source: snap.source,
                                active: controller.miniTheatreOpen,
                                onTap: controller.toggleMiniTheatre,
                              ),
                            ],
                            const SizedBox(width: 4),
                            _buildVolumeTrigger(p, snap.volume),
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

class _InteractiveTopProgressBar extends StatefulWidget {
  const _InteractiveTopProgressBar({
    required this.palette,
    required this.progress,
    required this.durationSecs,
    required this.enabled,
    required this.onSeek,
  });

  final SpyPalette palette;
  final double progress;
  final int durationSecs;
  final bool enabled;
  final ValueChanged<int> onSeek;

  @override
  State<_InteractiveTopProgressBar> createState() =>
      _InteractiveTopProgressBarState();
}

class _InteractiveTopProgressBarState
    extends State<_InteractiveTopProgressBar> {
  bool _hovering = false;
  double? _dragProgress;

  double _fractionForDx(double dx, double width) {
    if (width <= 0) return 0.0;
    return (dx / width).clamp(0.0, 1.0);
  }

  void _commitSeek(double frac) {
    if (!widget.enabled || widget.durationSecs <= 0) return;
    widget.onSeek((frac * widget.durationSecs).round());
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final active = widget.enabled && (_hovering || _dragProgress != null);
    final shownProgress = (_dragProgress ?? widget.progress).clamp(0.0, 1.0);
    final trackHeight = active ? 5.0 : 3.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final thumbX = (shownProgress * width).clamp(5.0, math.max(5.0, width - 5.0));
        return MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) {
              if (!widget.enabled) return;
              final frac = _fractionForDx(details.localPosition.dx, width);
              _commitSeek(frac);
            },
            onHorizontalDragStart: (details) {
              if (!widget.enabled) return;
              setState(
                () => _dragProgress = _fractionForDx(
                  details.localPosition.dx,
                  width,
                ),
              );
            },
            onHorizontalDragUpdate: (details) {
              if (!widget.enabled) return;
              setState(
                () => _dragProgress = _fractionForDx(
                  details.localPosition.dx,
                  width,
                ),
              );
            },
            onHorizontalDragEnd: (_) {
              final frac = _dragProgress;
              setState(() => _dragProgress = null);
              if (frac != null) _commitSeek(frac);
            },
            onHorizontalDragCancel: () {
              if (_dragProgress != null) {
                setState(() => _dragProgress = null);
              }
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 120),
                  left: 0,
                  right: 0,
                  top: active ? 2.5 : 3.5,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    height: trackHeight,
                    color: p.isLight
                        ? const Color(0x140F172A)
                        : const Color(0x1AFFFFFF),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: shownProgress,
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.accent,
                          boxShadow: [
                            BoxShadow(
                              color: p.accent.withValues(
                                alpha: active ? 0.9 : 0.7,
                              ),
                              blurRadius: active ? 10 : 8,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (active)
                  Positioned(
                    left: thumbX - 5,
                    top: 0,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.accent, width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: p.accent.withValues(alpha: 0.75),
                            blurRadius: 10,
                          ),
                        ],
                      ),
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

class _VerticalVolumeSlider extends StatelessWidget {
  const _VerticalVolumeSlider({
    required this.palette,
    required this.value,
    required this.onChanged,
  });

  final SpyPalette palette;
  final double value;
  final ValueChanged<double> onChanged;

  void _updateFromLocalY(double dy, double height) {
    if (height <= 0) return;
    final next = (1.0 - (dy / height)).clamp(0.0, 1.0);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    const height = 112.0;
    const width = 28.0;
    const thumbSize = 13.0;
    final thumbBottom = (v * (height - thumbSize)).clamp(0.0, height - thumbSize);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _updateFromLocalY(d.localPosition.dy, height),
        onVerticalDragStart: (d) =>
            _updateFromLocalY(d.localPosition.dy, height),
        onVerticalDragUpdate: (d) =>
            _updateFromLocalY(d.localPosition.dy, height),
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 4,
                height: height,
                decoration: BoxDecoration(
                  color: palette.isLight
                      ? const Color(0x220F172A)
                      : const Color(0x2AFFFFFF),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Positioned(
                bottom: 0,
                child: Container(
                  width: 4,
                  height: (v * height).clamp(0.0, height),
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Positioned(
                bottom: thumbBottom,
                child: Container(
                  width: thumbSize,
                  height: thumbSize,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.accent, width: 1.8),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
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

    return Positioned(
      width: 268,
      child: CompositedTransformFollower(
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
                color: p.dialogSurface,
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
            child: Icon(
              widget.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size: 19,
              color: widget.enabled ? p.canvas : p.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
