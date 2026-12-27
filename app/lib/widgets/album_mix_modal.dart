import 'dart:math';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

Future<void> showAlbumMixModal(
  BuildContext context,
  FerrumController controller, {
  required String badgeLabel,
  required String title,
  required String subtitle,
  required String artistName,
  required Color accent,
  String? coverUrl,
  required List<TrackItem> tracks,
}) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.78),
    builder: (ctx) => _AlbumMixDialog(
      controller: controller,
      badgeLabel: badgeLabel,
      title: title,
      subtitle: subtitle,
      artistName: artistName,
      accent: accent,
      coverUrl: coverUrl,
      tracks: tracks,
    ),
  );
}

class _AlbumMixDialog extends StatefulWidget {
  const _AlbumMixDialog({
    required this.controller,
    required this.badgeLabel,
    required this.title,
    required this.subtitle,
    required this.artistName,
    required this.accent,
    required this.tracks,
    this.coverUrl,
  });

  final FerrumController controller;
  final String badgeLabel;
  final String title;
  final String subtitle;
  final String artistName;
  final Color accent;
  final String? coverUrl;
  final List<TrackItem> tracks;

  @override
  State<_AlbumMixDialog> createState() => _AlbumMixDialogState();
}

class _AlbumMixDialogState extends State<_AlbumMixDialog> {
  late List<TrackItem> _tracks;
  bool _hydrating = false;
  bool _savingAlbum = false;

  @override
  void initState() {
    super.initState();
    _tracks = widget.controller.getCachedArtistMix(
      widget.artistName,
      seedTracks: widget.tracks,
    );
    if (widget.controller.rustReady &&
        _tracks.length < 10 &&
        widget.artistName.trim().isNotEmpty) {
      _hydrateMixTracks();
    }
  }

  Future<void> _hydrateMixTracks() async {
    setState(() => _hydrating = true);
    try {
      final hydrated = await widget.controller.fetchArtistMix(
        widget.artistName,
        seedTracks: _tracks,
      );
      if (!mounted) return;
      setState(() {
        _tracks = hydrated;
        _hydrating = false;
      });
    } catch (_) {
      if (mounted) setState(() => _hydrating = false);
    }
  }

  String _formatTotalDuration(List<TrackItem> tracks) {
    var total = 0;
    for (final t in tracks) {
      total += t.durationSecs.toInt();
    }
    final hours = total ~/ 3600;
    final mins = (total % 3600) ~/ 60;
    if (hours > 0) return tr('$hours giờ $mins phút', '$hours h $mins min');
    return tr('$mins phút', '$mins min');
  }

  Future<void> _saveAsAlbum() async {
    if (_savingAlbum || _tracks.isEmpty) return;
    setState(() => _savingAlbum = true);
    final c = widget.controller;
    try {
      await c.createAlbum(widget.title);
      final albumId = c.selectedAlbumId;
      if (albumId != null) {
        for (final t in _tracks) {
          await c.addTrackToAlbum(albumId, t);
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Đã lưu "${widget.title}" (${_tracks.length} bài) vào Album của bạn.',
              'Saved "${widget.title}" (${_tracks.length} songs) to your albums.',
            ),
            style: const TextStyle(fontSize: 14),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingAlbum = false);
    }
  }

  void _playAll({bool shuffle = false}) {
    if (_tracks.isEmpty) return;
    final list = List<TrackItem>.from(_tracks);
    if (shuffle) {
      list.shuffle(Random());
    }
    widget.controller.playTrack(list.first, queue: list);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final activeId = c.snapshot.trackId;
        final tracks = _tracks;

        final modalBody = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780, maxHeight: 700),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 176,
                            height: 176,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(color: p.border),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                SpyCoverImage(
                                  url: widget.coverUrl,
                                  assetPath:
                                      refArtFor(widget.artistName) ??
                                      refArtFor(widget.title),
                                  fallback: Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          widget.accent.withValues(alpha: 0.72),
                                          Color.lerp(
                                            widget.accent,
                                            Colors.black,
                                            0.72,
                                          )!,
                                        ],
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      widget.artistName.isEmpty
                                          ? 'S'
                                          : widget.artistName
                                                .substring(0, 1)
                                                .toUpperCase(),
                                      style: const TextStyle(
                                        fontSize: 36,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 8,
                                  left: 8,
                                  child: Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      color: widget.accent,
                                      shape: BoxShape.circle,
                                    ),
                                    alignment: Alignment.center,
                                    child: const SpyIcon(
                                      'spytify_mark',
                                      size: 11,
                                      color: Color(0xFF09090D),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 6,
                                  right: 6,
                                  bottom: 8,
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 4,
                                        height: 18,
                                        color: widget.accent,
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Container(
                                          height: 18,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                          ),
                                          color: widget.accent,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            widget.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF09090D),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        widget.badgeLabel.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.0,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: tr('Đóng', 'Close'),
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                      style: IconButton.styleFrom(
                                        minimumSize: const Size(28, 28),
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
                                const SizedBox(height: 2),
                                Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.5,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: p.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        tr(
                                          '${widget.artistName}  ·  ${tracks.length} bài hát  ·  ${_formatTotalDuration(tracks)}',
                                          '${widget.artistName}  ·  ${tracks.length} songs  ·  ${_formatTotalDuration(tracks)}',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ),
                                    if (_hydrating) ...[
                                      const SizedBox(width: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.accent.withValues(
                                            alpha: 0.14,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox(
                                              width: 10,
                                              height: 10,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 1.6,
                                                color: p.accent,
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              tr(
                                                'Đang gợi ý thêm bài hát...',
                                                'Finding more songs...',
                                              ),
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: p.accent,
                                              ),
                                            ),
                                          ],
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
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          _HoverScaleButton(
                            scale: 1.05,
                            child: FilledButton.icon(
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => _playAll(),
                              style: FilledButton.styleFrom(
                                backgroundColor: p.accent,
                                foregroundColor: p.onAccent,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                              ),
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 17,
                              ),
                              label: Text(
                                tr('Phát Album Mix', 'Play mix'),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: tracks.isEmpty
                                ? null
                                : () => _playAll(shuffle: true),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.textPrimary,
                              side: BorderSide(color: p.border),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                            ),
                            icon: const Icon(Icons.shuffle_rounded, size: 15),
                            label: Text(
                              tr('Xáo trộn', 'Shuffle'),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: tracks.isEmpty || _savingAlbum
                                ? null
                                : _saveAsAlbum,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.textPrimary,
                              side: BorderSide(color: p.border),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                            ),
                            icon: const Icon(
                              Icons.create_new_folder_outlined,
                              size: 15,
                            ),
                            label: Text(
                              tr('Thêm vào Album', 'Add to album'),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 34,
                        child: Text(
                          '#',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          tr('TIÊU ĐỀ', 'TITLE'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.schedule_rounded,
                        size: 14,
                        color: p.textMuted,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.border),
                Expanded(
                  child: tracks.isEmpty
                      ? Center(
                          child: Text(
                            tr(
                              'Chưa có bài hát trong tuyển tập này.',
                              'No songs in this collection yet.',
                            ),
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textSecondary,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                          itemCount: tracks.length,
                          itemBuilder: (context, idx) {
                            final track = tracks[idx];
                            final playing = track.id == activeId;
                            return InkWell(
                              onTap: () => c.playTrack(track, queue: tracks),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: playing
                                      ? p.accent.withValues(alpha: 0.12)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 32,
                                      child: Text(
                                        (idx + 1).toString().padLeft(2, '0'),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: playing
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: playing
                                              ? p.accent
                                              : p.textMuted,
                                        ),
                                      ),
                                    ),
                                    buildTrackArtwork(
                                      url: track.coverArt,
                                      palette: p,
                                      size: 36,
                                      radius: 8,
                                      active: playing,
                                    ),
                                    const SizedBox(width: 12),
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
                                              fontWeight: FontWeight.w700,
                                              color: playing
                                                  ? p.accent
                                                  : p.textPrimary,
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
                                    const SizedBox(width: 12),
                                    Text(
                                      formatTrackDuration(
                                        track.durationSecs.toInt(),
                                      ),
                                      style: TextStyle(
                                        fontSize: 14,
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
              ],
            ),
        );

        if (p.isLiquidGlass) {
          return Dialog(
            backgroundColor: Colors.transparent,
            child: SpyGlass(
              palette: p,
              blurEnabled: !c.profile.lowPowerEffects,
              radius: 28,
              rim: 6,
              child: Material(type: MaterialType.transparency, child: modalBody),
            ),
          );
        }

        return Dialog(
          backgroundColor: p.dialogSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: p.borderStrong),
          ),
          child: modalBody,
        );
      },
    );
  }
}

class _HoverScaleButton extends StatefulWidget {
  const _HoverScaleButton({required this.child, this.scale = 1.05});

  final Widget child;
  final double scale;

  @override
  State<_HoverScaleButton> createState() => _HoverScaleButtonState();
}

class _HoverScaleButtonState extends State<_HoverScaleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
