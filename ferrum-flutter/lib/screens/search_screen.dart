import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

class _GenreSpec {
  const _GenreSpec(this.label, this.color);
  final String label;
  final Color color;
}

const List<_GenreSpec> _kGenres = [
  _GenreSpec('Nhạc Việt', Color(0xFF477D95)),
  _GenreSpec('K-Pop', Color(0xFFE8115B)),
  _GenreSpec('J-Pop & Anime', Color(0xFF8D67AB)),
  _GenreSpec('US/UK Pop', Color(0xFFDC148C)),
  _GenreSpec('Bảng xếp hạng', Color(0xFF7D4CDB)),
  _GenreSpec('Phát hành mới', Color(0xFF608108)),
  _GenreSpec('Hip-Hop & Rap', Color(0xFFBA5D07)),
  _GenreSpec('EDM & Festival', Color(0xFF1E3264)),
  _GenreSpec('Lo-Fi & Chill', Color(0xFF006450)),
  _GenreSpec('Tập trung', Color(0xFF2D46B9)),
  _GenreSpec('Thư giãn', Color(0xFF148A08)),
  _GenreSpec('Lái xe đêm', Color(0xFF1C1C28)),
  _GenreSpec('Gym & Phonk', Color(0xFFC62828)),
  _GenreSpec('R&B & Soul', Color(0xFF8C1932)),
  _GenreSpec('Rock & Indie', Color(0xFFB02897)),
  _GenreSpec('Acoustic', Color(0xFF0D73EC)),
];

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key, required this.controller});

  final FerrumController controller;

  Future<void> _downloadOffline(BuildContext context, TrackItem track) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Đang tải offline "${track.title}"...'),
        duration: const Duration(seconds: 3),
      ),
    );
    await controller.downloadTrackOffline(track);
    if (!context.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(controller.statusNotice ?? 'Đã xử lý tải offline.'),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _addToQueue(BuildContext context, TrackItem track) async {
    await controller.enqueueTrack(track);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            controller.statusNotice ?? 'Đã thêm vào cuối danh sách.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 4, 28, 28),
      children: [
        Row(
          children: [
            Icon(Icons.search_rounded, size: 17, color: p.textSecondary),
            const SizedBox(width: 8),
            Text(
              'Tìm kiếm',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _FilterChip(
              palette: p,
              label: 'Tất cả',
              selected: c.searchFilter == 'all',
              onTap: () => c.setSearchFilter('all'),
            ),
            _FilterChip(
              palette: p,
              label: 'YouTube Stream',
              iconName: 'youtube',
              selected: c.searchFilter == 'youtube',
              onTap: () => c.setSearchFilter('youtube'),
            ),
            _FilterChip(
              palette: p,
              label: 'SoundCloud',
              iconName: 'soundcloud',
              selected: c.searchFilter == 'soundcloud',
              onTap: () => c.setSearchFilter('soundcloud'),
            ),
            _FilterChip(
              palette: p,
              label: 'Audius Hi-Fi',
              iconName: 'audius',
              selected: c.searchFilter == 'audius',
              onTap: () => c.setSearchFilter('audius'),
            ),
            _FilterChip(
              palette: p,
              label: 'Spytify',
              iconName: 'spytify_mark',
              selected: c.searchFilter == 'catalog',
              onTap: () => c.setSearchFilter('catalog'),
            ),
            _FilterChip(
              palette: p,
              label: 'Bộ nhớ máy',
              iconName: 'hard-drive',
              selected: c.searchFilter == 'local',
              onTap: () => c.setSearchFilter('local'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (c.searchQuery.trim().isNotEmpty) ...[
          if (c.searchLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: CircularProgressIndicator(
                  color: p.accent,
                  strokeWidth: 2.5,
                ),
              ),
            )
          else
            SpyTrackTable(
              palette: p,
              tracks: c.searchResults,
              activeTrackId: c.snapshot.trackId,
              favoriteIds: c.favoriteIds,
              emptyMessage: 'Không tìm thấy kết quả phù hợp.',
              onPlay: (track, _) => c.playTrack(track, queue: c.searchResults),
              onToggleFavorite: c.toggleFavorite,
              onDownloadOffline: (t) => _downloadOffline(context, t),
              onAddToQueue: (t) => _addToQueue(context, t),
              onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
            ),
        ] else if (c.searchFilter == 'local') ...[
          SpyTrackTable(
            palette: p,
            tracks: c.localTracks,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage: 'Chưa có bài hát trên máy. Chọn thư mục trong mục Nhạc trên máy để tìm kiếm offline.',
            onPlay: (track, _) => c.playTrack(track, queue: c.localTracks),
            onToggleFavorite: c.toggleFavorite,
            onDownloadOffline: (t) => _downloadOffline(context, t),
            onAddToQueue: (t) => _addToQueue(context, t),
            onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
          ),
        ] else
          _GenreGrid(palette: p, onPick: (genre) => c.search(genre)),
      ],
    );
  }
}

class _GenreGrid extends StatelessWidget {
  const _GenreGrid({required this.palette, required this.onPick});

  final SpyPalette palette;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Duyệt theo thể loại',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
            color: palette.textPrimary,
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900 ? 4 : 3;
            const spacing = 14.0;
            final cardW = (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: _kGenres
                  .map(
                    (genre) => SizedBox(
                      width: cardW,
                      height: 132,
                      child: _GenreCard(
                        genre: genre,
                        onTap: () => onPick(genre.label),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    );
  }
}

class _GenreCard extends StatefulWidget {
  const _GenreCard({required this.genre, required this.onTap});

  final _GenreSpec genre;
  final VoidCallback onTap;

  @override
  State<_GenreCard> createState() => _GenreCardState();
}

class _GenreCardState extends State<_GenreCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final genre = widget.genre;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.028 : 1.0,
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: _hovered ? 0.32 : 0.08),
            ),
            boxShadow: [
              BoxShadow(
                color: genre.color.withValues(alpha: _hovered ? 0.42 : 0.0),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Material(
              color: genre.color,
              child: InkWell(
                onTap: widget.onTap,
                hoverColor: Colors.white.withValues(alpha: 0.06),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withValues(
                                alpha: _hovered ? 0.16 : 0.10,
                              ),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.25),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      top: 14,
                      right: 72,
                      child: Text(
                        genre.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          height: 1.15,
                          letterSpacing: -0.3,
                          color: Colors.white,
                          shadows: [
                            Shadow(
                              color: Color(0x59000000),
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      right: -8,
                      bottom: -8,
                      child: TweenAnimationBuilder<double>(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        tween: Tween<double>(end: _hovered ? 1.0 : 0.0),
                        builder: (context, t, child) {
                          return Transform.rotate(
                            angle: 0.42 - 0.12 * t,
                            child: Transform.scale(
                              scale: 1.0 + 0.08 * t,
                              child: child,
                            ),
                          );
                        },
                        child: SizedBox(
                          width: 86,
                          height: 86,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x73000000),
                                  blurRadius: 22,
                                  offset: Offset(0, 8),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (refArtFor(genre.label) != null)
                                    Image.asset(
                                      refArtFor(genre.label)!,
                                      fit: BoxFit.cover,
                                    )
                                  else
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            Color.lerp(
                                              genre.color,
                                              Colors.white,
                                              0.28,
                                            )!,
                                            Color.lerp(
                                              genre.color,
                                              Colors.black,
                                              0.45,
                                            )!,
                                          ],
                                        ),
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.music_note_rounded,
                                          size: 34,
                                          color: Color(0xCCFFFFFF),
                                        ),
                                      ),
                                    ),
                                  Positioned(
                                    top: 4,
                                    left: 4,
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.65,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 10,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatefulWidget {
  const _FilterChip({
    required this.palette,
    required this.label,
    required this.selected,
    required this.onTap,
    this.iconName,
  });

  final SpyPalette palette;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? iconName;

  @override
  State<_FilterChip> createState() => _FilterChipState();
}

class _FilterChipState extends State<_FilterChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final selected = widget.selected;
    final hovered = _hovered && !selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: hovered ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? (p.isLight ? p.textPrimary : Colors.white)
                  : (hovered
                        ? p.surfaceElevated
                        : (p.isLight
                              ? p.surfaceElevated
                              : const Color(0x991A1A22))),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected
                    ? (p.isLight ? p.textPrimary : Colors.white)
                    : (hovered ? p.accent.withValues(alpha: 0.45) : p.border),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.iconName != null) ...[
                  SpyIcon(
                    widget.iconName!,
                    size: widget.iconName == 'spytify_mark' ? 14 : 13,
                    color: selected
                        ? (p.isLight ? Colors.white : const Color(0xFF09090B))
                        : (hovered ? p.textPrimary : p.textSecondary),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected
                        ? FontWeight.w700
                        : (hovered ? FontWeight.w600 : FontWeight.w500),
                    color: selected
                        ? (p.isLight ? Colors.white : const Color(0xFF09090B))
                        : (hovered ? p.textPrimary : p.textSecondary),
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
