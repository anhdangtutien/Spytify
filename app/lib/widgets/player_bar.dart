import 'dart:async';
import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';
import 'package:spytify_ferrum/widgets/marquee_text.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_grain_reveal.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';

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

  Widget _sourceBadgeIcon(
    String raw, {
    required double size,
    required Color color,
  }) {
    return switch (raw.toLowerCase()) {
      'youtube' => SpyIcon('youtube', size: size, color: color),
      'soundcloud' => SpyIcon('soundcloud', size: size, color: color),
      'audius' => SpyIcon('audius', size: size, color: color),
      _ => Icon(Icons.album_outlined, size: size, color: color),
    };
  }

  Widget _buildLiveBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          const Text(
            'LIVE',
            style: TextStyle(
              fontSize: 12,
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

  Widget _buildTheatreButton({
    required SpyPalette p,
    required String source,
    required bool active,
  }) {
    return IconButton(
      tooltip: tr('Chế độ rạp hát', 'Video window'),
      onPressed: widget.controller.toggleMiniTheatre,
      style: _buttonStyle,
      icon: _sourceBadgeIcon(
        source,
        size: 19,
        color: active ? p.accent : p.textPrimary,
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
                final popContent = Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 4,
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
                            ? tr('Bật tiếng (M)', 'Unmute (M)')
                            : tr('Tắt tiếng (M)', 'Mute (M)'),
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
                );
                return Material(
                  color: Colors.transparent,
                  child: SpyGrainEntrance(
                    grain: p.textPrimary,
                    front: p.accent,
                    child: p.isLiquidGlass
                        ? SizedBox(
                            width: popW,
                            height: popH,
                            child: SpyGlass(
                              palette: p,
                              blurEnabled:
                                  !widget.controller.profile.lowPowerEffects,
                              radius: 16,
                              rim: 5,
                              child: popContent,
                            ),
                          )
                        : Container(
                            width: popW,
                            height: popH,
                            decoration: BoxDecoration(
                              color: p.dialogSurface,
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
                            child: popContent,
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
    return IconButton(
      key: _volumeButtonKey,
      tooltip: tr('Âm lượng ($pct%)', 'Volume ($pct%)'),
      onPressed: _toggleVolumePopover,
      style: _buttonStyle,
      icon: Icon(
        iconData,
        size: 20,
        color: vol <= 0.01 ? p.accent : p.textPrimary,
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
          style: _buttonStyle,
          icon: Icon(
            Icons.skip_next_rounded,
            size: 24,
            color: enabled ? p.textPrimary : p.textMuted,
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
    double size = 20,
  }) {
    final IconData data = switch (icon) {
      'shuffle' => Icons.shuffle_rounded,
      'skip-back' => Icons.skip_previous_rounded,
      'skip-forward' => Icons.skip_next_rounded,
      'repeat' => Icons.repeat_rounded,
      'repeat-one' => Icons.repeat_one_rounded,
      'audio-settings' => Icons.tune_rounded,
      'lyrics' => Icons.mic_none_rounded,
      'add' => Icons.add_rounded,
      'download' => Icons.file_download_outlined,
      'downloaded' => Icons.check_rounded,
      _ => Icons.circle_outlined,
    };
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: _buttonStyle,
      icon: Icon(
        data,
        size: size,
        color: onPressed == null
            ? palette.textMuted
            : (color ?? palette.textPrimary),
      ),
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
    final isFav = controller.isCurrentTrackFavorite;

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
        ? tr(
            'Bài tiếp theo: ${controller.queue[nextQueueIdx].title} · ${controller.queue[nextQueueIdx].artist}',
            'Up next: ${controller.queue[nextQueueIdx].title} · ${controller.queue[nextQueueIdx].artist}',
          )
        : tr('Bài tiếp', 'Next');

    final favorite = snap.hasTrack
        ? IconButton(
            tooltip: isFav
                ? tr('Bỏ yêu thích', 'Unlike')
                : tr('Yêu thích', 'Like'),
            onPressed: controller.toggleCurrentTrackFavorite,
            style: _buttonStyle,
            icon: Icon(
              isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              size: 20,
              color: isFav ? p.accent : p.textPrimary,
            ),
          )
        : null;
    final track = currentTrackItem();
    final addToAlbum = track == null
        ? null
        : _playerIconButton(
            palette: p,
            tooltip: tr('Thêm vào Album', 'Add to album'),
            icon: 'add',
            size: 22,
            onPressed: () => showAddToAlbumDialog(context, controller, track),
          );
    final download = track == null
        ? null
        : _playerIconButton(
            palette: p,
            tooltip: downloadLabel(controller, track),
            icon: controller.isTrackDownloaded(track)
                ? 'downloaded'
                : 'download',
            color: controller.isTrackDownloaded(track) ? p.accent : null,
            onPressed: () =>
                showDownloadOptionsModal(context, controller, track),
          );

    final trackInfo = Row(
      children: [
        buildTrackArtwork(
          url: snap.coverArt,
          palette: p,
          size: 50,
          radius: 22,
          fallbackIcon: snap.isLoading
              ? Icons.downloading_rounded
              : (snap.hasTrack
                    ? Icons.music_note_rounded
                    : Icons.disc_full_outlined),
          active: snap.isPlaying,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (snap.hasTrack)
                MarqueeText(
                  snap.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                )
              else
                Text(
                  tr('Chưa phát bài hát', 'Nothing playing'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: p.textSecondary),
                ),
              if (snap.hasTrack)
                Text(
                  controller.playbackFailed
                      ? tr(
                          'Không phát được, bấm phát để thử lại',
                          'Could not play, press play to retry',
                        )
                      : controller.nowPlayingCredit,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: controller.playbackFailed
                        ? p.accent
                        : p.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final transport = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _playerIconButton(
          palette: p,
          tooltip: tr('Trộn bài', 'Shuffle'),
          icon: 'shuffle',
          color: snap.shuffle ? p.accent : p.textPrimary,
          onPressed: controller.toggleShuffle,
        ),
        _playerIconButton(
          palette: p,
          tooltip: tr('Bài trước', 'Previous'),
          icon: 'skip-back',
          size: 24,
          onPressed: snap.queueLen > 1 ? controller.prevTrack : null,
        ),
        const SizedBox(width: 6),
        _PlayButtonHover(
          enabled: snap.hasTrack,
          isPlaying: snap.isPlaying,
          isLoading: snap.isLoading,
          palette: p,
          onTap: snap.hasTrack ? controller.togglePause : null,
        ),
        const SizedBox(width: 6),
        _buildNextButton(
          p: p,
          enabled: snap.queueLen > 1,
          nextTooltip: nextTooltip,
        ),
        _playerIconButton(
          palette: p,
          tooltip: tr(
            'Chế độ lặp: ${snap.repeatMode}',
            'Repeat: ${snap.repeatMode}',
          ),
          icon: snap.repeatMode == 'one' ? 'repeat-one' : 'repeat',
          color: snap.repeatMode == 'off' ? p.textPrimary : p.accent,
          onPressed: controller.cycleRepeatMode,
        ),
      ],
    );

    final timeStyle = TextStyle(
      fontSize: 14,
      color: p.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget seek({required bool showTotal}) => Row(
      children: [
        if (isLive)
          _buildLiveBadge()
        else
          Text(formatTrackTime(pos), style: timeStyle),
        const SizedBox(width: 10),
        Expanded(
          child: SpySeekBar(
            palette: p,
            progress: progress,
            durationSecs: dur,
            enabled: canSeek,
            onSeek: controller.seekTo,
          ),
        ),
        if (showTotal && !isLive) ...[
          const SizedBox(width: 10),
          Text(formatTrackTime(dur), style: timeStyle),
        ],
      ],
    );

    final hasTheatre = snap.hasTrack && snap.source.isNotEmpty;

    return SizedBox(
      height: ShellMetrics.playerHeight,
      child: SpyGlass(
        palette: p,
        blurEnabled: !controller.profile.lowPowerEffects,
        radius: ShellMetrics.playerHeight / 2,
        child: Material(
          type: MaterialType.transparency,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Thứ tự: bài đang phát và việc làm với nó, điều khiển phát, rồi
              // các màn mở thêm. Khi hẹp, nút ít dùng gom vào menu "Thêm".
              final width = constraints.maxWidth;
              final wide = width >= 1080;
              final showTheatre = hasTheatre && width >= 960;
              final roomy = width >= 820;
              final gap = SizedBox(width: wide ? 12 : 4);
              return Padding(
                padding: const EdgeInsets.fromLTRB(7, 0, 14, 0),
                child: Row(
                  children: [
                    SizedBox(
                      width: wide
                          ? 236
                          : (width >= 960 ? 180 : (roomy ? 140 : 110)),
                      child: trackInfo,
                    ),
                    const SizedBox(width: 4),
                    TourTarget(
                      spot: TourSpot.trackActions,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ?favorite,
                          ?addToAlbum,
                          if (roomy) ?download,
                        ],
                      ),
                    ),
                    if (wide) _divider(p),
                    gap,
                    transport,
                    gap,
                    Expanded(child: seek(showTotal: roomy)),
                    gap,
                    if (wide) _divider(p),
                    TourTarget(
                      spot: TourSpot.karaoke,
                      child: _playerIconButton(
                        palette: p,
                        tooltip: tr(
                          'Karaoke & Lời bài hát đồng bộ',
                          'Karaoke and synced lyrics',
                        ),
                        icon: 'lyrics',
                        color: controller.karaokeOpen ? p.accent : null,
                        onPressed: controller.toggleKaraokeOverlay,
                      ),
                    ),
                    if (showTheatre)
                      _buildTheatreButton(
                        p: p,
                        source: snap.source,
                        active: controller.miniTheatreOpen,
                      ),
                    if (roomy)
                      _playerIconButton(
                        palette: p,
                        tooltip: tr(
                          'Cài đặt âm thanh (EQ, Crossfade, Sóng nhạc, Hẹn giờ)',
                          'Sound settings (EQ, crossfade, waves, timer)',
                        ),
                        icon: 'audio-settings',
                        onPressed: () =>
                            showEqualizerModal(context, controller),
                      ),
                    _buildVolumeTrigger(p, snap.volume),
                    _buildMoreButton(
                      p,
                      downloadable: roomy ? null : track,
                      sound: !roomy,
                      theatre: hasTheatre && !showTheatre,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  static final ButtonStyle _buttonStyle = IconButton.styleFrom(
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: const Size(36, 36),
    padding: EdgeInsets.zero,
  );

  Widget _divider(SpyPalette p) => Container(
    width: 1,
    height: 28,
    margin: const EdgeInsets.symmetric(horizontal: 8),
    color: p.borderStrong,
  );

  /// [downloadable], [sound] và [theatre] có khi các nút đó không còn chỗ trên thanh.
  Widget _buildMoreButton(
    SpyPalette p, {
    required TrackItem? downloadable,
    required bool sound,
    required bool theatre,
  }) {
    final c = widget.controller;
    return Builder(
      builder: (anchor) => IconButton(
        tooltip: tr('Thêm', 'More'),
        style: _buttonStyle,
        onPressed: () async {
          final action = await showSpyAnchoredPopover<VoidCallback>(
            anchorContext: anchor,
            palette: p,
            openUpward: true,
            alignRight: true,
            minWidth: 230,
            items: [
              if (downloadable != null)
                SpyPopoverItem(
                  value: () =>
                      showDownloadOptionsModal(context, c, downloadable),
                  label: downloadLabel(c, downloadable),
                  icon: c.isTrackDownloaded(downloadable)
                      ? Icons.check_rounded
                      : Icons.file_download_outlined,
                ),
              if (sound)
                SpyPopoverItem(
                  value: () => showEqualizerModal(context, c),
                  label: tr('Chỉnh âm và hẹn giờ', 'Sound and timer'),
                  icon: Icons.tune_rounded,
                ),
              if (theatre)
                SpyPopoverItem(
                  value: c.toggleMiniTheatre,
                  label: tr('Chế độ rạp hát', 'Video window'),
                  icon: Icons.theaters_outlined,
                  selected: c.miniTheatreOpen,
                ),
              SpyPopoverItem(
                value: c.toggleFloatingMiniPlayer,
                label: tr('Ghim Mini Player nổi', 'Pin floating mini player'),
                icon: Icons.push_pin_outlined,
              ),
              if (!c.theatreFillsWindow)
                SpyPopoverItem(
                  value: () => c.setPlayerBarOpen(false),
                  label: tr('Thu nhỏ thanh phát nhạc', 'Collapse player'),
                  icon: Icons.keyboard_arrow_down_rounded,
                ),
            ],
          );
          action?.call();
        },
        icon: Icon(Icons.more_horiz_rounded, size: 20, color: p.textPrimary),
      ),
    );
  }
}

/// Đổi số giây thành dạng 3:06.
String formatTrackTime(int totalSeconds) {
  final safe = totalSeconds < 0 ? 0 : totalSeconds;
  return '${safe ~/ 60}:${(safe % 60).toString().padLeft(2, '0')}';
}

/// Thanh tua dùng chung cho trình phát và karaoke.
class SpySeekBar extends StatefulWidget {
  const SpySeekBar({
    super.key,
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
  State<SpySeekBar> createState() => _SpySeekBarState();
}

class _SpySeekBarState extends State<SpySeekBar> {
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final thumbX = (shownProgress * width).clamp(
          7.0,
          math.max(7.0, width - 7.0),
        );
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
            child: SizedBox(
              height: 28,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: p.textPrimary.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Container(
                    width: shownProgress * width,
                    height: 6,
                    decoration: BoxDecoration(
                      color: p.textPrimary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  if (active)
                    Positioned(
                      left: thumbX - 7,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: p.textPrimary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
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
    final thumbBottom = (v * (height - thumbSize)).clamp(
      0.0,
      height - thumbSize,
    );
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
                          tr('BÀI TIẾP THEO', 'UP NEXT'),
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
    required this.isLoading,
    required this.palette,
    required this.onTap,
  });

  final bool enabled;
  final bool isPlaying;
  final bool isLoading;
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
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: widget.enabled ? p.playFill : p.borderStrong,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: widget.isLoading
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: p.onPlayFill,
                    ),
                  )
                : Icon(
                    widget.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 28,
                    color: widget.enabled ? p.onPlayFill : p.textMuted,
                  ),
          ),
        ),
      ),
    );
  }
}
