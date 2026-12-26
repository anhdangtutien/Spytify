import 'dart:io';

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
