import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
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
          if (c.statusNotice != null) ...[
            Text(
              c.statusNotice!,
              style: TextStyle(fontSize: 12, color: p.accent),
            ),
            const SizedBox(height: 8),
          ],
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
              onDownloadOffline: c.downloadTrackOffline,
              onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
            ),
        ] else if (c.searchFilter == 'local') ...[
          SpyTrackTable(
            palette: p,
            tracks: c.localTracks,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage:
                'Chưa có bài hát trên máy. Chọn thư mục trong mục Nhạc trên máy để tìm kiếm offline.',
            onPlay: (track, _) => c.playTrack(track, queue: c.localTracks),
            onToggleFavorite: c.toggleFavorite,
            onDownloadOffline: c.downloadTrackOffline,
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

class _GenreCard extends StatelessWidget {
  const _GenreCard({required this.genre, required this.onTap});

  final _GenreSpec genre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Material(
        color: genre.color,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: 0.10),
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
                child: Transform.rotate(
                  angle: 0.42,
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
                                  color: Colors.black.withValues(alpha: 0.65),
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
    );
  }
}

class _FilterChip extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? (p.isLight ? p.textPrimary : Colors.white)
              : (p.isLight ? p.surfaceElevated : const Color(0x991A1A22)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? (p.isLight ? p.textPrimary : Colors.white)
                : p.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (iconName != null) ...[
              SpyIcon(
                iconName!,
                size: iconName == 'spytify_mark' ? 14 : 13,
                color: selected
                    ? (p.isLight ? Colors.white : const Color(0xFF09090B))
                    : p.textSecondary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? (p.isLight ? Colors.white : const Color(0xFF09090B))
                    : p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
