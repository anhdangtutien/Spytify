import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/screens/catalog_screen.dart'
    show trackInCatalogAlbum;
import 'package:spytify_ferrum/src/rust/artist_albums.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_mix_modal.dart';
import 'package:spytify_ferrum/widgets/artist_albums_modal.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';

const List<String> _kGenres = [
  'Nhạc Việt',
  'K-Pop',
  'J-Pop & Anime',
  'US/UK Pop',
  'Bảng xếp hạng',
  'Phát hành mới',
  'Hip-Hop & Rap',
  'EDM & Festival',
  'Lo-Fi & Chill',
  'Tập trung',
  'Thư giãn',
  'Lái xe đêm',
  'Gym & Phonk',
  'R&B & Soul',
  'Rock & Indie',
  'Acoustic',
];

const Map<String, String> _kGenreMainstreamQueries = {
  'Nhạc Việt': 'Sơn Tùng M-TP HIEUTHUHAI Wren Evans V-Pop hits official',
  'K-Pop': 'BLACKPINK NewJeans aespa Jungkook K-Pop hits official',
  'J-Pop & Anime': 'YOASOBI Kenshi Yonezu Fujii Kaze J-Pop hits official',
  'US/UK Pop': 'The Weeknd Billie Eilish Bruno Mars Taylor Swift hits official',
  'Bảng xếp hạng': 'Billboard Hot 100 top hits 2025 2026 official audio',
  'Phát hành mới':
      'new pop hits 2025 2026 Sabrina Carpenter Billie Eilish official',
  'Hip-Hop & Rap':
      'Kendrick Lamar Travis Scott Drake Metro Boomin hits official',
  'EDM & Festival': 'Calvin Harris Avicii Martin Garrix David Guetta EDM hits',
  'Lo-Fi & Chill': 'Lofi Girl Joji Keshi chill beats official',
  'Tập trung': 'Hans Zimmer Ludovico Einaudi instrumental focus music',
  'Thư giãn': 'Lauv Keshi Cigarettes After Sex chill pop official',
  'Lái xe đêm': 'Kavinsky The Weeknd Daft Punk synthwave night drive hits',
  'Gym & Phonk': 'Eminem Playboi Carti Kordhell phonk workout hits',
  'R&B & Soul': 'SZA Frank Ocean Daniel Caesar The Weeknd R&B hits',
  'Rock & Indie': 'Arctic Monkeys Coldplay The Neighbourhood Tame Impala hits',
  'Acoustic': 'Ed Sheeran John Mayer Laufey acoustic hits official',
};

const Map<String, String> _kEnglishLabels = {
  'Nhạc Việt': 'V-Pop',
  'Bảng xếp hạng': 'Charts',
  'Phát hành mới': 'New releases',
  'Tập trung': 'Focus',
  'Thư giãn': 'Relax',
  'Lái xe đêm': 'Night drive',
  'Tất cả': 'All',
  'Trên máy': 'On device',
};

String _localized(String label) => tr(label, _kEnglishLabels[label] ?? label);

const List<(String, String)> _kSources = [
  ('all', 'Tất cả'),
  ('youtube', 'YouTube'),
  ('soundcloud', 'SoundCloud'),
  ('audius', 'Audius'),
  ('catalog', 'Spytify'),
  ('local', 'Trên máy'),
];

const ColorFilter _kGreyscale = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
]);

class SearchScreen extends StatelessWidget {
  const SearchScreen({
    super.key,
    required this.controller,
    this.compact = false,
  });

  final FerrumController controller;

  /// Bố cục điện thoại, có ô nhập riêng vì không có thanh trên.
  final bool compact;

  void _play(TrackItem track) {
    final c = controller;
    if (c.searchQuery.isEmpty) {
      c.playTrack(track, queue: c.localTracks);
    } else {
      c.playTrackFromSearch(track, searchPool: c.searchResults);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter = compact ? 16.0 : 0.0;
    final body = _buildBody(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, compact ? 0 : 18, gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (compact) ...[
            const SizedBox(height: 8),
            Text(
              tr('Tìm kiếm', 'Search'),
              style: spyDisplayStyle(controller.palette, size: 40),
            ),
            const SizedBox(height: 10),
            _SearchField(controller: controller),
            const SizedBox(height: 10),
          ],
          _buildSources(),
          SizedBox(height: compact ? 14 : 22),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildSources() {
    final p = controller.palette;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (id, label) in _kSources)
          SpyChoicePill(
            palette: p,
            label: _localized(label),
            selected: controller.searchFilter == id,
            onTap: () => controller.setSearchFilter(id),
          ),
      ],
    );
    final scroller = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: row,
    );
    if (compact) return scroller;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(25),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: scroller,
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final c = controller;
    final p = c.palette;
    if (c.searchQuery.isEmpty) {
      if (c.searchFilter != 'local') {
        return _GenreGrid(controller: c, compact: compact);
      }
      return c.localTracks.isEmpty
          ? _Message(
              palette: p,
              title: tr('Chưa có bài hát trên máy', 'No songs on this device'),
              detail: tr(
                'Chọn thư mục trong mục Nhạc trên máy để tìm cả khi không có mạng.',
                'Pick a folder in Local music to search it offline too.',
              ),
              action: SpyPillButton(
                palette: p,
                label: tr('Mở Nhạc trên máy', 'Open Local music'),
                onTap: () => c.setLibraryTab(2),
              ),
            )
          : _buildList(context, c.localTracks);
    }
    if (c.searchLoading) {
      return Center(
        child: CircularProgressIndicator(
          color: p.accent,
          semanticsLabel: tr('Đang tìm', 'Searching'),
        ),
      );
    }
    final results = c.searchResults;
    final hasAlbumSection =
        c.searchAlbums.isNotEmpty ||
        c.searchAlbumsLoading ||
        (c.searchAlbumsFailed && results.isNotEmpty);
    if (results.isEmpty && !hasAlbumSection) {
      final notice = c.statusNotice;
      final failed = c.searchTracksFailed || c.searchAlbumsFailed;
      return _Message(
        palette: p,
        title: tr('Chưa bắt được sóng', 'No signal found'),
        detail: c.searchTracksFailed && notice != null
            ? notice
            : c.searchAlbumsFailed
            ? tr(
                'Không tải được kết quả tìm kiếm. Kiểm tra mạng rồi thử lại.',
                "Couldn't load search results. Check your connection and try again.",
              )
            : notice != null && notice.startsWith(tr('Lỗi', 'Error'))
            ? notice
            : tr(
                'Không có bài nào khớp với “${c.searchQuery}”. Thử tên khác ngắn hơn.',
                'Nothing matches “${c.searchQuery}”. Try a shorter name.',
              ),
        action: failed
            ? SpyPillButton(
                palette: p,
                label: tr('Thử lại', 'Try again'),
                onTap: () =>
                    c.search(c.searchQuery, withAlbums: c.lastSearchWithAlbums),
              )
            : c.searchFilter == 'all'
            ? null
            : SpyPillButton(
                palette: p,
                label: tr('Tìm ở mọi nguồn', 'Search every source'),
                onTap: () => c.setSearchFilter('all'),
              ),
      );
    }

    final artists = _extractSearchArtists(
      c.searchQuery,
      results,
      famous: c.searchTopAlbum?.artist,
      listeners: c.searchArtistListeners,
    );
    final artistStrip = artists.isEmpty
        ? null
        : _SearchArtistsStrip(
            controller: c,
            artists: artists,
            compact: compact,
            onOpenArtist: (artist) => _openArtistSongs(context, artist),
          );
    final albumStrip = hasAlbumSection
        ? _SearchAlbumsStrip(
            controller: c,
            compact: compact,
            onOpenAlbum: (album) => _openSearchAlbum(context, album),
            onSeeAll: c.searchAlbumArtist == null
                ? null
                : () => showArtistAlbumsModal(
                    context,
                    c,
                    artist: c.searchAlbumArtist!,
                    onOpenAlbum: (album) => _openSearchAlbum(context, album),
                  ),
          )
        : null;

    if (results.isEmpty) {
      return SingleChildScrollView(
        padding: EdgeInsets.only(
          right: compact ? 0 : 16,
          bottom: 24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            albumStrip!,
            const SizedBox(height: 18),
            if (c.searchTracksFailed)
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    c.statusNotice ??
                        tr('Không tải được bài hát.', "Couldn't load songs."),
                    style: TextStyle(fontSize: 14.5, color: p.textSecondary),
                  ),
                  SpyPillButton(
                    palette: p,
                    label: tr('Thử lại', 'Try again'),
                    height: 40,
                    onTap: () => c.search(
                      c.searchQuery,
                      withAlbums: c.lastSearchWithAlbums,
                    ),
                  ),
                ],
              )
            else
              Text(
                tr(
                  'Không có bài nào khớp với “${c.searchQuery}”.',
                  'No songs match “${c.searchQuery}”.',
                ),
                style: TextStyle(fontSize: 14.5, color: p.textSecondary),
              ),
          ],
        ),
      );
    }

    final rightHeader = (artistStrip == null && albumStrip == null)
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ?artistStrip,
              if (artistStrip != null && albumStrip != null)
                const SizedBox(height: 18),
              ?albumStrip,
            ],
          );

    final topAlbum = c.searchTopAlbum;
    // Album đứng đầu thì bài hát đầu tiên trở về danh sách.
    final others = topAlbum == null ? results.sublist(1) : results;
    final openTopAlbum = topAlbum == null
        ? null
        : () => _openSearchAlbum(context, topAlbum);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 980) {
          return _buildList(
            context,
            others,
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (artistStrip != null) ...[
                  artistStrip,
                  const SizedBox(height: 18),
                ],
                if (albumStrip != null) ...[
                  albumStrip,
                  const SizedBox(height: 18),
                ],
                _TopResult(
                  controller: c,
                  track: results.first,
                  album: topAlbum,
                  onOpenAlbum: openTopAlbum,
                  coverSize: compact ? 132 : 168,
                  onPlay: () => _play(results.first),
                ),
              ],
            ),
          );
        }
        // Bìa nhường chỗ cho tên bài và nút khi cửa sổ thấp.
        final cover = (box.maxHeight - 210).clamp(180.0, 336.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 340,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(left: 4),
                child: _TopResult(
                  controller: c,
                  track: results.first,
                  album: topAlbum,
                  onOpenAlbum: openTopAlbum,
                  coverSize: cover,
                  stacked: true,
                  onPlay: () => _play(results.first),
                ),
              ),
            ),
            const SizedBox(width: 40),
            Expanded(child: _buildList(context, others, header: rightHeader)),
          ],
        );
      },
    );
  }

  void _openSearchAlbum(BuildContext context, AlbumHitDto album) {
    final c = controller;
    final subtitle = [
      if (album.artist.trim().isNotEmpty) album.artist.trim(),
      if (album.year != null) '${album.year}',
    ].join(', ');
    final badge = switch (album.kind) {
      AlbumKind.ep => 'EP',
      AlbumKind.single => tr('Đĩa đơn', 'Single'),
      AlbumKind.album => 'Album',
    };

    if (FerrumController.isCatalogAlbumHit(album)) {
      final rawId = FerrumController.catalogAlbumId(album);
      final overview = c.catalogOverview;
      final catAlbum = overview?.albums.where((a) => a.id == rawId).firstOrNull;
      final tracks = (overview != null && catAlbum != null)
          ? overview.tracks
                .where((t) => trackInCatalogAlbum(t, catAlbum))
                .toList()
          : const <TrackItem>[];
      showAlbumMixModal(
        context,
        c,
        badgeLabel: badge,
        title: album.title,
        subtitle: subtitle,
        artistName: album.artist,
        coverUrl: album.coverArt,
        tracks: tracks,
        fixedTracks: true,
      );
      return;
    }

    final url = 'https://music.youtube.com/browse/${album.id}';
    showAlbumMixModal(
      context,
      c,
      badgeLabel: badge,
      title: album.title,
      subtitle: subtitle,
      artistName: album.artist,
      coverUrl: album.coverArt,
      fixedTracks: true,
      load: () async {
        final res = await c.readExternalPlaylist(url);
        return (tracks: res.tracks, total: res.total);
      },
      onSave: () async {
        await c.importPlaylistUrl(url, name: album.title);
      },
      saveLabel: tr('Lưu vào thư viện', 'Save to library'),
    );
  }

  void _openArtistSongs(BuildContext context, _SearchArtist artist) {
    final c = controller;
    final lower = artist.name.toLowerCase();
    final extraSeeds = [
      ...artist.tracks,
      for (final t in [
        ...c.favorites,
        ...c.realArtistHistory,
        ...c.localTracks,
      ])
        if (t.artist.toLowerCase().contains(lower)) t,
    ];
    final seeds = FerrumController.dedupeWaveMixTracks(
      extraSeeds,
      limit: FerrumController.mixSize,
    );
    showAlbumMixModal(
      context,
      c,
      badgeLabel: tr('Nghệ sĩ', 'Artist'),
      title: artist.name,
      subtitle: tr(
        'Tổng hợp các bài hát của ${artist.name}',
        'Songs by ${artist.name}',
      ),
      artistName: artist.name,
      coverUrl: artist.coverUrl,
      tracks: seeds,
    );
  }

  Widget _buildList(
    BuildContext context,
    List<TrackItem> tracks, {
    Widget? header,
  }) {
    final p = controller.palette;
    final browsing = controller.searchQuery.isEmpty;
    return ListView.builder(
      padding: EdgeInsets.only(
        right: compact ? 0 : 16,
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: tracks.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ?header,
              if (header != null) const SizedBox(height: 22),
              if (tracks.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        browsing
                            ? tr('Nhạc trên máy', 'Local music')
                            : tr('Các bài khác', 'More songs'),
                        style: spyDisplayStyle(p, size: compact ? 26 : 30),
                      ),
                    ),
                    Text(
                      tr('${tracks.length} bài', '${tracks.length} songs'),
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ],
                ),
              const SizedBox(height: 4),
            ],
          );
        }
        final track = tracks[index - 1];
        return SpyTrackRow(
          controller: controller,
          track: track,
          number: index,
          compact: compact,
          onPlay: () => _play(track),
        );
      },
    );
  }
}

/// Ô nhập kính trên điện thoại, đồng bộ với từ khóa đang tìm.
class _SearchField extends StatefulWidget {
  const _SearchField({required this.controller});

  final FerrumController controller;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final TextEditingController _text;
  late String _syncedQuery;

  @override
  void initState() {
    super.initState();
    _syncedQuery = widget.controller.searchQuery;
    _text = TextEditingController(text: _syncedQuery);
  }

  @override
  void didUpdateWidget(covariant _SearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.controller.searchQuery;
    if (query == _syncedQuery) return;
    _syncedQuery = query;
    if (_text.text.trim() != query) _text.text = query;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _clear() {
    _text.clear();
    widget.controller.search('');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    return SizedBox(
      height: 56,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: 28,
        rim: 6,
        child: Row(
          children: [
            const SizedBox(width: 14),
            Icon(Icons.search_rounded, size: 22, color: p.textPrimary),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _text,
                onSubmitted: c.search,
                textInputAction: TextInputAction.search,
                style: TextStyle(fontSize: 16, color: p.textPrimary),
                decoration: InputDecoration.collapsed(
                  hintText: tr('Tìm bài hát, nghệ sĩ', 'Search songs, artists'),
                  hintStyle: TextStyle(fontSize: 16, color: p.textSecondary),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: _text,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox(width: 14)
                  : IconButton(
                      tooltip: tr('Xóa từ khóa', 'Clear search'),
                      onPressed: _clear,
                      iconSize: 20,
                      color: p.textPrimary,
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kết quả khớp nhất, xếp dọc bên trái danh sách hoặc nằm ngang phía trên.
class _TopResult extends StatelessWidget {
  const _TopResult({
    required this.controller,
    required this.track,
    required this.coverSize,
    required this.onPlay,
    this.album,
    this.onOpenAlbum,
    this.stacked = false,
  });

  final FerrumController controller;
  final TrackItem track;

  /// Có thì hiện album này thay cho [track].
  final AlbumHitDto? album;
  final VoidCallback? onOpenAlbum;
  final double coverSize;
  final VoidCallback onPlay;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final album = this.album;
    final title = album?.title ?? track.title;
    final subtitle = album == null
        ? '${track.artist}, ${trackSourceName(track.source)}'
        : [
            'Album',
            if (album.artist.isNotEmpty) album.artist,
            if (album.year != null) '${album.year}',
          ].join(', ');
    final cover = SizedBox.square(
      dimension: coverSize,
      child: SpyArt(
        palette: p,
        url: album == null ? track.coverArt : album.coverArt,
        label: title,
        radius: stacked ? 36 : 28,
      ),
    );
    // Tên dài thì chữ nhỏ lại để vẫn đọc được gần hết.
    final long = title.length > 18;
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: spyDisplayStyle(
            p,
            size: stacked ? (long ? 32 : 48) : (long ? 24 : 32),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: stacked ? 17 : 15, color: p.textSecondary),
        ),
        SizedBox(height: stacked ? 18 : 10),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            SpyPillButton(
              palette: p,
              label: album == null
                  ? tr('Phát', 'Play')
                  : tr('Mở album', 'Open album'),
              icon: album == null
                  ? Icons.play_arrow_rounded
                  : Icons.album_rounded,
              primary: true,
              height: stacked ? 52 : 46,
              onTap: album == null ? onPlay : onOpenAlbum,
            ),
            if (stacked && album == null)
              SpyPillButton(
                palette: p,
                label: tr('Vào hàng chờ', 'Add to queue'),
                icon: Icons.queue_music_rounded,
                height: 52,
                onTap: () => enqueueWithNotice(context, controller, track),
              ),
          ],
        ),
      ],
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [cover, const SizedBox(height: 18), info],
      );
    }
    return Row(
      children: [
        cover,
        const SizedBox(width: 16),
        Expanded(child: info),
      ],
    );
  }
}

class _GenreGrid extends StatelessWidget {
  const _GenreGrid({required this.controller, required this.compact});

  final FerrumController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = compact ? 2 : (box.maxWidth >= 900 ? 4 : 3);
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(left: compact ? 0 : 4, bottom: 14),
                child: Text(
                  tr('Hôm nay dò kênh nào', 'Pick a channel for today'),
                  style: spyDisplayStyle(
                    controller.palette,
                    size: compact ? 26 : 40,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.only(
                right: compact ? 0 : 16,
                bottom: 24 + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: compact ? 10 : 14,
                  crossAxisSpacing: compact ? 10 : 14,
                  mainAxisExtent: compact ? 112 : 132,
                ),
                itemCount: _kGenres.length,
                itemBuilder: (context, index) => _GenreTile(
                  palette: controller.palette,
                  genre: _kGenres[index],
                  label: _localized(_kGenres[index]),
                  compact: compact,
                  onTap: () {
                    final genre = _kGenres[index];
                    controller.search(
                      _kGenreMainstreamQueries[genre] ?? genre,
                      withAlbums: false,
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GenreTile extends StatefulWidget {
  const _GenreTile({
    required this.palette,
    required this.genre,
    required this.label,
    required this.compact,
    required this.onTap,
  });

  final SpyPalette palette;

  /// Tên gốc, dùng để tìm ảnh nền.
  final String genre;
  final String label;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_GenreTile> createState() => _GenreTileState();
}

class _GenreTileState extends State<_GenreTile> {
  bool _lit = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final art = refArtFor(widget.genre);
    return Semantics(
      button: true,
      child: Material(
        color: p.isLight ? const Color(0xFFEDEDED) : const Color(0xFF161616),
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _lit = value),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (art != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: 0.62,
                    heightFactor: 1,
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => const LinearGradient(
                        colors: [Color(0x00000000), Color(0xFF000000)],
                        stops: [0, 0.75],
                      ).createShader(rect),
                      child: ColorFiltered(
                        colorFilter: _kGreyscale,
                        child: AnimatedOpacity(
                          opacity: _lit ? 0.95 : 0.6,
                          duration: const Duration(milliseconds: 160),
                          child: Image.asset(
                            art,
                            fit: BoxFit.cover,
                            cacheWidth: 512,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: FractionallySizedBox(
                    widthFactor: 0.72,
                    alignment: Alignment.bottomLeft,
                    child: Text(
                      widget.label,
                      maxLines: 2,
                      style: spyDisplayStyle(p, size: widget.compact ? 21 : 26),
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

class _Message extends StatelessWidget {
  const _Message({
    required this.palette,
    required this.title,
    required this.detail,
    this.action,
  });

  final SpyPalette palette;
  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: const Alignment(0, -0.3),
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: spyDisplayStyle(palette, size: 36),
              ),
              const SizedBox(height: 8),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.45,
                  color: palette.textSecondary,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 18), action!],
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchArtist {
  const _SearchArtist({
    required this.name,
    required this.tracks,
    required this.coverUrl,
    required this.score,
  });

  final String name;
  final List<TrackItem> tracks;
  final String? coverUrl;
  final int score;
}

final RegExp _kArtistSuffixRe = RegExp(
  r'\s*(?:-\s*topic|official(?:\s+channel|\s+music|\s+video)?|vevo|records|entertainment|music)\s*$',
  caseSensitive: false,
);
final RegExp _kArtistSplitRe = RegExp(
  r'\s*(?:,|&|•|·|\bfeat\.?\b|\bft\.?\b|\bx\b)\s*',
  caseSensitive: false,
);

String _cleanSearchArtistName(String raw) {
  var name = raw.trim();
  while (_kArtistSuffixRe.hasMatch(name)) {
    final next = name.replaceAll(_kArtistSuffixRe, '').trim();
    if (next.isEmpty || next == name) break;
    name = next;
  }
  return name.trim();
}

final RegExp _kObscureChannelRe = RegExp(
  r'\b(lyrics?|vietsub|sub|reverb|slowed|sped\s*up|nightcore|karaoke|instrumental|8d|mashup|edit|fan|reupload|playlist|mixes?)\b',
  caseSensitive: false,
);

bool _hasVietnameseLetters(String text) {
  for (final code in text.toLowerCase().runes) {
    if (code == 0x0103 || // ă
        code == 0x0111 || // đ
        code == 0x0129 || // ĩ
        code == 0x0169 || // ũ
        code == 0x01a1 || // ơ
        code == 0x01b0 || // ư
        (code >= 0x1ea0 && code <= 0x1ef9)) {
      return true;
    }
  }
  return false;
}

List<_SearchArtist> _extractSearchArtists(
  String query,
  List<TrackItem> results, {
  String? famous,
  Map<String, int> listeners = const {},
}) {
  final famousKey = famous?.trim().toLowerCase();
  final q = query.trim().toLowerCase();
  if (q.isEmpty || results.isEmpty) return const [];

  final byKey =
      <
        String,
        ({String display, List<TrackItem> tracks, String? cover, int firstRank})
      >{};
  for (var i = 0; i < results.length; i++) {
    final track = results[i];
    final rawArtist = track.artist.trim();
    if (rawArtist.isEmpty) continue;
    final parts = rawArtist
        .split(_kArtistSplitRe)
        .map(_cleanSearchArtistName)
        .where((s) => s.length >= 2)
        .toList();
    if (parts.isEmpty) continue;
    final picked = <String>[parts.first];
    for (final p in parts.skip(1)) {
      final low = p.toLowerCase();
      if (low.contains(q) || q.contains(low)) {
        picked.add(p);
      }
    }
    for (final name in picked) {
      final key = name.toLowerCase();
      if (key == 'unknown' ||
          key == 'unknown artist' ||
          key == 'various artists' ||
          _kObscureChannelRe.hasMatch(key)) {
        continue;
      }
      final existing = byKey[key];
      final cover =
          (track.coverArt != null && track.coverArt!.trim().isNotEmpty)
          ? track.coverArt
          : null;
      if (existing == null) {
        byKey[key] = (
          display: name,
          tracks: [track],
          cover: cover,
          firstRank: i,
        );
      } else {
        if (!existing.tracks.any((t) => t.id == track.id)) {
          existing.tracks.add(track);
        }
        if (existing.cover == null && cover != null) {
          byKey[key] = (
            display: existing.display,
            tracks: existing.tracks,
            cover: cover,
            firstRank: existing.firstRank,
          );
        }
      }
    }
  }

  bool matchesQuery(String key) =>
      key == q || key.contains(q) || q.contains(key);

  final hasStrong = byKey.entries.any(
    (e) => matchesQuery(e.key) || e.value.tracks.length >= 2,
  );
  final hasFamousListeners = byKey.keys.any((k) => (listeners[k] ?? 0) >= 30);

  final out = <_SearchArtist>[];
  for (final entry in byKey.entries) {
    final key = entry.key;
    final info = entry.value;
    final matched = matchesQuery(key);
    final isFamous = key == famousKey;
    final count = listeners[key] ?? 0;
    // Khi đã có nghệ sĩ nổi bật/khớp từ khóa, lọc bỏ các kênh lẻ 1 bài không liên quan.
    if (hasStrong && !matched && !isFamous && info.tracks.length < 2) continue;
    // Khi có nghệ sĩ nổi trong bảng (>= 30 người nghe), ẩn kênh lạ 0 người nghe, không khớp,
    // không có chữ tiếng Việt và có dưới 3 bài.
    if (hasFamousListeners &&
        count == 0 &&
        !matched &&
        !isFamous &&
        !_hasVietnameseLetters(info.display) &&
        info.tracks.length < 3) {
      continue;
    }

    var score = info.tracks.length * 16;
    if (isFamous) score += 300;
    if (count > 0) {
      score += math.min(160, (40 * math.log(1 + count) / math.ln10).round());
    }
    if (key == q) {
      score += 220;
    } else if (key.startsWith(q) || q.startsWith(key)) {
      score += 120;
    } else if (matched) {
      score += 75;
    }
    score += (24 - info.firstRank).clamp(0, 24);
    if (info.cover != null) score += 14;

    out.add(
      _SearchArtist(
        name: info.display,
        tracks: info.tracks,
        coverUrl: info.cover,
        score: score,
      ),
    );
  }
  out.sort((a, b) => b.score.compareTo(a.score));
  return out.take(6).toList();
}

class _SearchArtistsStrip extends StatelessWidget {
  const _SearchArtistsStrip({
    required this.controller,
    required this.artists,
    required this.compact,
    required this.onOpenArtist,
  });

  final FerrumController controller;
  final List<_SearchArtist> artists;
  final bool compact;
  final ValueChanged<_SearchArtist> onOpenArtist;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final avatarSize = compact ? 92.0 : 108.0;
    final itemWidth = compact ? 104.0 : 122.0;
    // Phần chữ dưới ảnh cao theo cỡ chữ hệ thống, để chữ to không bị tràn.
    final scaler = MediaQuery.textScalerOf(context);
    final labelHeight = math.max(
      52.0,
      (10 + (scaler.scale(13.5) + scaler.scale(11.5)) * 1.45).ceilToDouble(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Nghệ sĩ', 'Artists'),
          style: spyDisplayStyle(p, size: compact ? 24 : 28),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: avatarSize + labelHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: artists.length,
            separatorBuilder: (_, _) => SizedBox(width: compact ? 14 : 18),
            itemBuilder: (context, index) {
              final artist = artists[index];
              final initial = artist.name.isNotEmpty
                  ? artist.name[0].toUpperCase()
                  : 'A';
              return SizedBox(
                width: itemWidth,
                child: InkWell(
                  onTap: () => onOpenArtist(artist),
                  borderRadius: BorderRadius.circular(18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: avatarSize,
                        height: avatarSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: index == 0
                                ? p.accent.withValues(alpha: 0.7)
                                : p.border,
                            width: index == 0 ? 1.8 : 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: SpyCoverImage(
                            url: artist.coverUrl,
                            assetPath: refArtFor(artist.name),
                            fit: BoxFit.cover,
                            fallback: ColoredBox(
                              color: p.surfaceElevated,
                              child: Center(
                                child: Text(
                                  initial,
                                  style: spyDisplayStyle(p, size: 32),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        artist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr(
                          'Nghệ sĩ · ${artist.tracks.length} bài',
                          'Artist · ${artist.tracks.length} songs',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textSecondary,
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
    );
  }
}

class _SearchAlbumsStrip extends StatelessWidget {
  const _SearchAlbumsStrip({
    required this.controller,
    required this.compact,
    required this.onOpenAlbum,
    this.onSeeAll,
  });

  final FerrumController controller;
  final bool compact;
  final ValueChanged<AlbumHitDto> onOpenAlbum;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final albums = c.searchAlbums;
    final coverSize = compact ? 140.0 : 176.0;
    final listHeight = albumCardHeight(context, coverSize);

    final distinctArtists = albums
        .map((a) => a.artist.trim().toLowerCase())
        .where((a) => a.isNotEmpty)
        .toSet();
    final singleArtist = distinctArtists.length <= 1;

    Widget content;
    if (c.searchAlbumsLoading && albums.isEmpty) {
      content = SizedBox(
        key: const Key('search_albums_skeleton'),
        height: listHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 4,
          separatorBuilder: (_, _) => const SizedBox(width: 16),
          itemBuilder: (context, index) => SizedBox(
            width: coverSize,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: coverSize,
                  height: coverSize,
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: coverSize * 0.78,
                  height: 15,
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: coverSize * 0.42,
                  height: 13,
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (c.searchAlbumsFailed && albums.isEmpty) {
      content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: p.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                tr('Không tải được album.', "Couldn't load albums."),
                style: TextStyle(fontSize: 14.5, color: p.textSecondary),
              ),
            ),
            const SizedBox(width: 12),
            SpyPillButton(
              palette: p,
              label: tr('Thử lại', 'Try again'),
              height: 40,
              onTap: c.retrySearchAlbums,
            ),
          ],
        ),
      );
    } else {
      content = SizedBox(
        height: listHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: albums.length,
          separatorBuilder: (_, _) => const SizedBox(width: 16),
          itemBuilder: (context, index) {
            final album = albums[index];
            final subtitle = singleArtist
                ? (album.year != null ? '${album.year}' : '')
                : [
                    if (album.artist.trim().isNotEmpty) album.artist.trim(),
                    if (album.year != null) '${album.year}',
                  ].join(', ');
            return SizedBox(
              width: coverSize,
              child: InkWell(
                onTap: () => onOpenAlbum(album),
                borderRadius: BorderRadius.circular(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox.square(
                      dimension: coverSize,
                      child: SpyArt(
                        palette: p,
                        url: album.coverArt,
                        label: album.title,
                        radius: 20,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      album.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Album', 'Albums'),
                style: spyDisplayStyle(p, size: compact ? 24 : 28),
              ),
            ),
            if (onSeeAll != null)
              TextButton(
                onPressed: onSeeAll,
                style: TextButton.styleFrom(
                  foregroundColor: p.textSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                ),
                child: Text(
                  tr('Xem tất cả', 'See all'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        content,
      ],
    );
  }
}
