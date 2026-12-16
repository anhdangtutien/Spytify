import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

String sourceBadgeText(TrackSource source, {String? album}) {
  return switch (source) {
    TrackSource.youTube => 'YT',
    TrackSource.audius => 'AUDIUS',
    TrackSource.soundCloud => 'SC',
    TrackSource.local => (album != null && album.isNotEmpty && album != 'LOCAL')
        ? album
        : 'LOSSLESS',
    TrackSource.catalog => 'SPY',
  };
}

IconData sourceBadgeIcon(TrackSource source) {
  return switch (source) {
    TrackSource.youTube => Icons.play_arrow_rounded,
    TrackSource.audius => Icons.hexagon_outlined,
    TrackSource.soundCloud => Icons.cloud_outlined,
    TrackSource.local => Icons.album_outlined,
    TrackSource.catalog => Icons.verified_rounded,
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

Widget buildTrackArtwork({
  required String? url,
  required SpyPalette palette,
  double size = 36,
  double radius = 8,
  IconData fallbackIcon = Icons.music_note_rounded,
  bool active = false,
}) {
  final hasUrl =
      url != null &&
      (url.startsWith('http://') || url.startsWith('https://'));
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
  if (!hasUrl) return fallback;
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image.network(
      url,
      width: size,
      height: size,
      fit: BoxFit.cover,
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
    this.emptyMessage = 'Chưa có bài hát nào.',
  });

  final SpyPalette palette;
  final List<TrackItem> tracks;
  final String activeTrackId;
  final Set<String> favoriteIds;
  final void Function(TrackItem track, int index) onPlay;
  final ValueChanged<TrackItem> onToggleFavorite;
  final ValueChanged<TrackItem>? onDownloadOffline;
  final ValueChanged<TrackItem>? onAddToAlbum;
  final String emptyMessage;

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
            emptyMessage,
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
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.textMuted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    'TIÊU ĐỀ',
                    style: TextStyle(
                      fontSize: 10.5,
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
                      'NGHỆ SĨ / ALBUM',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: palette.textMuted,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 104,
                  child: Text(
                    'NGUỒN',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: palette.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 36),
                if (onAddToAlbum != null) const SizedBox(width: 32),
                if (onDownloadOffline != null) const SizedBox(width: 32),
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
          Divider(height: 1, color: palette.border),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tracks.length,
            separatorBuilder: (_, _) => Divider(
              height: 1,
              color: palette.border.withValues(alpha: 0.4),
            ),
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

              return InkWell(
                onTap: () => onPlay(track, index),
                child: Container(
                  color: isPlaying
                      ? palette.accent.withValues(alpha: 0.08)
                      : Colors.transparent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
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
                            : Text(
                                '${index + 1}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.textMuted,
                                ),
                              ),
                      ),
                      Expanded(
                        flex: 4,
                        child: Row(
                          children: [
                            buildTrackArtwork(
                              url: track.coverArt,
                              palette: palette,
                              size: 36,
                              radius: 6,
                              active: isPlaying,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: isPlaying
                                          ? palette.accent
                                          : palette.textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    track.artist,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: palette.textMuted,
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
                            subtitleMeta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 104,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: badgeColor.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(badgeIcon, size: 11, color: badgeColor),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    badgeText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.4,
                                      color: badgeColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (onDownloadOffline != null)
                        SizedBox(
                          width: 32,
                          child: IconButton(
                            tooltip: track.source == TrackSource.local
                                ? 'Đã lưu Offline'
                                : 'Tải Offline',
                            onPressed: track.source == TrackSource.local
                                ? null
                                : () => onDownloadOffline!(track),
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: const Size(28, 28),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              track.source == TrackSource.local
                                  ? Icons.check_rounded
                                  : Icons.download_rounded,
                              size: 15,
                              color: track.source == TrackSource.local
                                  ? palette.success
                                  : palette.textMuted,
                            ),
                          ),
                        ),
                      if (onAddToAlbum != null)
                        SizedBox(
                          width: 32,
                          child: IconButton(
                            tooltip: 'Thêm vào Album',
                            onPressed: () => onAddToAlbum!(track),
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: const Size(28, 28),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              Icons.playlist_add_rounded,
                              size: 16,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                      SizedBox(
                        width: 36,
                        child: IconButton(
                          tooltip: isFav ? 'Bỏ yêu thích' : 'Yêu thích',
                          onPressed: () => onToggleFavorite(track),
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(28, 28),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            isFav
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 15,
                            color: isFav ? palette.accent : palette.textMuted,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 52,
                        child: Text(
                          formatTrackDuration(track.durationSecs.toInt()),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
