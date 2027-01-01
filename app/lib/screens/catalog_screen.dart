import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/catalog.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/artist_dialogs.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/pixel_portrait.dart';
import 'package:spytify_ferrum/widgets/shelf_carousel.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';

/// Một nghệ sĩ cùng những gì họ đã phát hành.
class _Artist {
  const _Artist(this.name, this.albums, this.tracks);

  final String name;
  final List<CatalogAlbumDto> albums;
  final List<TrackItem> tracks;

  /// Danh mục chưa có ảnh riêng của nghệ sĩ nên lấy bìa album đầu tiên có ảnh.
  String? get picture => albums
      .map((a) => a.coverUrl?.trim() ?? '')
      .where((url) => url.isNotEmpty)
      .firstOrNull;
}

bool trackInCatalogAlbum(TrackItem track, CatalogAlbumDto album) =>
    track.album == album.title || track.album == album.id;

/// Bài hát chung ghi nhiều tên nghệ sĩ, nên xét cả album chứa bài đó.
/// Gom nhóm không phân biệt chữ hoa/thường và khoảng trắng thừa để tránh trùng nghệ sĩ.
List<_Artist> _artistsOf(CatalogOverviewDto overview) {
  final albumsByKey = <String, List<CatalogAlbumDto>>{};
  final displayNameByKey = <String, String>{};
  for (final album in overview.albums) {
    final clean = album.artist.trim().replaceAll(RegExp(r'\s+'), ' ');
    final key = clean.toLowerCase();
    displayNameByKey.putIfAbsent(key, () => clean);
    albumsByKey.putIfAbsent(key, () => []).add(album);
  }
  return [
    for (final entry in albumsByKey.entries)
      _Artist(displayNameByKey[entry.key]!, entry.value, [
        for (final track in overview.tracks)
          if (track.artist.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase() ==
                  entry.key ||
              entry.value.any((album) => trackInCatalogAlbum(track, album)))
            track,
      ]),
  ];
}

String _countLabel(int albums, int tracks) => tr(
  '$albums album, $tracks bài',
  '$albums ${albums == 1 ? 'album' : 'albums'}, '
      '$tracks ${tracks == 1 ? 'song' : 'songs'}',
);

/// Trang Spytify Artist: chọn nghệ sĩ, nghe album và bài hát của họ.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({
    super.key,
    required this.controller,
    this.compact = false,
    this.embedded = false,
  });

  final FerrumController controller;

  /// Bố cục điện thoại: các nghệ sĩ nằm trong một dãy ngang phía trên.
  final bool compact;

  /// Nhúng thẳng vào Kho nhạc, dùng chung bảng điều hướng bên trái của Library.
  final bool embedded;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String? _artistName;

  @override
  void initState() {
    super.initState();
    if (widget.controller.catalogOverview == null &&
        !widget.controller.catalogLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.controller.loadCatalog();
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _selectArtist(String? name) {
    setState(() {
      _artistName = name;
      _searchCtrl.clear();
    });
    if (widget.controller.selectedCatalogAlbumId != null) {
      widget.controller.selectCatalogAlbum(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final overview = c.catalogOverview;
    final artists = overview == null ? const <_Artist>[] : _artistsOf(overview);
    final artist = artists.where((a) => a.name == _artistName).firstOrNull;
    final album = overview?.albums
        .where((a) => a.id == c.selectedCatalogAlbumId)
        .firstOrNull;
    final compact = widget.compact;

    final page = album != null
        ? _AlbumPage(
            key: ValueKey('catalog-album-${album.id}'),
            controller: c,
            album: album,
            tracks: [
              for (final track in overview!.tracks)
                if (trackInCatalogAlbum(track, album)) track,
            ],
            compact: compact,
          )
        : _ArtistPage(
            key: ValueKey('catalog-artist-${artist?.name ?? ''}'),
            controller: c,
            artists: artists,
            artist: artist,
            searchCtrl: _searchCtrl,
            compact: compact,
            embedded: widget.embedded,
            onSearch: () => setState(() {}),
            onSelectArtist: _selectArtist,
          );
    if (compact || widget.embedded) return page;
    return Padding(
      padding: const EdgeInsets.only(top: 12, right: ShellMetrics.margin),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 288,
            child: _ArtistPanel(
              controller: c,
              artists: artists,
              selected: artist,
              onSelect: _selectArtist,
            ),
          ),
          Expanded(child: page),
        ],
      ),
    );
  }
}

/// Bảng kính bên trái: danh sách nghệ sĩ và lối đăng ký.
class _ArtistPanel extends StatelessWidget {
  const _ArtistPanel({
    required this.controller,
    required this.artists,
    required this.selected,
    required this.onSelect,
  });

  final FerrumController controller;
  final List<_Artist> artists;
  final _Artist? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
              child: Material(
                color: p.surfaceElevated.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  onTap: () => c.setSection(NavSection.library),
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.arrow_back_rounded,
                          size: 16,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          tr('Kho nhạc', 'Library'),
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
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: Text(
              tr('Nghệ sĩ', 'Artists'),
              style: spyDisplayStyle(p, size: 26),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _ArtistRow(
                  palette: p,
                  label: tr('Tất cả', 'All'),
                  note: tr(
                    '${artists.length} nghệ sĩ',
                    '${artists.length} '
                        '${artists.length == 1 ? 'artist' : 'artists'}',
                  ),
                  leading: _RoundTile(
                    palette: p,
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      size: 22,
                      color: p.textPrimary,
                    ),
                  ),
                  selected: selected == null,
                  onTap: () => onSelect(null),
                ),
                for (final artist in artists)
                  _ArtistRow(
                    palette: p,
                    label: artist.name,
                    note: _countLabel(
                      artist.albums.length,
                      artist.tracks.length,
                    ),
                    leading: _ArtistAvatar(palette: p, artist: artist),
                    selected: selected?.name == artist.name,
                    onTap: () => onSelect(artist.name),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 2),
            child: _JoinSection(controller: c),
          ),
        ],
      ),
    );
  }
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({
    required this.palette,
    required this.label,
    required this.note,
    required this.leading,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final String label;
  final String note;
  final Widget leading;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final shape = BorderRadius.circular(20);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? p.textPrimary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: shape,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Row(
              children: [
                SizedBox.square(dimension: 44, child: leading),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: p.textSecondary),
                      ),
                    ],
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

class _RoundTile extends StatelessWidget {
  const _RoundTile({required this.palette, required this.child});

  final SpyPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: palette.surfaceElevated,
    ),
    child: Center(child: child),
  );
}

class _ArtistAvatar extends StatelessWidget {
  const _ArtistAvatar({required this.palette, required this.artist});

  final SpyPalette palette;
  final _Artist artist;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: SpyCoverImage(
      url: artist.picture,
      assetPath: refArtFor(artist.name),
      fallback: _RoundTile(
        palette: palette,
        child: SpyIcon('spytify_mark', size: 26, color: palette.textPrimary),
      ),
    ),
  );
}

/// Lời mời đăng ký làm nghệ sĩ và lối liên hệ admin.
class _JoinSection extends StatelessWidget {
  const _JoinSection({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Bạn làm nhạc?', 'Do you make music?'),
          style: spyDisplayStyle(p, size: 21),
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'Gửi hồ sơ, admin duyệt xong là bạn đăng được nhạc lên Spytify.',
            'Send your profile. Once an admin approves it, you can publish on Spytify.',
          ),
          style: TextStyle(fontSize: 14, height: 1.4, color: p.textSecondary),
        ),
        const SizedBox(height: 14),
        if (c.isSpytifyAdmin) ...[
          SpyPillButton(
            palette: p,
            label: tr('Duyệt hồ sơ (Admin)', 'Admin Review'),
            icon: Icons.verified_user_outlined,
            primary: true,
            onTap: () => showAdminArtistReviewDialog(context, c),
          ),
          const SizedBox(height: 8),
        ],
        SpyPillButton(
          palette: p,
          label: tr('Đăng ký Artist', 'Become an Artist'),
          icon: Icons.person_add_alt_1_rounded,
          onTap: () => showArtistApplyDialog(context, c),
        ),
        const SizedBox(height: 8),
        SpyPillButton(
          palette: p,
          label: tr('Gửi ticket', 'Send a ticket'),
          onTap: () => showArtistTicketDialog(context, c),
        ),
      ],
    );
  }
}

/// Dãy nghệ sĩ trên điện thoại, vuốt ngang để chọn.
class _ArtistChips extends StatelessWidget {
  const _ArtistChips({
    required this.palette,
    required this.artists,
    required this.selected,
    required this.onSelect,
    this.horizontalPadding = 16,
  });

  final SpyPalette palette;
  final List<_Artist> artists;
  final _Artist? selected;
  final ValueChanged<String?> onSelect;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    Widget chip(_Artist? artist) {
      final on = artist?.name == selected?.name;
      return Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? p.textPrimary : p.surfaceElevated,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onSelect(artist?.name),
            child: Padding(
              padding: EdgeInsets.fromLTRB(artist == null ? 16 : 5, 0, 16, 0),
              child: Row(
                children: [
                  if (artist != null) ...[
                    SizedBox.square(
                      dimension: 34,
                      child: _ArtistAvatar(palette: p, artist: artist),
                    ),
                    const SizedBox(width: 9),
                  ],
                  Text(
                    artist?.name ?? tr('Tất cả', 'All'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: on ? p.canvas : p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        itemCount: artists.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, index) => chip(index == 0 ? null : artists[index - 1]),
      ),
    );
  }
}

class _AlbumCover extends StatelessWidget {
  const _AlbumCover({
    required this.palette,
    required this.album,
    required this.radius,
  });

  final SpyPalette palette;
  final CatalogAlbumDto album;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox.expand(
      child: SpyCoverImage(
        url: album.coverUrl,
        assetPath: refArtFor(album.title),
        fallback: SpyTitleCover(palette: palette, title: album.title),
      ),
    ),
  );
}

/// Tên lớn ở đầu trang: thu nhỏ cho vừa một dòng, quá dài thì xuống dòng.
class _HeroTitle extends StatelessWidget {
  const _HeroTitle({
    required this.palette,
    required this.text,
    required this.maxSize,
    required this.minSize,
  });

  final SpyPalette palette;
  final String text;
  final double maxSize;
  final double minSize;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      TextStyle style(double size) => spyDisplayStyle(
        palette,
        size: size,
        weight: FontWeight.w800,
      ).copyWith(height: 1.05);
      final painter = TextPainter(
        text: TextSpan(text: text, style: style(maxSize)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final fit = maxSize * constraints.maxWidth / (painter.width + 1);
      painter.dispose();
      return Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style(fit.clamp(minSize, maxSize)),
      );
    },
  );
}

void _shuffle(FerrumController c, List<TrackItem> tracks) {
  final queue = [...tracks]..shuffle();
  c.playTrack(queue.first, queue: queue);
}

List<Widget> _playButtons(FerrumController c, List<TrackItem> tracks) => [
  SpyPillButton(
    palette: c.palette,
    label: tr('Phát', 'Play'),
    icon: Icons.play_arrow_rounded,
    primary: true,
    onTap: tracks.isEmpty
        ? null
        : () => c.playTrack(tracks.first, queue: tracks),
  ),
  SpyPillButton(
    palette: c.palette,
    label: tr('Trộn bài', 'Shuffle'),
    icon: Icons.shuffle_rounded,
    onTap: tracks.isEmpty ? null : () => _shuffle(c, tracks),
  ),
];

/// Danh sách bài ở cuối trang nghệ sĩ và trang album.
class _TrackList extends StatelessWidget {
  const _TrackList({
    required this.controller,
    required this.tracks,
    required this.compact,
    this.noteOf,
  });

  final FerrumController controller;
  final List<TrackItem> tracks;
  final bool compact;
  final String Function(TrackItem track)? noteOf;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.fromLTRB(16, 0, compact ? 6 : 16, 0),
    sliver: SliverList.builder(
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        final isAdmin = controller.isSpytifyAdmin;
        return SpyTrackRow(
          controller: controller,
          track: track,
          number: index + 1,
          compact: compact,
          note: noteOf?.call(track),
          onPlay: () => controller.playTrack(track, queue: tracks),
          onAdminEdit: isAdmin
              ? () => showAdminCatalogTrackDialog(context, controller, track)
              : null,
          onAdminDelete: isAdmin
              ? () => showAdminDeleteCatalogTrackConfirm(
                    context,
                    controller,
                    track,
                  )
              : null,
        );
      },
    ),
  );
}

/// Trang của một nghệ sĩ, hoặc của tất cả khi [artist] để trống.
class _ArtistPage extends StatelessWidget {
  const _ArtistPage({
    super.key,
    required this.controller,
    required this.artists,
    required this.artist,
    required this.searchCtrl,
    required this.compact,
    required this.embedded,
    required this.onSearch,
    required this.onSelectArtist,
  });

  final FerrumController controller;
  final List<_Artist> artists;
  final _Artist? artist;
  final TextEditingController searchCtrl;
  final bool compact;
  final bool embedded;
  final VoidCallback onSearch;
  final ValueChanged<String?> onSelectArtist;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final overview = c.catalogOverview;
    final allAlbums =
        artist?.albums ?? overview?.albums ?? const <CatalogAlbumDto>[];
    final allTracks = artist?.tracks ?? overview?.tracks ?? const <TrackItem>[];
    final query = searchCtrl.text.trim().toLowerCase();
    bool matches(Iterable<String> fields) =>
        query.isEmpty || fields.any((f) => f.toLowerCase().contains(query));

    final names = {
      for (final album in overview?.albums ?? const <CatalogAlbumDto>[])
        album.id: album.title,
    };
    String albumName(TrackItem t) => names[t.album] ?? t.album;
    final albums = [
      for (final a in allAlbums)
        if (matches([a.title, a.artist])) a,
    ];
    final tracks = [
      for (final t in allTracks)
        if (matches([t.title, t.artist, albumName(t)])) t,
    ];
    final empty = allAlbums.isEmpty && allTracks.isEmpty;
    final side = compact ? 16.0 : 28.0;

    Widget box(Widget child, {double top = 0}) => SliverPadding(
      padding: EdgeInsets.fromLTRB(side, top, side, 0),
      sliver: SliverToBoxAdapter(child: child),
    );

    return CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(400),
      slivers: [
        if (compact && !embedded) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Quay lại Kho nhạc', 'Back to Library'),
                    onPressed: () => c.setSection(NavSection.library),
                    color: p.textPrimary,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text(
                      'Spytify Artist',
                      style: spyDisplayStyle(p, size: 30),
                    ),
                  ),
                  if (c.isSpytifyAdmin)
                    IconButton(
                      tooltip: tr('Duyệt hồ sơ (Admin)', 'Admin Review'),
                      onPressed: () => showAdminArtistReviewDialog(context, c),
                      color: p.accent,
                      icon: const Icon(Icons.verified_user_outlined),
                    ),
                  IconButton(
                    tooltip: tr('Đăng ký Artist', 'Become an Artist'),
                    onPressed: () => showArtistApplyDialog(context, c),
                    color: p.textPrimary,
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
        if ((compact || embedded) && artists.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.only(top: embedded ? 10 : 0, bottom: 4),
            sliver: SliverToBoxAdapter(
              child: _ArtistChips(
                palette: p,
                artists: artists,
                selected: artist,
                onSelect: onSelectArtist,
                horizontalPadding: side,
              ),
            ),
          ),
        box(
          compact
              ? _phoneHero(allAlbums, allTracks)
              : _deskHero(context, allAlbums, allTracks),
          top: 8,
        ),
        if (empty)
          box(_emptyState(), top: 28)
        else ...[
          if (albums.isNotEmpty) ...[
            box(
              Row(
                children: [
                  Expanded(
                    child: Text('Album', style: spyDisplayStyle(p, size: 24)),
                  ),
                  _refreshButton(),
                ],
              ),
              top: 14,
            ),
            SliverToBoxAdapter(child: _shelf(albums, side)),
          ],
          if (tracks.isNotEmpty) ...[
            box(
              Text(tr('Bài hát', 'Songs'), style: spyDisplayStyle(p, size: 24)),
              top: 14,
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
            _TrackList(
              controller: c,
              tracks: tracks,
              compact: compact,
              noteOf: albumName,
            ),
          ],
          if (albums.isEmpty && tracks.isEmpty)
            box(
              Text(
                tr(
                  'Không có bài hay album nào khớp với "${searchCtrl.text.trim()}".',
                  'No songs or albums match "${searchCtrl.text.trim()}".',
                ),
                style: TextStyle(fontSize: 16, color: p.textSecondary),
              ),
              top: 28,
            ),
        ],
        if (compact)
          box(
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: p.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: _JoinSection(controller: c),
              ),
            ),
            top: 24,
          ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 24 + MediaQuery.paddingOf(context).bottom,
          ),
        ),
      ],
    );
  }

  Widget _portrait(double size, double cell) => SpyPixelPortrait(
    controller: controller,
    size: size,
    source: artist?.picture,
    assetPath: artist == null ? null : refArtFor(artist!.name),
    cell: cell,
  );

  Widget _deskHero(
    BuildContext context,
    List<CatalogAlbumDto> albums,
    List<TrackItem> tracks,
  ) {
    final p = controller.palette;
    final dense = MediaQuery.sizeOf(context).height < 820;
    final count = _countLabel(albums.length, tracks.length);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final portrait = dense ? 156.0 : 276.0;
        final wide = width >= 620;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HeroTitle(
                    palette: p,
                    text: artist?.name ?? 'Spytify Artist',
                    maxSize: dense ? 46 : 96,
                    minSize: dense ? 34 : 52,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    artist == null
                        ? tr(
                            'Nhạc độc quyền từ nghệ sĩ của Spytify. $count',
                            'Exclusive music from Spytify artists. $count',
                          )
                        : tr(
                            'Nghệ sĩ Spytify. $count',
                            'Spytify artist. $count',
                          ),
                    style: TextStyle(fontSize: 15, color: p.textSecondary),
                  ),
                  SizedBox(height: dense ? 10 : 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ..._playButtons(controller, tracks),
                      SizedBox(width: 230, child: _searchField()),
                      if (embedded) ...[
                        if (controller.isSpytifyAdmin)
                          SpyPillButton(
                            palette: p,
                            label: tr('Duyệt hồ sơ (Admin)', 'Admin Review'),
                            icon: Icons.verified_user_outlined,
                            height: 40,
                            onTap: () => showAdminArtistReviewDialog(
                              context,
                              controller,
                            ),
                          ),
                        SpyPillButton(
                          palette: p,
                          label: tr('Đăng ký Artist', 'Become an Artist'),
                          icon: Icons.person_add_alt_1_rounded,
                          height: 40,
                          onTap: () =>
                              showArtistApplyDialog(context, controller),
                        ),
                        SpyPillButton(
                          palette: p,
                          label: tr('Gửi ticket', 'Send a ticket'),
                          icon: Icons.support_agent_rounded,
                          height: 40,
                          onTap: () =>
                              showArtistTicketDialog(context, controller),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
            if (wide) ...[const SizedBox(width: 20), _portrait(portrait, 4)],
          ],
        );
      },
    );
  }

  Widget _phoneHero(List<CatalogAlbumDto> albums, List<TrackItem> tracks) {
    final p = controller.palette;
    final buttons = _playButtons(controller, tracks);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _portrait(200, 3)),
        _HeroTitle(
          palette: p,
          text: artist?.name ?? tr('Tất cả nghệ sĩ', 'All artists'),
          maxSize: 54,
          minSize: 34,
        ),
        Text(
          _countLabel(albums.length, tracks.length),
          style: TextStyle(fontSize: 15, color: p.textSecondary),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: buttons[0]),
            const SizedBox(width: 10),
            Expanded(child: buttons[1]),
          ],
        ),
        const SizedBox(height: 10),
        _searchField(),
      ],
    );
  }

  Widget _searchField() {
    final p = controller.palette;
    return TextField(
      controller: searchCtrl,
      onChanged: (_) => onSearch(),
      style: TextStyle(fontSize: 15, color: p.textPrimary),
      decoration: spyFieldDecoration(
        p,
        hint: tr('Tìm bài, album', 'Search songs, albums'),
        prefix: Icon(Icons.search_rounded, color: p.textSecondary),
        suffix: searchCtrl.text.isEmpty
            ? null
            : IconButton(
                tooltip: tr('Xóa nội dung tìm', 'Clear search'),
                onPressed: () {
                  searchCtrl.clear();
                  onSearch();
                },
                color: p.textSecondary,
                iconSize: 18,
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    );
  }

  Widget _refreshButton() {
    final c = controller;
    final p = c.palette;
    return IconButton(
      tooltip: tr('Làm mới Spytify Artist', 'Refresh Spytify Artist'),
      onPressed: c.catalogLoading ? null : c.loadCatalog,
      color: p.textPrimary,
      iconSize: 22,
      icon: c.catalogLoading
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
            )
          : const Icon(Icons.refresh_rounded),
    );
  }

  Widget _shelf(List<CatalogAlbumDto> albums, double side) {
    final p = controller.palette;
    final width = compact ? 136.0 : 152.0;
    return SpyShelf(
      palette: p,
      height: width + 54,
      padding: EdgeInsets.symmetric(horizontal: side),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        return SizedBox(
          width: width,
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: () => controller.selectCatalogAlbum(album.id),
              borderRadius: BorderRadius.circular(26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                    dimension: width,
                    child: _AlbumCover(palette: p, album: album, radius: 26),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      album.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      artist == null
                          ? album.artist
                          : album.releaseYear?.toString() ??
                                tr(
                                  '${album.trackCount} bài',
                                  '${album.trackCount} songs',
                                ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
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

  Widget _emptyState() {
    final c = controller;
    final p = c.palette;
    final signedOut = !c.authSession.authenticated && c.rustReady;
    final message = c.catalogLoading
        ? tr('Đang tải kho nhạc...', 'Loading the catalog...')
        : signedOut
        ? tr(
            'Đăng nhập Spytify để tải nghệ sĩ và album.',
            'Sign in to Spytify to load artists and albums.',
          )
        : c.catalogOverview == null
        ? tr(
            'Chưa tải được kho nhạc Spytify Artist.',
            "Couldn't load the Spytify Artist catalog.",
          )
        : tr(
            'Chưa có nghệ sĩ nào. Bấm "Đăng ký Artist" để là người đầu tiên.',
            'No artists yet. Press "Become an Artist" to be the first.',
          );
    return Row(
      children: [
        Flexible(
          child: Text(
            message,
            style: TextStyle(fontSize: 16, color: p.textSecondary),
          ),
        ),
        const SizedBox(width: 8),
        _refreshButton(),
      ],
    );
  }
}

/// Trang một album của nghệ sĩ Spytify.
class _AlbumPage extends StatelessWidget {
  const _AlbumPage({
    super.key,
    required this.controller,
    required this.album,
    required this.tracks,
    required this.compact,
  });

  final FerrumController controller;
  final CatalogAlbumDto album;
  final List<TrackItem> tracks;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final side = compact ? 16.0 : 28.0;
    final dense = !compact && MediaQuery.sizeOf(context).height < 820;
    final cover = SizedBox.square(
      dimension: compact || dense ? 120 : 196,
      child: _AlbumCover(palette: p, album: album, radius: compact ? 24 : 34),
    );
    final buttons = _playButtons(c, tracks);
    final minutes =
        tracks.fold<int>(0, (sum, t) => sum + t.durationSecs.toInt()) ~/ 60;
    final details = [
      album.artist,
      if (album.releaseYear != null) '${album.releaseYear}',
      tr(
        '${tracks.length} bài, $minutes phút',
        '${tracks.length} ${tracks.length == 1 ? 'song' : 'songs'}, '
            '$minutes min',
      ),
    ].join(', ');
    final description = album.description.trim();

    return CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(400),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, compact ? 0 : 8, side, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SpyPillButton(
                      palette: p,
                      label: tr('Quay lại', 'Back'),
                      icon: Icons.arrow_back_rounded,
                      height: 44,
                      onTap: () => c.selectCatalogAlbum(null),
                    ),
                    if (c.isSpytifyAdmin) ...[
                      const Spacer(),
                      SpyPillButton(
                        palette: p,
                        label: tr('Xóa album', 'Delete album'),
                        icon: Icons.delete_outline_rounded,
                        danger: true,
                        height: 40,
                        onTap: () =>
                            showAdminDeleteCatalogAlbumConfirm(context, c, album),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    cover,
                    SizedBox(width: compact ? 16 : 24),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _HeroTitle(
                            palette: p,
                            text: album.title,
                            maxSize: compact
                                ? 34
                                : dense
                                ? 44
                                : 60,
                            minSize: compact ? 26 : 34,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            details,
                            style: TextStyle(
                              fontSize: compact ? 15 : 16,
                              height: 1.4,
                              color: p.textSecondary,
                            ),
                          ),
                          if (!compact) ...[
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: buttons,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (compact) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: buttons[0]),
                      const SizedBox(width: 10),
                      Expanded(child: buttons[1]),
                    ],
                  ),
                ],
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Text(
                      description,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ],
                if (tracks.isEmpty) ...[
                  const SizedBox(height: 28),
                  Text(
                    tr(
                      'Album này chưa có bài hát nào.',
                      'This album has no songs yet.',
                    ),
                    style: TextStyle(fontSize: 16, color: p.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ),
        _TrackList(controller: c, tracks: tracks, compact: compact),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 24 + MediaQuery.paddingOf(context).bottom,
          ),
        ),
      ],
    );
  }
}
