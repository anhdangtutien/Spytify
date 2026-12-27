import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/services/artist_avatar_service.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_mix_modal.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/shelf_carousel.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/wave_switch.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';

/// Tâm trạng Smart DJ dùng khi chưa có mix riêng của nghệ sĩ.
const Map<String, String> _kArtistMoods = {
  'sơn tùng m-tp': 'V-Pop',
  'bruno mars': 'US-UK',
  'billie eilish': 'US-UK',
  'vũ.': 'V-Pop',
  'taylor swift': 'US-UK',
  'hieuthuhai': 'V-Pop',
  'rosé': 'US-UK',
  'joji': 'Lo-fi Chill',
  'yoasobi': 'J-Pop',
  'newjeans': 'K-Pop',
};

const List<String> _kSmartDjMoods = [
  'V-Pop',
  'US-UK',
  'UK Top 40',
  'K-Pop',
  'J-Pop',
  'Pop Hits',
  'Rap / Hip-Hop',
  'R&B / Soul',
  'EDM',
  'Rock / Indie',
  'Ballad',
  'Latin',
  'Acoustic',
  'Lo-fi Chill',
];

/// Các tâm trạng hiện sẵn cạnh nút phát, số còn lại nằm trong nút Thêm.
const List<(String, String)> _kQuickMoods = [
  ('Lo-fi Chill', 'Chill'),
  ('V-Pop', 'V-Pop'),
  ('US-UK', 'US-UK'),
  ('K-Pop', 'K-Pop'),
  ('Ballad', 'Ballad'),
  ('EDM', 'EDM'),
];

List<String> get _dailyMixTitles => [
  tr('Giai điệu hôm nay', 'Tunes for today'),
  tr('Khám phá trong ngày', 'Daily discovery'),
  tr('Chill & Thư giãn', 'Chill & relax'),
  tr('Bùng nổ năng lượng', 'Energy boost'),
  tr('Tuyển chọn Á - Âu', 'East meets West'),
  tr('Nghe lại yêu thích', 'Favorites again'),
  tr('Lái xe đêm', 'Night drive'),
];

String _moodLabel(String mood) {
  return switch (mood) {
    'US-UK' => tr('Đang hot ở Mỹ', 'Hot in the US'),
    'UK Top 40' => 'UK Top 40',
    'V-Pop' => tr('V-Pop Thịnh Hành', 'V-Pop Trending'),
    'K-Pop' => 'K-Pop Viral & Hits',
    'J-Pop' => 'J-Pop & Anime',
    'Pop Hits' => tr('Pop Toàn Cầu', 'Global Pop'),
    'Rap / Hip-Hop' => 'Hip-Hop & Rap',
    'R&B / Soul' => 'R&B & Soul',
    'EDM' => 'EDM & Dance',
    'Rock / Indie' => 'Rock & Alternative',
    'Ballad' => tr('Ballad Việt', 'Vietnamese Ballads'),
    'Latin' => 'Latin & Reggaeton',
    'Acoustic' => 'Acoustic',
    'Lo-fi Chill' => 'Lo-Fi & Chill',
    _ => mood,
  };
}

class _ArtistStat {
  const _ArtistStat({
    required this.name,
    required this.plays,
    required this.mood,
    this.artUrl,
  });

  final String name;
  final int plays;
  final String mood;
  final String? artUrl;
}

class _DailyMix {
  const _DailyMix({
    required this.number,
    required this.title,
    required this.artists,
    required this.tracks,
    this.coverUrl,
  });

  final int number;
  final String title;
  final List<String> artists;
  final List<TrackItem> tracks;
  final String? coverUrl;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller, this.compact = false});

  final FerrumController controller;

  /// Bố cục điện thoại.
  final bool compact;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final Map<String, String> _fetchedArtistAvatars = {};
  final Set<String> _artistAvatarAttempted = {};

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    if (c.smartDjTracks.isEmpty && !c.smartDjLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) c.loadSmartDj(c.selectedMood);
      });
    }
  }

  void _hydrateArtistAvatars(List<_ArtistStat> artists) {
    if (!widget.controller.rustReady) return;
    for (final a in artists) {
      final key = a.name.toLowerCase();
      if (!_artistAvatarAttempted.add(key)) continue;
      final cached = ArtistAvatarService.cached(a.name);
      if (cached != null) {
        _fetchedArtistAvatars[key] = cached;
        continue;
      }
      ArtistAvatarService.fetch(a.name).then((url) {
        if (!mounted || url == null || url.isEmpty) return;
        setState(() => _fetchedArtistAvatars[key] = url);
      });
    }
  }

  static String _canonicalArtistName(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    s = s.replaceFirst(RegExp(r'^(?:the\s+)?official\s+', caseSensitive: false), '');
    s = s.replaceFirst(
      RegExp(
        r'\s*(?:-\s*topic|official\s*(?:music\s*)?(?:channel|youtube)?|vevo)\s*$',
        caseSensitive: false,
      ),
      '',
    );
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? raw.trim() : s;
  }

  List<_ArtistStat> _buildArtists() {
    final names = <String, String>{};
    final counts = <String, int>{};
    final art = <String, String?>{};
    for (final t in widget.controller.realArtistHistory) {
      final rawName = t.artist.trim();
      if (rawName.isEmpty) continue;
      final cleanName = _canonicalArtistName(rawName);
      final key = cleanName.toLowerCase();
      final existing = names[key];
      if (existing == null || cleanName.length < existing.length) {
        names[key] = cleanName;
      }
      counts[key] = (counts[key] ?? 0) + 1;
      art.putIfAbsent(key, () => t.coverArt);
    }
    final entries = names.entries.toList()
      ..sort((a, b) => (counts[b.key] ?? 0).compareTo(counts[a.key] ?? 0));
    final out = [
      for (final MapEntry(:key, value: name) in entries.take(10))
        _ArtistStat(
          name: name,
          plays: counts[key]!,
          mood: _kArtistMoods[key] ?? 'V-Pop',
          artUrl: _fetchedArtistAvatars[key] ?? art[key],
        ),
    ];
    if (out.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _hydrateArtistAvatars(out);
      });
    }
    return out;
  }

  List<TrackItem> _tracksBy(Set<String> artists) => [
    for (final t in widget.controller.realArtistHistory)
      if (artists.contains(t.artist.trim().toLowerCase()) ||
          artists.contains(_canonicalArtistName(t.artist).toLowerCase()))
        t,
  ];

  Future<void> _playAll(List<TrackItem> tracks) =>
      widget.controller.playTrack(tracks.first, queue: tracks);

  Future<void> _playArtistMix(_ArtistStat artist) async {
    final tracks = widget.controller.getCachedArtistMix(
      artist.name,
      seedTracks: _tracksBy({artist.name.toLowerCase()}),
    );
    await (tracks.isNotEmpty ? _playAll(tracks) : _playMood(artist.mood));
  }

  Future<void> _playMood(String mood) async {
    final c = widget.controller;
    await c.loadSmartDj(mood);
    // Người dùng đã chọn tâm trạng khác trong lúc chờ tải.
    if (c.selectedMood != mood) return;
    if (c.smartDjTracks.isNotEmpty) {
      await _playAll(c.smartDjTracks);
    } else {
      c.setSection(NavSection.search);
      await c.search('$mood mix');
    }
  }

  void _searchFor(String query) {
    final c = widget.controller;
    c.setSection(NavSection.search);
    c.search(query, filter: 'all');
  }

  void _openArtistMix(
    _ArtistStat artist, [
    List<_ArtistStat> guests = const [],
  ]) {
    final c = widget.controller;
    final cached = c.getCachedArtistMix(
      artist.name,
      seedTracks: [
        ..._tracksBy({artist.name.toLowerCase()}),
        ..._tracksBy({for (final g in guests) g.name.toLowerCase()}),
      ],
    );
    final tracks = cached.isNotEmpty
        ? cached
        : c.realArtistHistory.take(12).toList();
    showAlbumMixModal(
      context,
      c,
      badgeLabel: guests.isEmpty ? 'ALBUM MIX' : 'SPY MIX',
      title: '${artist.name} Mix',
      subtitle: guests.isEmpty
          ? tr(
              'Những bài của ${artist.name} bạn nghe nhiều nhất',
              'Your most played songs by ${artist.name}',
            )
          : [artist, ...guests].map((a) => a.name).join(', '),
      artistName: artist.name,
      accent: c.palette.accent,
      coverUrl:
          artist.artUrl ?? (tracks.isNotEmpty ? tracks.first.coverArt : null),
      tracks: tracks,
    );
  }

  void _openDailyMix(_DailyMix mix) {
    showAlbumMixModal(
      context,
      widget.controller,
      badgeLabel: 'DAILY MIX ${mix.number.toString().padLeft(2, '0')}',
      title: mix.title,
      subtitle: mix.artists.join(', '),
      artistName: mix.artists.first,
      accent: widget.controller.palette.accent,
      coverUrl: mix.coverUrl,
      tracks: mix.tracks,
    );
  }

  /// Chia nhạc đã nghe thành nhiều mix, mỗi nghệ sĩ nằm trọn trong một mix.
  List<_DailyMix> _buildDailyMixes() {
    final c = widget.controller;
    final seenIds = <String>{};
    final byArtist = <String, List<TrackItem>>{};
    for (final t in [
      ...c.realArtistHistory,
      ...c.favorites,
      ...c.smartDjTracks,
    ]) {
      if (t.id.isEmpty || !seenIds.add(t.id) || c.isNonArtistTrack(t)) continue;
      final key = t.artist.split(',').first.trim().toLowerCase();
      byArtist.putIfAbsent(key, () => []).add(t);
    }
    final groups = byArtist.values.toList();
    final count = math.min(6, groups.length);
    return [
      for (var i = 0; i < count; i++)
        _makeDailyMix(i, [
          for (var g = i; g < groups.length; g += count) ...groups[g],
        ]),
    ];
  }

  _DailyMix _makeDailyMix(int index, List<TrackItem> pool) {
    final tracks = pool.take(12).toList();
    final artists = <String>{
      for (final t in tracks)
        if (t.artist.trim().isNotEmpty) t.artist.trim(),
    };
    return _DailyMix(
      number: index + 1,
      title: _dailyMixTitles[index],
      artists: artists.isEmpty ? const ['Spytify'] : artists.take(3).toList(),
      tracks: tracks,
      coverUrl: tracks
          .map((t) => t.coverArt?.trim() ?? '')
          .where((url) => url.isNotEmpty)
          .firstOrNull,
    );
  }

  /// Chỉ hiện bài của mục đang chọn, không lấy bài khác lấp vào.
  Widget _buildTrending(double size) {
    final c = widget.controller;
    final p = c.palette;
    final tracks = c.smartDjTracks;
    if (tracks.isNotEmpty) {
      return _buildShelf([
        for (final track in tracks)
          _CoverCard(
            palette: p,
            size: size,
            title: track.title,
            subtitle: track.artist,
            url: track.coverArt,
            onTap: () => c.playTrack(track, queue: tracks),
          ),
      ], size);
    }
    return SizedBox(
      height: size + 58,
      child: Center(
        child: c.smartDjFailed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr(
                      'Chưa tải được bảng xếp hạng này.',
                      "Couldn't load this chart.",
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: p.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => c.loadSmartDj(c.selectedMood),
                    child: Text(tr('Thử lại', 'Try again')),
                  ),
                ],
              )
            : CircularProgressIndicator(color: p.accent),
      ),
    );
  }

  Widget _buildShelf(List<Widget> cards, double size) => SpyShelf(
    palette: widget.controller.palette,
    height: size + 58,
    padding: EdgeInsets.zero,
    itemCount: cards.length,
    itemBuilder: (_, index) => cards[index],
  );

  Widget _buildMoodPicker() => Builder(
    builder: (anchor) => SpyChoicePill(
      palette: widget.controller.palette,
      label: widget.compact
          ? widget.controller.selectedMood
          : _moodLabel(widget.controller.selectedMood),
      selected: false,
      trailing: Icons.expand_more_rounded,
      onTap: () => _pickMood(anchor),
    ),
  );

  Future<void> _pickMood(BuildContext anchor) async {
    final c = widget.controller;
    final picked = await showSpyAnchoredPopover<String>(
      anchorContext: anchor,
      palette: c.palette,
      minWidth: 220,
      items: [
        for (final mood in _kSmartDjMoods)
          SpyPopoverItem(
            value: mood,
            label: _moodLabel(mood),
            selected: c.selectedMood == mood,
          ),
      ],
    );
    if (picked != null) await c.loadSmartDj(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final compact = widget.compact;
    final artists = _buildArtists();
    final hasHistory = artists.isNotEmpty;
    final cardSize = compact ? 150.0 : 172.0;
    final gap = SizedBox(height: compact ? 26 : 34);
    final friends = _FriendsCard(controller: c, onFind: _searchFor);

    final mixes = hasHistory ? _buildDailyMixes() : const <_DailyMix>[];
    final first = _Section(
      palette: p,
      title: hasHistory
          ? tr('Hồ sơ nhạc hôm nay', "Today's music file")
          : tr('Đang thịnh hành', 'Trending now'),
      compact: compact,
      trailing: hasHistory ? null : _buildMoodPicker(),
      child: !hasHistory
          ? _buildTrending(cardSize)
          : _buildShelf([
              for (final mix in mixes)
                _CoverCard(
                  palette: p,
                  size: cardSize,
                  title: mix.title,
                  subtitle: mix.artists.join(', '),
                  url: mix.coverUrl,
                  artLabel: mix.artists.first,
                  onTap: () => _openDailyMix(mix),
                  onPlay: () => _playAll(mix.tracks),
                ),
            ], cardSize),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final beside = !compact && box.maxWidth >= 1040;
        final upNext = c.snapshot.hasTrack && !c.isLiveStream
            ? _UpNextCard(controller: c, count: beside ? 3 : 1)
            : null;
        final trending = _Section(
          palette: p,
          title: tr('Đang thịnh hành', 'Trending now'),
          compact: compact,
          trailing: _buildMoodPicker(),
          child: _buildTrending(cardSize),
        );
        // Cột phải có thêm bài tiếp theo thì cao hơn một hàng bìa nhạc.
        final trendingBeside = beside && upNext != null && hasHistory;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 4,
            0,
            compact ? 0 : 16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            // Bấm vào chỗ trống của phần mở đầu là đổi sóng; các nút bên trong
            // vẫn nhận lượt bấm của mình trước.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (tap) => c.nextWave(tap.globalPosition),
              child: _Hero(
                controller: c,
                compact: compact,
                hasHistory: hasHistory,
                onPlay: () => _playMood(c.selectedMood),
                onMood: c.loadSmartDj,
                onMoreMoods: _pickMood,
              ),
            ),
            SizedBox(height: compact ? 24 : 20),
            if (beside)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        first,
                        if (trendingBeside) ...[gap, trending],
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 330,
                    child: Column(
                      children: [
                        if (upNext != null) ...[
                          upNext,
                          const SizedBox(height: 16),
                        ],
                        friends,
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              if (upNext != null) ...[
                Padding(
                  padding: EdgeInsets.only(right: compact ? 16 : 0),
                  child: upNext,
                ),
                gap,
              ],
              first,
              gap,
              Padding(
                padding: EdgeInsets.only(right: compact ? 16 : 0),
                child: friends,
              ),
            ],
            if (hasHistory) ...[
              gap,
              if (!trendingBeside) ...[trending, gap],
              _Section(
                palette: p,
                title: tr('Nghệ sĩ nghe nhiều', 'Top artists'),
                compact: compact,
                child: _buildShelf([
                  for (final artist in artists)
                    _CoverCard(
                      palette: p,
                      size: cardSize,
                      round: true,
                      title: artist.name,
                      subtitle: tr(
                        '${artist.plays} lượt nghe',
                        '${artist.plays} plays',
                      ),
                      url: artist.artUrl,
                      artLabel: artist.name,
                      onTap: () => _openArtistMix(artist),
                      onPlay: () => _playArtistMix(artist),
                    ),
                ], cardSize),
              ),
              if (artists.length > 1) ...[
                gap,
                _Section(
                  palette: p,
                  title: tr('Mix nhiều nghệ sĩ', 'Mixes from several artists'),
                  compact: compact,
                  child: _buildShelf([
                    for (var i = 0; i < artists.length; i++)
                      _buildGroupMixCard(artists, i, cardSize),
                  ], cardSize),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _buildGroupMixCard(List<_ArtistStat> artists, int index, double size) {
    final group = [
      for (var k = 0; k < math.min(4, artists.length); k++)
        artists[(index + k) % artists.length],
    ];
    return _CoverCard(
      palette: widget.controller.palette,
      size: size,
      title: '${group.first.name} Mix',
      subtitle: group.skip(1).map((a) => a.name).join(', '),
      art: group.length < 4
          ? null
          : _Collage(palette: widget.controller.palette, artists: group),
      url: group.first.artUrl,
      artLabel: group.first.name,
      onTap: () => _openArtistMix(group.first, group.sublist(1)),
      onPlay: () => _playArtistMix(group.first),
    );
  }
}

/// Phần mở đầu: tên người nghe, nút phát, tâm trạng và logo hạt.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.controller,
    required this.compact,
    required this.hasHistory,
    required this.onPlay,
    required this.onMood,
    required this.onMoreMoods,
  });

  final FerrumController controller;
  final bool compact;
  final bool hasHistory;
  final VoidCallback onPlay;
  final ValueChanged<String> onMood;
  final ValueChanged<BuildContext> onMoreMoods;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final displayName = c.authSession.displayName.trim();
    final name = c.authSession.authenticated && displayName.isNotEmpty
        ? displayName
        : tr('bạn', 'you');
    // Tên càng dài chữ càng nhỏ để không đè lên logo.
    final scale = name.length <= 9 ? 1.0 : (name.length <= 16 ? 0.72 : 0.54);
    final titleStyle = spyDisplayStyle(
      p,
      size: (compact ? 52 : 88) * scale,
      weight: FontWeight.w800,
    ).copyWith(height: 1.06);

    final playButton = SpyPillButton(
      palette: p,
      primary: true,
      height: 56,
      busy: c.smartDjLoading && !snap.hasTrack,
      label: snap.isPlaying
          ? tr('Tạm dừng', 'Pause')
          : (snap.hasTrack ? tr('Phát tiếp', 'Resume') : tr('Phát', 'Play')),
      icon: snap.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
      onTap: snap.hasTrack ? c.togglePause : onPlay,
    );
    final play = TourTarget(spot: TourSpot.play, child: playButton);
    final isQuick = _kQuickMoods.any((m) => m.$1 == c.selectedMood);
    final moods = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (mood, label) in _kQuickMoods)
          SpyChoicePill(
            palette: p,
            label: label,
            selected: c.selectedMood == mood,
            onTap: () => onMood(mood),
          ),
        Builder(
          builder: (anchor) => SpyChoicePill(
            palette: p,
            label: isQuick ? tr('Thêm', 'More') : c.selectedMood,
            selected: !isQuick,
            trailing: Icons.expand_more_rounded,
            onTap: () => onMoreMoods(anchor),
          ),
        ),
      ],
    );
    final copy = [
      Text(
        tr('Tần số\ncủa $name', 'Tuned for\n$name'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: titleStyle,
      ),
      const SizedBox(height: 8),
      Text(
        hasHistory
            ? tr(
                'Sóng riêng, dò theo gu nghe của bạn.',
                'A private wave, tuned to what you play.',
              )
            : tr(
                'Nghe bài đầu tiên, Spytify sẽ dò ra gu của bạn.',
                'Play your first song and Spytify will find your taste.',
              ),
        style: TextStyle(fontSize: compact ? 16 : 18, color: p.textPrimary),
      ),
      SizedBox(height: compact ? 16 : 24),
    ];

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Center(
                  heightFactor: 1,
                  child: _WaveTapHint(
                    child: TourTarget(
                      spot: TourSpot.wave,
                      child: SpyGrainLogo(controller: c, width: 220),
                    ),
                  ),
                ),
                WaveNameTag(controller: c),
              ],
            ),
          ),
          ...copy,
          play,
          const SizedBox(height: 12),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: moods),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final logo = math.min(box.maxWidth * 0.36, 420.0);
        final showLogo = logo >= 300;
        return Stack(
          children: [
            // Giữ đủ chỗ cho cả logo để các thẻ bên dưới không che mất.
            if (showLogo)
              SizedBox(
                height: SpyGrainLogo.sizeOf(context, logo).height,
                width: double.infinity,
              ),
            if (showLogo)
              Positioned(
                right: 0,
                top: 0,
                child: _WaveTapHint(
                  child: TourTarget(
                    spot: TourSpot.wave,
                    child: SpyGrainLogo(controller: c, width: logo),
                  ),
                ),
              ),
            Positioned(
              right: 0,
              bottom: 8,
              width: showLogo ? logo : box.maxWidth,
              child: Center(child: WaveNameTag(controller: c)),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 34, bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...copy,
                  Row(
                    children: [
                      play,
                      const SizedBox(width: 12),
                      Flexible(
                        child: SpyGlass(
                          palette: p,
                          blurEnabled: !c.profile.lowPowerEffects,
                          radius: 28,
                          rim: 6,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: moods,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _WaveTapHint extends StatelessWidget {
  const _WaveTapHint({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tr('Bấm để đổi sóng', 'Click to change the wave'),
    triggerMode: TooltipTriggerMode.manual,
    child: MouseRegion(cursor: SystemMouseCursors.click, child: child),
  );
}

class _Section extends StatelessWidget {
  const _Section({
    required this.palette,
    required this.title,
    required this.compact,
    required this.child,
    this.trailing,
  });

  final SpyPalette palette;
  final String title;
  final bool compact;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: spyDisplayStyle(palette, size: compact ? 26 : 30),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            ],
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

/// Bìa vuông hoặc tròn kèm hai dòng chữ. Rê chuột vào thì hiện nút phát ngay.
class _CoverCard extends StatefulWidget {
  const _CoverCard({
    required this.palette,
    required this.size,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onPlay,
    this.url,
    this.artLabel,
    this.art,
    this.round = false,
  });

  final SpyPalette palette;
  final double size;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Phát thẳng, không mở bảng chi tiết.
  final VoidCallback? onPlay;
  final String? url;
  final String? artLabel;

  /// Thay cho ảnh từ [url], ví dụ ảnh ghép nhiều nghệ sĩ.
  final Widget? art;
  final bool round;

  @override
  State<_CoverCard> createState() => _CoverCardState();
}

class _CoverCardState extends State<_CoverCard> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final p = w.palette;
    final radius = w.round ? w.size / 2 : 26.0;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: SizedBox(
        width: w.size,
        child: Stack(
          children: [
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: w.onTap,
                borderRadius: BorderRadius.circular(radius),
                child: Column(
                  crossAxisAlignment: w.round
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    SizedBox.square(
                      dimension: w.size,
                      child: w.art == null
                          ? SpyArt(
                              palette: p,
                              url: w.url,
                              label: w.artLabel ?? w.title,
                              radius: radius,
                            )
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(radius),
                              child: w.art,
                            ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        w.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        w.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (w.onPlay != null && _hovering)
              Positioned(
                right: 10,
                top: w.size - 54,
                child: IconButton.filled(
                  tooltip: tr('Phát ${w.title}', 'Play ${w.title}'),
                  onPressed: w.onPlay,
                  style: IconButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    fixedSize: const Size.square(44),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Collage extends StatelessWidget {
  const _Collage({required this.palette, required this.artists});

  final SpyPalette palette;
  final List<_ArtistStat> artists;

  Widget _tile(_ArtistStat artist) => Expanded(
    child: SizedBox.expand(
      child: SpyArt(
        palette: palette,
        url: artist.artUrl,
        label: artist.name,
        radius: 0,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var row = 0; row < 2; row++)
          Expanded(
            child: Row(
              children: [_tile(artists[row * 2]), _tile(artists[row * 2 + 1])],
            ),
          ),
      ],
    );
  }
}

/// Bạn bè đang nghe gì ngay lúc này, chạm vào để tìm đúng bài đó.
/// Các bài sẽ phát tiếp. Bấm vào một bài để nghe ngay.
class _UpNextCard extends StatelessWidget {
  const _UpNextCard({required this.controller, required this.count});

  final FerrumController controller;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final next = c.upcomingQueueIndexes(count);
    final shuffled = snap.shuffle && c.queue.length > 1;
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 32,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Tiếp theo', 'Up next'),
                      style: spyDisplayStyle(p, size: 26),
                    ),
                  ),
                  TextButton(
                    onPressed: () => showQueueModal(context, c),
                    style: TextButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      minimumSize: const Size(44, 44),
                      textStyle: const TextStyle(
                        fontFamily: 'Be Vietnam Pro',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(tr('Hàng chờ', 'Queue')),
                  ),
                ],
              ),
              if (next.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                  child: Text(
                    shuffled
                        ? tr(
                            'Đang phát ngẫu nhiên. Bài kế được chọn khi bài này hết.',
                            'Shuffle is on. The next song is picked when this one ends.',
                          )
                        : tr(
                            'Đây là bài cuối trong hàng chờ.',
                            'This is the last song in the queue.',
                          ),
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: p.textSecondary,
                    ),
                  ),
                )
              else
                for (final index in next) _buildTrack(p, index),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTrack(SpyPalette p, int index) {
    final track = controller.queue[index];
    final repeating = index == controller.snapshot.queueIndex;
    return InkWell(
      onTap: () => controller.playQueueIndex(index),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 48,
              child: SpyArt(
                palette: p,
                url: track.coverArt,
                label: track.artist,
                radius: 12,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    repeating
                        ? tr('Đang lặp lại bài này', 'Repeating this song')
                        : track.artist,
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
    );
  }
}

class _FriendsCard extends StatelessWidget {
  const _FriendsCard({required this.controller, required this.onFind});

  final FerrumController controller;
  final ValueChanged<String> onFind;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final friends = c.listeningFriends.take(4).toList();
    final signedIn = c.authSession.authenticated;
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 32,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  tr('Bạn bè đang nghe', 'Friends listening'),
                  style: spyDisplayStyle(p, size: 26),
                ),
              ),
              const SizedBox(height: 4),
              if (friends.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        signedIn
                            ? tr(
                                'Chưa có ai mở nhạc. Khi bạn bè nghe bài nào, bài đó hiện ở đây.',
                                'Nobody is playing music yet. Songs your friends play show up here.',
                              )
                            : tr(
                                'Đăng nhập để thấy bạn bè đang nghe bài gì.',
                                'Sign in to see what your friends are playing.',
                              ),
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.45,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SpyPillButton(
                        palette: p,
                        label: signedIn
                            ? tr('Mở Spy Jam', 'Open Spy Jam')
                            : tr('Đăng nhập', 'Sign in'),
                        onTap: signedIn
                            ? () => c.setSection(NavSection.spyjam)
                            : () => showAuthModal(context, c),
                      ),
                    ],
                  ),
                )
              else
                for (final friend in friends) _buildFriend(p, friend),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFriend(SpyPalette p, PeerPresenceState friend) {
    final listening = friend.listening!.trim();
    final name = friend.displayName.trim().isEmpty
        ? friend.username
        : friend.displayName.trim();
    return Tooltip(
      message: tr('Tìm bài $listening', 'Find $listening'),
      child: InkWell(
        onTap: () => onFind(listening),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 44,
                child: SpyArt(
                  palette: p,
                  url: friend.avatarUrl,
                  label: friend.username,
                  radius: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      listening,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.graphic_eq_rounded, size: 20, color: p.textPrimary),
            ],
          ),
        ),
      ),
    );
  }
}
