import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

String sourceBadgeText(TrackSource source, {String? album}) {
  return switch (source) {
    TrackSource.youTube => 'YOUTUBE',
    TrackSource.audius => 'AUDIUS',
    TrackSource.soundCloud => 'SOUNDCLOUD',
    TrackSource.local =>
      (album != null && album.isNotEmpty && album != 'LOCAL')
          ? album
          : 'LOSSLESS',
    TrackSource.catalog => 'SPY',
  };
}

IconData sourceBadgeIcon(TrackSource source) {
  return switch (source) {
    TrackSource.youTube => Icons.play_arrow_rounded,
    TrackSource.audius => Icons.change_history_rounded,
    TrackSource.soundCloud => Icons.cloud_outlined,
    TrackSource.local => Icons.album_outlined,
    TrackSource.catalog => Icons.verified_rounded,
  };
}

Widget sourceBadgeIconWidget(
  TrackSource source, {
  required double size,
  required Color color,
}) {
  return switch (source) {
    TrackSource.youTube => SpyIcon('youtube', size: size, color: color),
    TrackSource.audius => SpyIcon('audius', size: size, color: color),
    TrackSource.soundCloud => SpyIcon('soundcloud', size: size, color: color),
    TrackSource.local => Icon(Icons.album_outlined, size: size, color: color),
    TrackSource.catalog => Icon(
      Icons.verified_rounded,
      size: size,
      color: color,
    ),
  };
}

Color sourceBadgeColor(TrackSource source, SpyPalette p) {
  return switch (source) {
    TrackSource.youTube => const Color(0xFFEF4444),
    TrackSource.audius => const Color(0xFFF43F5E),
    TrackSource.soundCloud => const Color(0xFFF97316),
    TrackSource.local => p.accent,
    TrackSource.catalog => p.accent,
  };
}

String formatTrackDuration(int totalSeconds) {
  if (totalSeconds <= 0) return '—:—';
  final m = totalSeconds ~/ 60;
  final s = totalSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

final Map<String, bool> _localArtworkExistsCache = <String, bool>{};

bool _cachedLocalFileExists(String path) {
  final cached = _localArtworkExistsCache[path];
  if (cached != null) return cached;
  final exists = File(path).existsSync();
  if (_localArtworkExistsCache.length > 512) {
    _localArtworkExistsCache.clear();
  }
  _localArtworkExistsCache[path] = exists;
  return exists;
}

Widget buildTrackArtwork({
  required String? url,
  required SpyPalette palette,
  double size = 36,
  double radius = 8,
  IconData fallbackIcon = Icons.music_note_rounded,
  bool active = false,
}) {
  final hasUrl =
      url != null && (url.startsWith('http://') || url.startsWith('https://'));
  final hasLocalFile =
      !hasUrl && url != null && url.isNotEmpty && _cachedLocalFileExists(url);
  final decodeSize = (size * 2).round().clamp(32, 512);
  final fallback = Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: palette.surfaceElevated,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: palette.border),
    ),
    child: Icon(
      fallbackIcon,
      size: size * 0.48,
      color: active ? palette.accent : palette.textMuted,
    ),
  );
  if (hasLocalFile) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.file(
        File(url),
        width: size,
        height: size,
        cacheWidth: decodeSize,
        cacheHeight: decodeSize,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        isAntiAlias: true,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
  if (!hasUrl) return fallback;
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image.network(
      url,
      width: size,
      height: size,
      cacheWidth: decodeSize,
      cacheHeight: decodeSize,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      isAntiAlias: true,
      errorBuilder: (_, _, _) => fallback,
    ),
  );
}

class SpyTrackTable extends StatelessWidget {
  const SpyTrackTable({
    super.key,
    required this.palette,
    required this.tracks,
    required this.activeTrackId,
    required this.favoriteIds,
    required this.onPlay,
    required this.onToggleFavorite,
    this.onDownloadOffline,
    this.onAddToAlbum,
    this.onAddToQueue,
    this.emptyMessage,
  });

  final SpyPalette palette;
  final List<TrackItem> tracks;
  final String activeTrackId;
  final Set<String> favoriteIds;
  final void Function(TrackItem track, int index) onPlay;
  final ValueChanged<TrackItem> onToggleFavorite;
  final ValueChanged<TrackItem>? onDownloadOffline;
  final ValueChanged<TrackItem>? onAddToAlbum;
  final ValueChanged<TrackItem>? onAddToQueue;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Center(
          child: Text(
            emptyMessage ?? tr('Chưa có bài hát nào.', 'No songs yet.'),
            style: TextStyle(fontSize: 13, color: palette.textSecondary),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: palette.surface.withValues(alpha: palette.isLight ? 0.92 : 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: Text(
                    '#',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.textMuted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    tr('TIÊU ĐỀ', 'TITLE'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: palette.textMuted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(
                      tr('NGHỆ SĨ / ALBUM', 'ARTIST / ALBUM'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: palette.textMuted,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: Text(
                    tr('NGUỒN', 'SOURCE'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: palette.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 36),
                if (onAddToAlbum != null) const SizedBox(width: 32),
                if (onDownloadOffline != null) const SizedBox(width: 32),
                if (onAddToQueue != null) const SizedBox(width: 32),
                SizedBox(
                  width: 52,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Icon(
                      Icons.schedule_rounded,
                      size: 14,
                      color: palette.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: palette.border.withValues(alpha: 0.22)),
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              final isPlaying = track.id == activeTrackId;
              final isFav = favoriteIds.contains(track.id);
              final badgeColor = sourceBadgeColor(track.source, palette);
              final badgeText = sourceBadgeText(
                track.source,
                album: track.album,
              );
              final badgeIcon = sourceBadgeIcon(track.source);
              final subtitleMeta = track.album.isNotEmpty
                  ? track.album
                  : switch (track.source) {
                      TrackSource.youTube => 'YouTube Audio',
                      TrackSource.audius => 'Audius Open Music',
                      TrackSource.soundCloud => 'SoundCloud',
                      TrackSource.local => 'Local Lossless',
                      TrackSource.catalog => 'Spytify Library',
                    };

              return _TrackTableRow(
                palette: palette,
                track: track,
                index: index,
                isPlaying: isPlaying,
                isFav: isFav,
                badgeColor: badgeColor,
                badgeText: badgeText,
                badgeIcon: badgeIcon,
                subtitleMeta: subtitleMeta,
                onPlay: () => onPlay(track, index),
                onToggleFavorite: () => onToggleFavorite(track),
                onDownloadOffline: onDownloadOffline == null
                    ? null
                    : () => onDownloadOffline!(track),
                onAddToAlbum: onAddToAlbum == null
                    ? null
                    : () => onAddToAlbum!(track),
                onAddToQueue: onAddToQueue == null
                    ? null
                    : () => onAddToQueue!(track),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TrackTableRow extends StatefulWidget {
  const _TrackTableRow({
    required this.palette,
    required this.track,
    required this.index,
    required this.isPlaying,
    required this.isFav,
    required this.badgeColor,
    required this.badgeText,
    required this.badgeIcon,
    required this.subtitleMeta,
    required this.onPlay,
    required this.onToggleFavorite,
    this.onDownloadOffline,
    this.onAddToAlbum,
    this.onAddToQueue,
  });

  final SpyPalette palette;
  final TrackItem track;
  final int index;
  final bool isPlaying;
  final bool isFav;
  final Color badgeColor;
  final String badgeText;
  final IconData badgeIcon;
  final String subtitleMeta;
  final VoidCallback onPlay;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onDownloadOffline;
  final VoidCallback? onAddToAlbum;
  final VoidCallback? onAddToQueue;

  @override
  State<_TrackTableRow> createState() => _TrackTableRowState();
}

class _TrackTableRowState extends State<_TrackTableRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final track = widget.track;
    final isPlaying = widget.isPlaying;
    final isFav = widget.isFav;
    final hovered = _hovered;

    return RepaintBoundary(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPlay,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isPlaying
                  ? palette.accent.withValues(alpha: 0.12)
                  : (hovered
                        ? palette.accent.withValues(
                            alpha: palette.isLight ? 0.08 : 0.09,
                          )
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isPlaying
                    ? palette.accent.withValues(alpha: 0.32)
                    : (hovered
                          ? palette.accent.withValues(alpha: 0.22)
                          : Colors.transparent),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: isPlaying
                      ? Icon(
                          Icons.graphic_eq_rounded,
                          size: 15,
                          color: palette.accent,
                        )
                      : (hovered
                            ? Icon(
                                Icons.play_arrow_rounded,
                                size: 17,
                                color: palette.accent,
                              )
                            : Text(
                                '${widget.index + 1}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: palette.textMuted,
                                ),
                              )),
                ),
                Expanded(
                  flex: 4,
                  child: Row(
                    children: [
                      AnimatedScale(
                        scale: hovered ? 1.06 : 1.0,
                        duration: const Duration(milliseconds: 140),
                        curve: Curves.easeOutCubic,
                        child: buildTrackArtwork(
                          url: track.coverArt,
                          palette: palette,
                          size: 36,
                          radius: 6,
                          active: isPlaying || hovered,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isPlaying || hovered
                                    ? (isPlaying
                                          ? palette.accent
                                          : palette.textPrimary)
                                    : palette.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.artist,
                              style: TextStyle(
                                fontSize: 12,
                                color: hovered
                                    ? palette.textSecondary
                                    : palette.textMuted,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10, right: 8),
                    child: Text(
                      widget.subtitleMeta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: hovered
                            ? palette.textSecondary
                            : palette.textMuted,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: widget.badgeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: widget.badgeColor.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          sourceBadgeIconWidget(
                            track.source,
                            size: 11.5,
                            color: widget.badgeColor,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              widget.badgeText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: widget.badgeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.onAddToQueue != null)
                  SizedBox(
                    width: 32,
                    child: IconButton(
                      tooltip: tr(
                        'Thêm vào cuối danh sách',
                        'Add to the end of the queue',
                      ),
                      onPressed: widget.onAddToQueue,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(28, 28),
                        padding: EdgeInsets.zero,
                      ),
                      icon: Icon(
                        Icons.queue_music_rounded,
                        size: 17,
                        color: hovered
                            ? palette.textSecondary
                            : palette.textMuted,
                      ),
                    ),
                  ),
                if (widget.onDownloadOffline != null)
                  SizedBox(
                    width: 32,
                    child: IconButton(
                      tooltip: track.source == TrackSource.local
                          ? tr(
                              'Đã lưu Offline · Nhấn để tải lại / đổi độ phân giải MP4',
                              'Saved offline · Click to download again or change MP4 quality',
                            )
                          : tr(
                              'Tải xuống Offline (Chọn định dạng)',
                              'Download for offline (choose a format)',
                            ),
                      onPressed: widget.onDownloadOffline,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(28, 28),
                        padding: EdgeInsets.zero,
                      ),
                      icon: Icon(
                        track.source == TrackSource.local
                            ? Icons.check_circle_rounded
                            : Icons.file_download_outlined,
                        size: track.source == TrackSource.local ? 16 : 17,
                        color: track.source == TrackSource.local
                            ? const Color(0xFF10B981)
                            : (hovered
                                  ? palette.textSecondary
                                  : palette.textMuted),
                      ),
                    ),
                  ),
                if (widget.onAddToAlbum != null)
                  SizedBox(
                    width: 32,
                    child: IconButton(
                      tooltip: tr('Thêm vào Album', 'Add to album'),
                      onPressed: widget.onAddToAlbum,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(28, 28),
                        padding: EdgeInsets.zero,
                      ),
                      icon: Icon(
                        Icons.playlist_add_rounded,
                        size: 17,
                        color: hovered
                            ? palette.textSecondary
                            : palette.textMuted,
                      ),
                    ),
                  ),
                SizedBox(
                  width: 36,
                  child: IconButton(
                    tooltip: isFav
                        ? tr('Bỏ yêu thích', 'Unlike')
                        : tr('Yêu thích', 'Like'),
                    onPressed: widget.onToggleFavorite,
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      isFav
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 16.5,
                      color: isFav
                          ? palette.accent
                          : (hovered
                                ? palette.textSecondary
                                : palette.textMuted),
                    ),
                  ),
                ),
                SizedBox(
                  width: 52,
                  child:
                      (track.source == TrackSource.youTube &&
                          track.durationSecs == BigInt.zero)
                      ? Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'LIVE',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: Colors.white,
                                height: 1.0,
                              ),
                            ),
                          ),
                        )
                      : Text(
                          formatTrackDuration(track.durationSecs.toInt()),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 13,
                            color: hovered
                                ? palette.textSecondary
                                : palette.textMuted,
                          ),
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
