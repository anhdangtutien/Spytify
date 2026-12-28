import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/widgets/import_album_dialog.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';

/// Các mục của kho nhạc, `tab` khớp với [FerrumController.libraryTab].
enum _Shelf {
  albums(3, 'Album của bạn', 'layers'),
  favorites(0, 'Bài hát yêu thích', 'heart'),
  local(2, 'Nhạc trên máy', 'hard-drive'),
  history(1, 'Nghe gần đây', 'audio-lines'),
  youTube(4, 'YouTube', 'youtube'),
  soundCloud(5, 'SoundCloud', 'soundcloud'),
  audius(6, 'Audius', 'audius');

  const _Shelf(this.tab, this._viLabel, this.icon);

  final int tab;
  final String _viLabel;
  final String icon;

  String get label => switch (this) {
    favorites => tr(_viLabel, 'Liked songs'),
    history => tr(_viLabel, 'Recently played'),
    local => tr(_viLabel, 'Local music'),
    albums => tr(_viLabel, 'Your albums'),
    _ => _viLabel,
  };

  static _Shelf ofTab(int tab) =>
      values.firstWhere((s) => s.tab == tab, orElse: () => favorites);

  TrackSource? get source => switch (this) {
    youTube => TrackSource.youTube,
    soundCloud => TrackSource.soundCloud,
    audius => TrackSource.audius,
    _ => null,
  };

  String get note => switch (this) {
    favorites => tr('Những bài bạn đã thả tim.', 'Songs you liked.'),
    history => tr('Những bài bạn nghe gần đây.', 'Songs you played recently.'),
    local => tr(
      'Nhạc lấy từ thư mục trên máy của bạn.',
      'Music from folders on your device.',
    ),
    albums => tr(
      'Những danh sách bạn tự tạo hoặc nhập từ link.',
      'Lists you made or imported from a link.',
    ),
    youTube => tr(
      'Những bài YouTube bạn đã nghe hoặc thả tim.',
      'YouTube songs you played or liked.',
    ),
    soundCloud => tr(
      'Những bài SoundCloud bạn đã nghe hoặc thả tim.',
      'SoundCloud songs you played or liked.',
    ),
    audius => tr(
      'Những bài Audius bạn đã nghe hoặc thả tim.',
      'Audius songs you played or liked.',
    ),
  };

  String get emptyText => switch (this) {
    favorites => tr(
      'Chưa có bài yêu thích. Bấm hình trái tim ở bất kỳ bài nào.',
      'No liked songs yet. Tap the heart on any song.',
    ),
    history => tr(
      'Chưa có gì ở đây. Nghe một bài là bài đó sẽ hiện ra.',
      'Nothing here yet. Play a song and it shows up.',
    ),
    local => tr(
      'Chọn thư mục chứa nhạc FLAC, MP3 hoặc WAV để bắt đầu.',
      'Pick a folder with FLAC, MP3 or WAV files to start.',
    ),
    albums => tr(
      'Album này chưa có bài hát nào.',
      'This album has no songs yet.',
    ),
    _ => tr(
      'Chưa có bài nào từ $label.',
      'No songs from $label yet.',
    ),
  };
}

List<TrackItem> _shelfTracks(FerrumController c, _Shelf shelf) {
  final source = shelf.source;
  if (source == null) {
    return switch (shelf) {
      _Shelf.history => c.history,
      _Shelf.local => c.localTracks,
      _Shelf.albums => c.selectedAlbumTracks,
      _ => c.favorites,
    };
  }
  final seen = <String>{};
  List<TrackItem> pick(Iterable<TrackItem> tracks) => [
    for (final t in tracks)
      if (t.source == source && seen.add(t.id)) t,
  ];
  final own = pick([...c.favorites, ...c.history]);
  return own.isNotEmpty ? own : pick([...c.smartDjTracks, ...c.searchResults]);
}

AlbumSummary? _openedAlbum(FerrumController c) => c.selectedAlbumId == null
    ? null
    : c.albums.where((a) => a.id == c.selectedAlbumId).firstOrNull;

void _openShelf(FerrumController c, _Shelf shelf, {bool resetAlbum = false}) {
  if (shelf == _Shelf.albums &&
      (resetAlbum || c.libraryTab == _Shelf.albums.tab)) {
    c.closeAlbum();
  }
  c.setLibraryTab(shelf.tab);
}

void _openAlbum(FerrumController c, AlbumSummary album) {
  c.setLibraryTab(_Shelf.albums.tab);
  c.openAlbum(album.id);
}

Future<void> _createAlbum(BuildContext context, FerrumController c) async {
  final before = c.selectedAlbumId;
  await showCreateAlbumDialog(context, c);
  if (c.selectedAlbumId != before) c.setLibraryTab(_Shelf.albums.tab);
}

Future<void> _importAlbum(BuildContext context, FerrumController c) async {
  final before = c.selectedAlbumId;
  await showImportAlbumDialog(context, c);
  if (c.selectedAlbumId != before) c.setLibraryTab(_Shelf.albums.tab);
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.controller,
    this.compact = false,
  });

  final FerrumController controller;

  /// Bố cục điện thoại: các mục nằm trong một dãy ngang phía trên.
  final bool compact;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller
        ..loadLibrary()
        ..loadAlbums();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final shelf = _Shelf.ofTab(c.libraryTab);
    final album = shelf == _Shelf.albums ? _openedAlbum(c) : null;
    final compact = widget.compact;

    final Widget page = shelf == _Shelf.albums && album == null
        ? _AlbumGrid(controller: c, compact: compact)
        : _TrackListPage(
            // Mỗi danh sách có ô tìm và vị trí cuộn riêng.
            key: ValueKey('library-${shelf.name}-${album?.id ?? ''}'),
            controller: c,
            shelf: shelf,
            album: album,
            compact: compact,
          );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CompactShelves(controller: c, shelf: shelf, album: album),
          Expanded(child: page),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12, right: ShellMetrics.margin),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 288,
            child: _ShelfPanel(controller: c, shelf: shelf, album: album),
          ),
          Expanded(child: page),
        ],
      ),
    );
  }
}

/// Bảng kính bên trái: các danh sách, album và nguồn nhạc.
class _ShelfPanel extends StatelessWidget {
  const _ShelfPanel({
    required this.controller,
    required this.shelf,
    required this.album,
  });

  final FerrumController controller;
  final _Shelf shelf;
  final AlbumSummary? album;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;

    Widget shelfRow(_Shelf item) {
      if (item == _Shelf.albums) {
        final firstCover = c.albums.isNotEmpty ? c.albums.first.coverArt : null;
        final firstLabel = c.albums.isNotEmpty
            ? c.albums.first.name
            : item.label;
        return _ShelfRow(
          palette: p,
          label: item.label,
          note: tr('${c.albums.length} album', '${c.albums.length} albums'),
          leading: c.albums.isNotEmpty
              ? SpyArt(palette: p, url: firstCover, label: firstLabel)
              : _IconTile(palette: p, icon: item.icon),
          selected: shelf == item,
          onTap: () => _openShelf(c, item),
        );
      }
      final tracks = _shelfTracks(c, item);
      return _ShelfRow(
        palette: p,
        label: item.label,
        note: item.source == null
            ? tr('${tracks.length} bài', '${tracks.length} songs')
            : null,
        leading: item.source == null && tracks.isNotEmpty
            ? SpyArt(
                palette: p,
                url: tracks.first.coverArt,
                label: tracks.first.title,
              )
            : _IconTile(palette: p, icon: item.icon),
        selected: shelf == item,
        onTap: () => _openShelf(c, item),
      );
    }

    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 0, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('Kho nhạc', 'Library'),
                          style: spyDisplayStyle(p, size: 26),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Tạo album mới', 'New album'),
                        onPressed: () => _createAlbum(context, c),
                        color: p.textPrimary,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                ),
                if (c.albumsSyncing || c.albumSyncFailed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                    child: AlbumSyncStatus(controller: c),
                  ),
                for (final item in const [
                  _Shelf.albums,
                  _Shelf.favorites,
                  _Shelf.local,
                  _Shelf.history,
                ])
                  shelfRow(item),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
                  child: Text(
                    tr('Nguồn nhạc', 'Sources'),
                    style: spyDisplayStyle(p, size: 20),
                  ),
                ),
                for (final item in const [
                  _Shelf.youTube,
                  _Shelf.soundCloud,
                  _Shelf.audius,
                ])
                  shelfRow(item),
                _ShelfRow(
                  palette: p,
                  label: 'Spytify Artist',
                  leading: _IconTile(palette: p, icon: 'spytify_mark'),
                  selected: false,
                  onTap: () => c.setSection(NavSection.catalog),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SpyPillButton(
            palette: p,
            label: tr('Nhập từ link', 'Import from link'),
            icon: Icons.link_rounded,
            onTap: () => _importAlbum(context, c),
          ),
        ],
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.palette, required this.icon});

  final SpyPalette palette;
  final String icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Center(child: SpyIcon(icon, size: 22, color: palette.textPrimary)),
  );
}

class _ShelfRow extends StatelessWidget {
  const _ShelfRow({
    required this.palette,
    required this.label,
    required this.leading,
    required this.selected,
    required this.onTap,
    this.note,
  });

  final SpyPalette palette;
  final String label;
  final String? note;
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
                      if (note != null)
                        Text(
                          note!,
                          style: TextStyle(
                            fontSize: 14,
                            color: p.textSecondary,
                          ),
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

/// Phần đầu kho nhạc trên điện thoại, vuốt ngang để đổi danh sách.
class _CompactShelves extends StatelessWidget {
  const _CompactShelves({
    required this.controller,
    required this.shelf,
    required this.album,
  });

  final FerrumController controller;
  final _Shelf shelf;
  final AlbumSummary? album;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 6, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('Kho nhạc', 'Library'),
                  style: spyDisplayStyle(p, size: 30),
                ),
              ),
              IconButton(
                tooltip: tr('Nhập từ link', 'Import from link'),
                onPressed: () => _importAlbum(context, c),
                color: p.textPrimary,
                icon: const Icon(Icons.link_rounded),
              ),
              IconButton(
                tooltip: tr('Tạo album mới', 'New album'),
                onPressed: () => _createAlbum(context, c),
                color: p.textPrimary,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              for (final item in _Shelf.values)
                SpyChoicePill(
                  palette: p,
                  label: item.label,
                  selected: shelf == item,
                  onTap: () => _openShelf(c, item),
                ),
              SpyChoicePill(
                palette: p,
                label: 'Spytify Artist',
                selected: false,
                onTap: () => c.setSection(NavSection.catalog),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Một danh sách bài hát: ảnh ghép, tên, nút phát và các bài bên dưới.
class _TrackListPage extends StatefulWidget {
  const _TrackListPage({
    super.key,
    required this.controller,
    required this.shelf,
    required this.album,
    required this.compact,
  });

  final FerrumController controller;
  final _Shelf shelf;
  final AlbumSummary? album;
  final bool compact;

  @override
  State<_TrackListPage> createState() => _TrackListPageState();
}

/// Cửa sổ thấp hơn mức này thì dùng đầu trang gọn.
const double _denseBelow = 820;

class _TrackListPageState extends State<_TrackListPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _searching = false;

  void _toggleSearch() => setState(() {
    _searching = !_searching;
    _searchCtrl.clear();
  });

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFolder() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final path = await Win32Bridge.pickFolder();
    if (path == null) return;
    await widget.controller.scanLocalFolder(path);
    if (!mounted || messenger == null) return;
    final count = widget.controller.localTracks.length;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? tr(
                    'Đã quét được $count bài nhạc trong thư mục.',
                    'Found $count local songs in the folder.',
                  )
                : tr(
                    'Chưa thấy file nhạc (MP3, FLAC, M4A, WAV...) trong thư mục đã chọn.',
                    'No audio files (MP3, FLAC, M4A, WAV...) found in the selected folder.',
                  ),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _pickFile() async {
    final path = await Win32Bridge.pickAudioFile();
    if (path != null) await widget.controller.playLocal(path: path);
  }

  void _shuffle(List<TrackItem> tracks) {
    final queue = [...tracks]..shuffle();
    widget.controller.playTrack(queue.first, queue: queue);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final compact = widget.compact;
    final shelf = widget.shelf;
    final album = widget.album;
    final all = _shelfTracks(c, shelf);
    final query = _searchCtrl.text.trim().toLowerCase();
    final visible = query.isEmpty
        ? all
        : [
            for (final t in all)
              if (t.title.toLowerCase().contains(query) ||
                  t.artist.toLowerCase().contains(query) ||
                  t.album.toLowerCase().contains(query))
                t,
          ];
    final side = compact ? 16.0 : 28.0;
    final playerSpace = compact ? MediaQuery.paddingOf(context).bottom : 0.0;

    return CustomScrollView(
      key: PageStorageKey('library-scroll-${shelf.name}-${album?.id ?? ''}'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, compact ? 14 : 8, side, 0),
          sliver: SliverToBoxAdapter(child: _header(all)),
        ),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: side, vertical: 40),
              child: Text(
                query.isNotEmpty
                    ? tr(
                        'Không có bài nào khớp với "${_searchCtrl.text.trim()}".',
                        'Nothing matches "${_searchCtrl.text.trim()}".',
                      )
                    : shelf.emptyText,
                style: TextStyle(fontSize: 16, color: p.textSecondary),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              compact ? side : side - 12,
              12,
              compact ? 6 : side - 12,
              24 + playerSpace,
            ),
            sliver: SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final track = visible[index];
                return SpyTrackRow(
                  controller: c,
                  track: track,
                  number: index + 1,
                  compact: compact,
                  onPlay: () => c.playTrack(track, queue: visible),
                  onRemove: album == null
                      ? null
                      : () => c.removeTrackFromAlbum(album.id, track.id),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _backToAlbumsButton() {
    final c = widget.controller;
    final p = c.palette;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: p.surfaceElevated.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            onTap: () => _openShelf(c, _Shelf.albums, resetAlbum: true),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_back_rounded,
                    size: 18,
                    color: p.textPrimary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr('Quay lại Album', 'Back to Albums'),
                    style: TextStyle(
                      fontSize: 13.5,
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
    );
  }

  Widget _header(List<TrackItem> tracks) {
    final c = widget.controller;
    final p = c.palette;
    final compact = widget.compact;
    final shelf = widget.shelf;
    final album = widget.album;
    final minutes =
        tracks.fold<int>(0, (sum, t) => sum + t.durationSecs.toInt()) ~/ 60;
    final count = tr(
      '${tracks.length} bài, $minutes phút',
      '${tracks.length} songs, $minutes min',
    );
    final note = album == null ? shelf.note : c.albumDescription(album.id);
    final title = album?.name ?? shelf.label;
    if (!compact && MediaQuery.sizeOf(context).height < _denseBelow) {
      return _denseHeader(tracks, title: title, note: note, count: count);
    }

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: spyDisplayStyle(p, size: compact ? 28 : 48),
        ),
        const SizedBox(height: 8),
        Text(
          compact ? count : '$note $count',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 15 : 16,
            height: 1.45,
            color: p.textSecondary,
          ),
        ),
      ],
    );

    final play = SpyPillButton(
      palette: p,
      label: tr('Phát', 'Play'),
      icon: Icons.play_arrow_rounded,
      primary: true,
      onTap: tracks.isEmpty
          ? null
          : () => c.playTrack(tracks.first, queue: tracks),
    );
    final shuffle = SpyPillButton(
      palette: p,
      label: tr('Trộn bài', 'Shuffle'),
      icon: Icons.shuffle_rounded,
      onTap: tracks.isEmpty ? null : () => _shuffle(tracks),
    );
    final cover = SizedBox.square(
      dimension: compact ? 120 : 196,
      child: _Collage(palette: p, tracks: tracks, album: album),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (album != null) _backToAlbumsButton(),
        LayoutBuilder(
          builder: (context, constraints) {
            final roomy = !compact && constraints.maxWidth >= 640;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (compact || constraints.maxWidth >= 460) ...[
                  cover,
                  SizedBox(width: compact ? 16 : 24),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      if (!compact) ...[
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            play,
                            shuffle,
                            if (album != null) ..._albumActions(album, tracks),
                            if (roomy && album == null)
                              SizedBox(width: 230, child: _searchField()),
                          ],
                        ),
                        if (!roomy || album != null) ...[
                          const SizedBox(height: 12),
                          SizedBox(width: 280, child: _searchField()),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        if (compact) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: play),
              const SizedBox(width: 10),
              Expanded(child: shuffle),
            ],
          ),
          if (album != null) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: _albumActions(album, tracks),
            ),
          ],
          const SizedBox(height: 10),
          _searchField(),
        ],
        if (shelf == _Shelf.local) ...[
          const SizedBox(height: 16),
          _localFolder(),
        ],
      ],
    );
  }

  /// Đầu trang gọn cho cửa sổ thấp, chừa chỗ cho danh sách bài.
  Widget _denseHeader(
    List<TrackItem> tracks, {
    required String title,
    required String note,
    required String count,
  }) {
    final c = widget.controller;
    final p = c.palette;
    final shelf = widget.shelf;
    final album = widget.album;
    final folder = shelf == _Shelf.local ? c.localFolderPath : '';
    Widget iconAction(String tooltip, IconData icon, VoidCallback onTap) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          color: p.textPrimary,
          iconSize: 22,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(icon),
        );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Cột quá hẹp thì ô tìm chỉ hiện khi bấm nút, để tên không bị cắt.
        final narrow = constraints.maxWidth < 640;
        final showSearch = !narrow || _searching;
        final showTitle = !narrow || !_searching;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (album != null) _backToAlbumsButton(),
            Row(
              children: [
                SizedBox.square(
                  dimension: 112,
                  child: _Collage(palette: p, tracks: tracks, album: album),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (showTitle)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: spyDisplayStyle(p, size: 34),
                                  ),
                                  const SizedBox(height: 2),
                                  Tooltip(
                                    message: folder.isEmpty ? note : folder,
                                    child: Text(
                                      folder.isEmpty
                                          ? count
                                          : '$count, $folder',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (showSearch && showTitle) ...[
                            const SizedBox(width: 16),
                            SizedBox(width: 200, child: _searchField()),
                          ] else if (showSearch)
                            Expanded(child: _searchField()),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: narrow ? 2 : 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SpyPillButton(
                            palette: p,
                            label: tr('Phát', 'Play'),
                            icon: Icons.play_arrow_rounded,
                            primary: true,
                            height: 44,
                            onTap: tracks.isEmpty
                                ? null
                                : () =>
                                      c.playTrack(tracks.first, queue: tracks),
                          ),
                          if (narrow) ...[
                            iconAction(
                              tr('Trộn bài', 'Shuffle'),
                              Icons.shuffle_rounded,
                              () {
                                if (tracks.isNotEmpty) _shuffle(tracks);
                              },
                            ),
                            iconAction(
                              tr('Tìm trong danh sách', 'Search this list'),
                              _searching
                                  ? Icons.close_rounded
                                  : Icons.search_rounded,
                              _toggleSearch,
                            ),
                          ] else
                            SpyPillButton(
                              palette: p,
                              label: tr('Trộn bài', 'Shuffle'),
                              icon: Icons.shuffle_rounded,
                              height: 44,
                              onTap: tracks.isEmpty
                                  ? null
                                  : () => _shuffle(tracks),
                            ),
                          if (album != null) ..._albumActions(album, tracks),
                          if (shelf == _Shelf.local) ...[
                            iconAction(
                              folder.isEmpty
                                  ? tr('Chọn thư mục', 'Choose folder')
                                  : tr('Đổi thư mục', 'Change folder'),
                              Icons.folder_open_rounded,
                              _pickFolder,
                            ),
                            iconAction(
                              tr('Mở một file nhạc', 'Open a music file'),
                              Icons.audio_file_outlined,
                              _pickFile,
                            ),
                            if (folder.isNotEmpty)
                              iconAction(
                                tr('Quét lại', 'Rescan'),
                                Icons.refresh_rounded,
                                () => c.scanLocalFolder(folder),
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
        );
      },
    );
  }

  Widget _searchField() {
    final p = widget.controller.palette;
    return TextField(
      controller: _searchCtrl,
      onChanged: (_) => setState(() {}),
      style: TextStyle(fontSize: 15, color: p.textPrimary),
      decoration: spyFieldDecoration(
        p,
        hint: tr('Tìm trong danh sách', 'Search this list'),
        prefix: Icon(Icons.search_rounded, color: p.textSecondary),
        suffix: _searchCtrl.text.isEmpty
            ? null
            : IconButton(
                tooltip: tr('Xóa nội dung tìm', 'Clear search'),
                onPressed: () => setState(_searchCtrl.clear),
                color: p.textSecondary,
                iconSize: 18,
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    );
  }

  Widget _localFolder() {
    final c = widget.controller;
    final p = c.palette;
    final folder = c.localFolderPath;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (folder.isNotEmpty) ...[
          Builder(
            builder: (context) {
              final rescanChild = Material(
                color: p.isLiquidGlass ? Colors.transparent : p.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  onTap: () => c.scanLocalFolder(folder),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.refresh_rounded,
                          size: 15,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          tr('Quét lại', 'Rescan'),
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
              );
              final row = Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_outlined,
                      size: 16,
                      color: p.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        folder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (p.isLiquidGlass)
                      SpyGlassPill(palette: p, radius: 10, child: rescanChild)
                    else
                      rescanChild,
                  ],
                ),
              );
              if (p.isLiquidGlass) {
                return SpyGlassPill(palette: p, radius: 16, child: row);
              }
              return Container(
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: row,
              );
            },
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: SpyPillButton(
                palette: p,
                label: folder.isEmpty
                    ? tr('Chọn thư mục', 'Choose folder')
                    : tr('Đổi thư mục', 'Change folder'),
                icon: Icons.folder_open_rounded,
                height: 44,
                onTap: _pickFolder,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SpyPillButton(
                palette: p,
                label: tr('Mở file nhạc', 'Open file'),
                icon: Icons.audio_file_outlined,
                height: 44,
                onTap: _pickFile,
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _albumActions(AlbumSummary album, List<TrackItem> tracks) {
    final c = widget.controller;
    final p = c.palette;
    Widget action(String tooltip, IconData icon, VoidCallback? onPressed) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          color: p.textPrimary,
          iconSize: 22,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(icon),
        );
    return [
      action(
        tr('Thêm bài hát', 'Add songs'),
        Icons.playlist_add_rounded,
        () => showAddTracksToAlbumDialog(context, c, album),
      ),
      ListenableBuilder(
        listenable: c.downloads,
        builder: (context, _) {
          final batch = c.downloads.find(albumBatchKey(album.id));
          final running = batch != null && !batch.finished;
          return IconButton(
            tooltip: running
                ? tr(
                    'Đang tải ${batch.done}/${batch.targets.length} bài',
                    'Downloading ${batch.done}/${batch.targets.length} songs',
                  )
                : tr('Tải xuống album', 'Download album'),
            onPressed: tracks.isEmpty
                ? null
                : () => showAlbumDownloadOptionsModal(
                    context,
                    c,
                    albumId: album.id,
                    albumTitle: album.name,
                    tracks: tracks,
                  ),
            color: p.textPrimary,
            iconSize: 22,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: running
                ? DownloadRing(palette: p, batch: batch)
                : const Icon(Icons.download_rounded),
          );
        },
      ),
      action(
        tr('Sửa album', 'Edit album'),
        Icons.edit_outlined,
        () => showEditAlbumDialog(context, c, album),
      ),
      action(
        tr('Xóa album', 'Delete album'),
        Icons.delete_outline_rounded,
        () => confirmDeleteAlbum(context, c, album),
      ),
    ];
  }
}

/// Ảnh đại diện của danh sách: bìa riêng của album, hoặc ghép từ bốn bài đầu.
class _Collage extends StatelessWidget {
  const _Collage({
    required this.palette,
    required this.tracks,
    required this.album,
  });

  final SpyPalette palette;
  final List<TrackItem> tracks;
  final AlbumSummary? album;

  @override
  Widget build(BuildContext context) {
    final cover = album?.coverArt?.trim() ?? '';
    final hasOwnArt = cover.isNotEmpty || refArtFor(album?.name) != null;
    if (hasOwnArt || tracks.length < 4) {
      return SpyArt(
        palette: palette,
        url: hasOwnArt ? cover : tracks.firstOrNull?.coverArt,
        label: hasOwnArt ? album?.name : tracks.firstOrNull?.title,
        radius: 32,
      );
    }
    Widget cell(int index) => Expanded(
      child: SpyArt(
        palette: palette,
        url: tracks[index].coverArt,
        label: tracks[index].title,
        radius: 0,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: Column(
        children: [
          for (final start in const [0, 2])
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [cell(start), cell(start + 1)],
              ),
            ),
        ],
      ),
    );
  }
}

/// Báo đang lấy album từ tài khoản, hoặc chưa lấy được.
class AlbumSyncStatus extends StatelessWidget {
  const AlbumSyncStatus({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final syncing = controller.albumsSyncing;
    return Row(
      children: [
        if (syncing)
          SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
          )
        else
          Icon(Icons.cloud_off_rounded, size: 18, color: p.textSecondary),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            syncing
                ? tr('Đang tải album của bạn…', 'Loading your albums…')
                : tr(
                    'Chưa tải được album từ tài khoản. App sẽ tự thử lại.',
                    "Couldn't load your account's albums. Retrying soon.",
                  ),
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ),
        if (!syncing)
          TextButton(
            onPressed: controller.syncAlbums,
            child: Text(tr('Thử lại', 'Retry')),
          ),
      ],
    );
  }
}

/// Tất cả album, hoặc lời mời tạo album đầu tiên.
class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.controller, required this.compact});

  final FerrumController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final side = compact ? 16.0 : 28.0;
    return ListView(
      key: const PageStorageKey('library-album-grid-scroll'),
      padding: EdgeInsets.fromLTRB(
        side,
        compact ? 14 : 8,
        side,
        24 + (compact ? MediaQuery.paddingOf(context).bottom : 0),
      ),
      children: [
        Text(
          _Shelf.albums.label,
          style: spyDisplayStyle(p, size: compact ? 28 : 48),
        ),
        const SizedBox(height: 8),
        Text(
          c.albums.isEmpty && !c.albumsSyncing && !c.albumSyncFailed
              ? tr(
                  'Bạn chưa có album nào. Tạo một album mới, hoặc dán link '
                      'playlist để lấy cả danh sách về.',
                  'No albums yet. Make a new one, or paste a playlist link '
                      'to import the whole list.',
                )
              : _Shelf.albums.note,
          style: TextStyle(fontSize: 16, height: 1.45, color: p.textSecondary),
        ),
        if (c.albumsSyncing || c.albumSyncFailed) ...[
          const SizedBox(height: 12),
          AlbumSyncStatus(controller: c),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: TourTarget(
            spot: TourSpot.albumActions,
            child: compact
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SpyPillButton(
                          palette: p,
                          label: tr('Tạo mới', 'New'),
                          icon: Icons.add_rounded,
                          primary: true,
                          height: 42,
                          onTap: () => _createAlbum(context, c),
                        ),
                        const SizedBox(width: 8),
                        ImportAlbumButton(
                          palette: p,
                          compact: true,
                          onTap: () => _importAlbum(context, c),
                        ),
                      ],
                    ),
                  )
                : Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SpyPillButton(
                        palette: p,
                        label: tr('Tạo album mới', 'New album'),
                        icon: Icons.add_rounded,
                        primary: true,
                        onTap: () => _createAlbum(context, c),
                      ),
                      ImportAlbumButton(
                        palette: p,
                        onTap: () => _importAlbum(context, c),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 18.0;
            final columns = (constraints.maxWidth / 190).floor().clamp(2, 6);
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final album in c.albums)
                  SizedBox(
                    width: width,
                    child: _AlbumCard(
                      palette: p,
                      album: album,
                      onTap: () => _openAlbum(c, album),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.palette,
    required this.album,
    required this.onTap,
  });

  final SpyPalette palette;
  final AlbumSummary album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: SpyArt(
              palette: palette,
              url: album.coverArt,
              label: album.name,
              radius: 28,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  album.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
                Text(
                  tr('${album.trackCount} bài', '${album.trackCount} songs'),
                  style: TextStyle(fontSize: 14, color: palette.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
