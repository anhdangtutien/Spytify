import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_mix_modal.dart';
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
  'Phát hành mới': 'new pop hits 2025 2026 Sabrina Carpenter Billie Eilish official',
  'Hip-Hop & Rap': 'Kendrick Lamar Travis Scott Drake Metro Boomin hits official',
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
    if (results.isEmpty) {
      final notice = c.statusNotice;
      return _Message(
        palette: p,
        title: tr('Chưa bắt được sóng', 'No signal found'),
        detail: notice != null && notice.startsWith(tr('Lỗi', 'Error'))
            ? notice
            : tr(
                'Không có bài nào khớp với “${c.searchQuery}”. Thử tên khác ngắn hơn.',
                'Nothing matches “${c.searchQuery}”. Try a shorter name.',
              ),
        action: c.searchFilter == 'all'
            ? null
            : SpyPillButton(
                palette: p,
                label: tr('Tìm ở mọi nguồn', 'Search every source'),
                onTap: () => c.setSearchFilter('all'),
              ),
      );
    }

    final artists = _extractSearchArtists(c.searchQuery, results);
    final artistStrip = artists.isEmpty
        ? null
        : _SearchArtistsStrip(
            controller: c,
            artists: artists,
            compact: compact,
            onOpenArtist: (artist) => _openArtistSongs(context, artist),
          );

    final others = results.sublist(1);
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
                _TopResult(
                  controller: c,
                  track: results.first,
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
                  coverSize: cover,
                  stacked: true,
                  onPlay: () => _play(results.first),
                ),
              ),
            ),
            const SizedBox(width: 40),
            Expanded(
              child: _buildList(
                context,
                others,
                header: artistStrip,
              ),
            ),
          ],
        );
      },
    );
  }

  void _openArtistSongs(BuildContext context, _SearchArtist artist) {
    final c = controller;
    final lower = artist.name.toLowerCase();
    final extraSeeds = [
      ...artist.tracks,
      for (final t in [...c.favorites, ...c.realArtistHistory, ...c.localTracks])
        if (t.artist.toLowerCase().contains(lower)) t,
    ];
    final seeds = FerrumController.dedupeWaveMixTracks(extraSeeds, limit: 15);
    showAlbumMixModal(
      context,
      c,
      badgeLabel: tr('NGHỆ SĨ', 'ARTIST'),
      title: artist.name,
      subtitle: tr(
        'Tổng hợp các bài hát của ${artist.name}',
        'Songs by ${artist.name}',
      ),
      artistName: artist.name,
      accent: c.palette.accent,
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
    this.stacked = false,
  });

  final FerrumController controller;
  final TrackItem track;
  final double coverSize;
  final VoidCallback onPlay;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final cover = SizedBox.square(
      dimension: coverSize,
      child: SpyArt(
        palette: p,
        url: track.coverArt,
        label: track.title,
        radius: stacked ? 36 : 28,
      ),
    );
    // Tên dài thì chữ nhỏ lại để vẫn đọc được gần hết.
    final long = track.title.length > 18;
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          track.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: spyDisplayStyle(
            p,
            size: stacked ? (long ? 32 : 48) : (long ? 24 : 32),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${track.artist}, ${trackSourceName(track.source)}',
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
              label: tr('Phát', 'Play'),
              icon: Icons.play_arrow_rounded,
              primary: true,
              height: stacked ? 52 : 46,
              onTap: onPlay,
            ),
            if (stacked)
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
                    controller.search(_kGenreMainstreamQueries[genre] ?? genre);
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

List<_SearchArtist> _extractSearchArtists(
  String query,
  List<TrackItem> results,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty || results.isEmpty) return const [];

  final byKey =
      <
        String,
        ({
          String display,
          List<TrackItem> tracks,
          String? cover,
          int firstRank,
        })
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

  final out = <_SearchArtist>[];
  for (final entry in byKey.entries) {
    final key = entry.key;
    final info = entry.value;
    final matched = matchesQuery(key);
    // Khi đã có nghệ sĩ nổi bật/khớp từ khóa, lọc bỏ các kênh lẻ 1 bài không liên quan.
    if (hasStrong && !matched && info.tracks.length < 2) continue;

    var score = info.tracks.length * 16;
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Nghệ sĩ', 'Artists'),
          style: spyDisplayStyle(p, size: compact ? 24 : 28),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: avatarSize + 52,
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
