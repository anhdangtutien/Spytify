import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

class SpyAlbumDetail extends StatefulWidget {
  const SpyAlbumDetail({
    super.key,
    required this.controller,
    required this.title,
    required this.artist,
    required this.tracks,
    required this.onBack,
    this.description = '',
    this.coverLabel,
    this.coverUrl,
    this.coverPath,
    this.overline,
    this.onAddToAlbum,
    this.onEditAlbum,
    this.onAddTrack,
    this.onDownloadAlbum,
    this.onDeleteAlbum,
  });

  final FerrumController controller;
  final String title;
  final String artist;
  final String description;
  final String? coverLabel;
  final String? coverUrl;
  final String? coverPath;
  final List<TrackItem> tracks;
  final VoidCallback onBack;
  final String? overline;
  final ValueChanged<TrackItem>? onAddToAlbum;
  final VoidCallback? onEditAlbum;
  final VoidCallback? onAddTrack;
  final VoidCallback? onDownloadAlbum;
  final VoidCallback? onDeleteAlbum;

  @override
  State<SpyAlbumDetail> createState() => _SpyAlbumDetailState();
}

class _SpyAlbumDetailState extends State<SpyAlbumDetail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _vinylCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  bool _coverHover = false;

  @override
  void initState() {
    super.initState();
    _vinylCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
  }

  @override
  void dispose() {
    _vinylCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String? get _albumAsset =>
      refArtFor(widget.coverLabel) ??
      refArtFor(widget.title) ??
      refArtFor(widget.artist) ??
      (widget.tracks.isEmpty ? null : refArtFor(widget.tracks.first.title)) ??
      (widget.tracks.isEmpty ? null : refArtFor(widget.tracks.first.album));

  Widget _artImage(
    SpyPalette p, {
    String? asset,
    String? url,
    String? filePath,
  }) {
    return SpyCoverImage(
      assetPath: asset,
      url: url,
      filePath: filePath,
      fit: BoxFit.cover,
      fallback: _artFallback(p),
    );
  }

  Widget _artFallback(SpyPalette p) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            p.accent.withValues(alpha: 0.7),
            Color.lerp(p.accent, Colors.black, 0.65)!,
          ],
        ),
      ),
      child: Center(child: SpyIcon('music', size: 44, color: Colors.white70)),
    );
  }

  void _playAlbum() {
    final c = widget.controller;
    final tracks = widget.tracks;
    if (tracks.isEmpty) return;
    final active = tracks.any((t) => t.id == c.snapshot.trackId);
    if (active && c.snapshot.isPlaying) {
      c.togglePause();
      return;
    }
    if (active && !c.snapshot.isPlaying) {
      c.togglePause();
      return;
    }
    c.playTrack(tracks.first, queue: tracks);
  }

  void _shufflePlay() {
    final tracks = [...widget.tracks];
    if (tracks.isEmpty) return;
    tracks.shuffle(math.Random());
    widget.controller.playTrack(tracks.first, queue: tracks);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final tracks = widget.tracks;
    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty
        ? tracks
        : tracks
              .where(
                (t) =>
                    t.title.toLowerCase().contains(q) ||
                    t.artist.toLowerCase().contains(q),
              )
              .toList();
    final totalSecs = tracks.fold<int>(
      0,
      (sum, t) => sum + t.durationSecs.toInt(),
    );
    final minutes = (totalSecs / 60).round();
    final albumAsset = _albumAsset;
    final firstTrackUrl = tracks.isEmpty ? null : tracks.first.coverArt;
    final art = _artImage(
      p,
      asset: albumAsset,
      url: widget.coverUrl ?? firstTrackUrl,
      filePath: widget.coverPath,
    );
    final activeInAlbum =
        tracks.isNotEmpty && tracks.any((t) => t.id == c.snapshot.trackId);
    final isAlbumPlaying = activeInAlbum && c.snapshot.isPlaying;
    final losslessCount = tracks.where(c.isTrackDownloaded).length;

    return Container(
      decoration: BoxDecoration(
        color: p.isGlass ? p.surface.withValues(alpha: 0.55) : p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 340,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Opacity(
                          opacity: p.isLight ? 0.28 : 0.34,
                          child: ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 48,
                              sigmaY: 48,
                            ),
                            child: art,
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                p.surface.withValues(alpha: 0.28),
                                p.surface.withValues(alpha: 0.7),
                                p.surface,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 20, 28, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: widget.onBack,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.arrow_back_rounded,
                                size: 14,
                                color: p.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                tr(
                                  'Quay lại tất cả Album',
                                  'Back to all albums',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          MouseRegion(
                            onEnter: (_) {
                              setState(() => _coverHover = true);
                              _vinylCtrl.repeat();
                            },
                            onExit: (_) {
                              setState(() => _coverHover = false);
                              _vinylCtrl.stop();
                            },
                            child: SizedBox(
                              width: 220,
                              height: 220,
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.center,
                                children: [
                                  AnimatedOpacity(
                                    opacity: _coverHover ? 1 : 0,
                                    duration: const Duration(milliseconds: 200),
                                    child: AnimatedSlide(
                                      offset: _coverHover
                                          ? const Offset(0, -0.3)
                                          : Offset.zero,
                                      duration: const Duration(
                                        milliseconds: 450,
                                      ),
                                      curve: Curves.easeOut,
                                      child: RotationTransition(
                                        turns: _vinylCtrl,
                                        child: Container(
                                          width: 204,
                                          height: 204,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: const Color(0xFF08080C),
                                            border: Border.all(
                                              color: Colors.white24,
                                            ),
                                            boxShadow: const [
                                              BoxShadow(
                                                color: Color(0xE6000000),
                                                blurRadius: 26,
                                                offset: Offset(0, 10),
                                              ),
                                            ],
                                          ),
                                          child: Stack(
                                            alignment: Alignment.center,
                                            children: [
                                              Container(
                                                width: 110,
                                                height: 110,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white24,
                                                  ),
                                                ),
                                                clipBehavior: Clip.antiAlias,
                                                child: art,
                                              ),
                                              Container(
                                                width: 16,
                                                height: 16,
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFF09090C,
                                                  ),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white38,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_coverHover) ...[
                                    Transform.translate(
                                      offset: const Offset(16, -10),
                                      child: Transform.rotate(
                                        angle: 0.08,
                                        child: Container(
                                          width: 204,
                                          height: 204,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF181820),
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: Opacity(
                                            opacity: 0.55,
                                            child: art,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Transform.translate(
                                      offset: const Offset(8, -5),
                                      child: Transform.rotate(
                                        angle: 0.04,
                                        child: Container(
                                          width: 208,
                                          height: 208,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF121219),
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: Opacity(
                                            opacity: 0.75,
                                            child: art,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  AnimatedScale(
                                    scale: _coverHover ? 0.98 : 1,
                                    duration: const Duration(milliseconds: 300),
                                    child: Container(
                                      width: 220,
                                      height: 220,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: Colors.white24,
                                        ),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0xB3000000),
                                            blurRadius: 36,
                                            offset: Offset(0, 16),
                                          ),
                                        ],
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: art,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 32),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  widget.overline ??
                                      tr(
                                        'Album Nghệ sĩ Spytify',
                                        'Spytify Artist album',
                                      ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  widget.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 40,
                                    fontWeight: FontWeight.w900,
                                    height: 1.06,
                                    letterSpacing: -1.2,
                                    color: p.textPrimary,
                                  ),
                                ),
                                if (widget.description.trim().isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    widget.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: p.accent.withValues(alpha: 0.24),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: p.accent.withValues(
                                            alpha: 0.4,
                                          ),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        widget.artist.isEmpty
                                            ? 'S'
                                            : widget.artist
                                                  .substring(0, 1)
                                                  .toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      widget.artist,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    _metaDot(p),
                                    Text(
                                      tr(
                                        '${tracks.length} bài hát',
                                        '${tracks.length} songs',
                                      ),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                    _metaDot(p),
                                    Text(
                                      tr('$minutes phút', '$minutes min'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                    if (losslessCount > 0) ...[
                                      _metaDot(p),
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 14,
                                        color: p.success,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '$losslessCount/${tracks.length}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: p.success,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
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
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 6, 28, 14),
            child: Row(
              children: [
                InkWell(
                  onTap: tracks.isEmpty ? null : _playAlbum,
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: tracks.isEmpty
                          ? p.accent.withValues(alpha: 0.32)
                          : p.accent,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isAlbumPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 26,
                      color: tracks.isEmpty ? p.textSecondary : p.onAccent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: tr('Phát ngẫu nhiên', 'Shuffle play'),
                  onPressed: tracks.isEmpty ? null : _shufflePlay,
                  icon: SpyIcon(
                    'shuffle',
                    size: 19,
                    color: tracks.isEmpty ? p.textMuted : p.textSecondary,
                  ),
                ),
                if (widget.onDownloadAlbum != null) ...[
                  _RoundAction(
                    palette: p,
                    tooltip: tr('Tải xuống album', 'Download album'),
                    icon: Icons.arrow_circle_down_outlined,
                    onTap: widget.onDownloadAlbum!,
                  ),
                  const SizedBox(width: 8),
                ],
                if (widget.onAddTrack != null)
                  _RoundAction(
                    palette: p,
                    tooltip: tr('Thêm bài hát vào album', 'Add songs to album'),
                    icon: Icons.create_new_folder_outlined,
                    onTap: widget.onAddTrack!,
                  ),
                if (widget.onEditAlbum != null) ...[
                  const SizedBox(width: 8),
                  _RoundAction(
                    palette: p,
                    tooltip: tr('Sửa album', 'Edit album'),
                    icon: Icons.edit_outlined,
                    onTap: widget.onEditAlbum!,
                  ),
                ],
                if (widget.onDeleteAlbum != null) ...[
                  const SizedBox(width: 8),
                  _RoundAction(
                    palette: p,
                    tooltip: tr('Xóa album', 'Delete album'),
                    icon: Icons.delete_outline_rounded,
                    onTap: widget.onDeleteAlbum!,
                  ),
                ],
                const Spacer(),
                SizedBox(
                  width: 230,
                  height: 34,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 13, color: p.textPrimary),
                    decoration: InputDecoration(
                      hintText: tr('Tìm trong album...', 'Search in album...'),
                      hintStyle: TextStyle(fontSize: 13, color: p.textMuted),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.all(9),
                        child: SpyIcon('search', size: 13, color: p.textMuted),
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      filled: true,
                      fillColor: p.surfaceElevated.withValues(alpha: 0.45),
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: p.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: p.accent),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: visible.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 34),
                    child: Center(
                      child: Text(
                        tracks.isEmpty
                            ? tr(
                                'Album chưa có bài hát nào.',
                                'This album has no songs yet.',
                              )
                            : tr(
                                'Không tìm thấy bài hát phù hợp.',
                                'No matching songs.',
                              ),
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28,
                              child: Text(
                                '#',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tr('TIÊU ĐỀ', 'TITLE'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.8,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 100,
                              child: Text(
                                tr('NGUỒN', 'SOURCE'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.8,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 110),
                            SizedBox(
                              width: 52,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Icon(
                                  Icons.schedule_rounded,
                                  size: 14,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 88),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Divider(height: 1, color: p.border),
                      const SizedBox(height: 4),
                      for (var i = 0; i < visible.length; i++)
                        _AlbumTrackRow(
                          key: ValueKey('album-track-${visible[i].id}'),
                          index: i,
                          track: visible[i],
                          controller: c,
                          palette: p,
                          albumAsset: albumAsset,
                          albumUrl: widget.coverUrl,
                          albumCoverPath: widget.coverPath,
                          queue: tracks,
                          onAddToAlbum: widget.onAddToAlbum,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _metaDot(SpyPalette p) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 7),
    child: Text('•', style: TextStyle(fontSize: 13, color: p.textMuted)),
  );
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final SpyPalette palette;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
            color: palette.surfaceElevated.withValues(alpha: 0.35),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: palette.textSecondary),
        ),
      ),
    );
  }
}

class _AlbumTrackRow extends StatefulWidget {
  const _AlbumTrackRow({
    super.key,
    required this.index,
    required this.track,
    required this.controller,
    required this.palette,
    required this.albumAsset,
    required this.albumUrl,
    required this.albumCoverPath,
    required this.queue,
    required this.onAddToAlbum,
  });

  final int index;
  final TrackItem track;
  final FerrumController controller;
  final SpyPalette palette;
  final String? albumAsset;
  final String? albumUrl;
  final String? albumCoverPath;
  final List<TrackItem> queue;
  final ValueChanged<TrackItem>? onAddToAlbum;

  @override
  State<_AlbumTrackRow> createState() => _AlbumTrackRowState();
}

class _AlbumTrackRowState extends State<_AlbumTrackRow> {
  bool _hovered = false;

  String _sourceLabel(TrackSource source) => switch (source) {
    TrackSource.youTube => 'YouTube',
    TrackSource.soundCloud => 'SoundCloud',
    TrackSource.audius => 'Audius',
    TrackSource.local => tr('Máy', 'Local'),
    TrackSource.catalog => 'Spytify',
  };

  Widget _thumb() {
    final track = widget.track;
    final trackAsset = refArtFor(track.title) ?? refArtFor(track.album);
    final asset = trackAsset ?? widget.albumAsset;
    final hasUrl =
        track.coverArt != null &&
        (track.coverArt!.startsWith('http://') ||
            track.coverArt!.startsWith('https://'));
    return SpyCoverImage(
      url: track.coverArt,
      assetPath: asset,
      filePath: hasUrl || trackAsset != null ? null : widget.albumCoverPath,
      fit: BoxFit.cover,
      fallback: _fallbackThumb(),
    );
  }

  Widget _fallbackThumb() {
    return Container(
      color: widget.palette.surfaceElevated,
      alignment: Alignment.center,
      child: SpyIcon('music', size: 18, color: widget.palette.textMuted),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final c = widget.controller;
    final track = widget.track;
    final isActive = c.snapshot.trackId == track.id;
    final isPlaying = isActive && c.snapshot.isPlaying;
    final isFav = c.favoriteIds.contains(track.id);
    final isLossless = c.isTrackDownloaded(track);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        margin: const EdgeInsets.only(bottom: 2),
        decoration: BoxDecoration(
          color: isActive
              ? p.accent.withValues(alpha: 0.1)
              : (_hovered
                    ? p.surfaceElevated.withValues(alpha: 0.45)
                    : Colors.transparent),
          borderRadius: BorderRadius.circular(8),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            if (isActive) {
              c.togglePause();
            } else {
              c.playTrack(track, queue: widget.queue);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: isPlaying
                      ? Icon(
                          Icons.graphic_eq_rounded,
                          size: 16,
                          color: p.accent,
                        )
                      : Text(
                          '${widget.index + 1}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: isActive ? p.accent : p.textMuted,
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: p.border.withValues(alpha: 0.4),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: _thumb(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: isActive ? p.accent : p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 100,
                  child: Text(
                    _sourceLabel(track.source),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: p.textSecondary),
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: isLossless
                      ? Row(
                          children: [
                            Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: p.success,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.check_rounded,
                                size: 13,
                                color: p.canvas,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'LOSSLESS',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: p.success,
                              ),
                            ),
                          ],
                        )
                      : (_hovered
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: Tooltip(
                                  message: tr(
                                    'Tải xuống Offline',
                                    'Download for offline',
                                  ),
                                  child: InkWell(
                                    onTap: () => showDownloadOptionsModal(
                                      context,
                                      c,
                                      track,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                    child: Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.arrow_circle_down_outlined,
                                        size: 18,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink()),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    formatTrackDuration(track.durationSecs.toInt()),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 13,
                      color: p.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 82,
                  child: AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: const Duration(milliseconds: 140),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SizedBox(
                          width: 28,
                          height: 28,
                          child: IconButton(
                            tooltip: isFav
                                ? tr('Bỏ yêu thích', 'Unlike')
                                : tr('Yêu thích', 'Like'),
                            padding: EdgeInsets.zero,
                            onPressed: () => c.toggleFavorite(track),
                            icon: SpyIcon(
                              'heart',
                              size: 14,
                              color: isFav ? p.accent : p.textMuted,
                            ),
                          ),
                        ),
                        if (widget.onAddToAlbum != null)
                          SizedBox(
                            width: 28,
                            height: 28,
                            child: IconButton(
                              tooltip: tr('Thêm vào Album', 'Add to album'),
                              padding: EdgeInsets.zero,
                              onPressed: () => widget.onAddToAlbum!(track),
                              icon: Icon(
                                Icons.add_to_queue_rounded,
                                size: 15,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                      ],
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
