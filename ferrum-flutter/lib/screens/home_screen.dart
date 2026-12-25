import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/services/artist_avatar_service.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/album_mix_modal.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';
import 'package:spytify_ferrum/widgets/shelf_carousel.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

class _ArtistSeed {
  const _ArtistSeed(this.name, this.plays, this.song, this.accent, this.mood);
  final String name;
  final int plays;
  final String song;
  final Color accent;
  final String mood;
}

const List<_ArtistSeed> _kArtistSeeds = [
  _ArtistSeed(
    'Sơn Tùng M-TP',
    24,
    'Đừng Làm Trái Tim Anh Đau',
    Color(0xFFFF9E7D),
    'V-Pop',
  ),
  _ArtistSeed('Bruno Mars', 19, 'Die With A Smile', Color(0xFFD79EFF), 'US-UK'),
  _ArtistSeed(
    'Billie Eilish',
    16,
    'Birds of a Feather',
    Color(0xFFFFE066),
    'US-UK',
  ),
  _ArtistSeed('Vũ.', 14, 'Bước Qua Mùa Cô Đơn', Color(0xFFA8B4FF), 'V-Pop'),
  _ArtistSeed('Taylor Swift', 18, 'Cruel Summer', Color(0xFF7EE8A2), 'US-UK'),
  _ArtistSeed('HIEUTHUHAI', 12, 'Nước Ngoài', Color(0xFFFF9EBC), 'V-Pop'),
  _ArtistSeed('ROSÉ', 15, 'APT.', Color(0xFF7FD4FF), 'US-UK'),
  _ArtistSeed('Joji', 14, 'Glimpse of Us', Color(0xFFFFC078), 'Lo-fi Chill'),
  _ArtistSeed('YOASOBI', 11, 'Idol', Color(0xFFFF9E7D), 'US-UK'),
  _ArtistSeed('NewJeans', 14, 'Super Shy', Color(0xFFD79EFF), 'US-UK'),
];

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

class _ArtistStat {
  const _ArtistStat({
    required this.name,
    required this.plays,
    required this.topSong,
    required this.accent,
    required this.mood,
    this.artUrl,
  });

  final String name;
  final int plays;
  final String topSong;
  final Color accent;
  final String mood;
  final String? artUrl;
}

class _TrendFallback {
  const _TrendFallback(this.title, this.artist, this.duration, this.accent);
  final String title;
  final String artist;
  final String duration;
  final Color accent;
}

const List<_TrendFallback> _kTrendFallback = [
  _TrendFallback(
    'Die With A Smile',
    'Lady Gaga & Bruno Mars',
    '4:11',
    Color(0xFFFBBF24),
  ),
  _TrendFallback(
    'APT. (feat. Bruno Mars)',
    'ROSÉ & Bruno Mars',
    '2:53',
    Color(0xFFFF6A88),
  ),
  _TrendFallback('Espresso', 'Sabrina Carpenter', '2:55', Color(0xFFFF6A88)),
  _TrendFallback(
    'Birds of a Feather',
    'Billie Eilish',
    '3:30',
    Color(0xFFFF6A88),
  ),
  _TrendFallback('Cruel Summer', 'Taylor Swift', '2:58', Color(0xFFFF6A88)),
  _TrendFallback('Beautiful Things', 'Benson Boone', '3:00', Color(0xFFFF6A88)),
  _TrendFallback('Lose Control', 'Teddy Swims', '3:30', Color(0xFFFF6A88)),
  _TrendFallback('Blinding Lights', 'The Weeknd', '3:20', Color(0xFFFF6A88)),
  _TrendFallback('Houdini', 'Dua Lipa', '3:05', Color(0xFFFF6A88)),
  _TrendFallback('Taste', 'Sabrina Carpenter', '2:37', Color(0xFFFF6A88)),
];

class _DailyMixSpec {
  const _DailyMixSpec(
    this.number,
    this.title,
    this.artists,
    this.count,
    this.accent,
    this.mood,
  );
  final String number;
  final String title;
  final String artists;
  final int count;
  final Color accent;
  final String mood;
}

const List<_DailyMixSpec> _kDailyMixSpecs = [
  _DailyMixSpec(
    '01',
    'Giai điệu hôm nay',
    'Sơn Tùng M-TP, HIEUTHUHAI, ROSÉ và nhiều hơn nữa',
    14,
    Color(0xFF00E5FF),
    'V-Pop',
  ),
  _DailyMixSpec(
    '02',
    'Khám phá trong ngày',
    'Billie Eilish, LXNGVX, Petit Biscuit và nhiều hơn nữa',
    14,
    Color(0xFFFF6B9D),
    'US-UK',
  ),
  _DailyMixSpec(
    '03',
    'Chill & Thư giãn',
    'Sia, Kudasai, JVKE và nhiều hơn nữa',
    14,
    Color(0xFF5EEAD4),
    'Lo-fi Chill',
  ),
  _DailyMixSpec(
    '04',
    'Bùng nổ năng lượng',
    'Hensonn, Kendrick Lamar, Kordhell và nhiều hơn nữa',
    12,
    Color(0xFFFACC15),
    'Gaming',
  ),
  _DailyMixSpec(
    '05',
    'Tuyển chọn Á - Âu',
    'HIEUTHUHAI, Lady Gaga, Tăng Duy Tân và nhiều hơn nữa',
    14,
    Color(0xFFC084FC),
    'V-Pop',
  ),
  _DailyMixSpec(
    '06',
    'Nghe lại yêu thích',
    'Petit Biscuit, aespa, Lady Gaga và nhiều hơn nữa',
    14,
    Color(0xFFFB923C),
    'US-UK',
  ),
  _DailyMixSpec(
    '07',
    'Lái xe đêm',
    'Mr.Kitty, Kavinsky, Kudasai và nhiều hơn nữa',
    14,
    Color(0xFFA3E635),
    'Synthwave',
  ),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _heroIndex = 0;
  final Map<String, String> _fetchedArtistAvatars = {};
  final Set<String> _artistAvatarAttempted = {};

  @override
  void initState() {
    super.initState();
    if (widget.controller.smartDjTracks.isEmpty &&
        !widget.controller.smartDjLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.controller.loadSmartDj(widget.controller.selectedMood);
        }
      });
    }
  }

  void _hydrateArtistAvatars(FerrumController c, List<_ArtistStat> artists) {
    if (!c.rustReady) return;
    for (final a in artists) {
      final key = a.name.toLowerCase();
      if (_artistAvatarAttempted.contains(key)) continue;
      _artistAvatarAttempted.add(key);
      final cached = ArtistAvatarService.cached(a.name);
      if (cached != null) {
        _fetchedArtistAvatars[key] = cached;
        continue;
      }
      ArtistAvatarService.fetch(a.name).then((url) {
        if (!mounted || url == null || url.isEmpty) return;
        setState(() {
          _fetchedArtistAvatars[key] = url;
        });
      });
    }
  }

  List<_ArtistStat> _buildArtists(FerrumController c) {
    final counts = <String, int>{};
    final songs = <String, String>{};
    final art = <String, String?>{};
    final order = <String>[];
    final loweredSeeds = {
      for (final s in _kArtistSeeds) s.name.toLowerCase(): s,
    };
    for (final t in c.realArtistHistory) {
      final name = t.artist.trim();
      if (name.isEmpty || c.isNonArtistTrack(t)) continue;
      final key = name.toLowerCase();
      if (!counts.containsKey(key)) order.add(name);
      counts[key] = (counts[key] ?? 0) + 1;
      songs.putIfAbsent(key, () => t.title);
      art.putIfAbsent(key, () => t.coverArt);
    }
    final out = <_ArtistStat>[];
    for (final name in order) {
      if (out.length >= 10) break;
      final key = name.toLowerCase();
      final seed =
          loweredSeeds[key] ?? _kArtistSeeds[out.length % _kArtistSeeds.length];
      out.add(
        _ArtistStat(
          name: name,
          plays: counts[key] ?? 1,
          topSong: songs[key] ?? seed.song,
          accent: seed.accent,
          mood: seed.mood,
          artUrl: _fetchedArtistAvatars[key] ?? art[key],
        ),
      );
    }
    if (out.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _hydrateArtistAvatars(c, out);
      });
    }
    return out;
  }

  String _handle(FerrumController c) {
    final name = c.authSession.displayName.trim();
    return '@${name.isEmpty ? 'ferrum' : name.toLowerCase()}';
  }

  List<TrackItem> _artistTracks(FerrumController c, String artist) {
    final key = artist.toLowerCase();
    return c.realArtistHistory
        .where((t) => t.artist.trim().toLowerCase() == key)
        .toList();
  }

  Future<void> _playArtistMix(FerrumController c, _ArtistStat stat) async {
    final own = _artistTracks(c, stat.name);
    final tracks = c.getCachedArtistMix(stat.name, seedTracks: own);
    if (tracks.isNotEmpty) {
      await c.playTrack(tracks.first, queue: tracks);
      return;
    }
    await _playMood(c, stat.mood);
  }

  Future<void> _playMood(FerrumController c, String mood) async {
    await c.loadSmartDj(mood);
    final tracks = c.smartDjTracks;
    if (tracks.isNotEmpty) {
      await c.playTrack(tracks.first, queue: tracks);
    } else {
      await c.search('$mood mix');
      c.setSection(NavSection.search);
    }
  }

  void _openArtistModal(FerrumController c, _ArtistStat stat) {
    final own = _artistTracks(c, stat.name);
    final cached = c.getCachedArtistMix(stat.name, seedTracks: own);
    final tracks = cached.isNotEmpty
        ? cached
        : c.realArtistHistory.take(12).toList();
    showAlbumMixModal(
      context,
      c,
      badgeLabel: 'ALBUM MIX',
      title: '${stat.name} Mix',
      subtitle: 'Tuyển tập những bài hát được nghe nhiều nhất của ${stat.name}',
      artistName: stat.name,
      accent: stat.accent,
      coverUrl: stat.artUrl ?? (tracks.isNotEmpty ? tracks.first.coverArt : null),
      tracks: tracks,
    );
  }

  void _openTopMixModal(
    FerrumController c,
    _ArtistStat artist,
    List<String> sideArtists,
  ) {
    final own = _artistTracks(c, artist.name);
    final sideSet = sideArtists.map((e) => e.toLowerCase()).toSet();
    final extra = c.realArtistHistory
        .where((t) => sideSet.contains(t.artist.trim().toLowerCase()))
        .toList();
    final combined = c.getCachedArtistMix(
      artist.name,
      seedTracks: <TrackItem>[...own, ...extra],
    );
    final tracks = combined.isNotEmpty
        ? combined
        : c.realArtistHistory.take(15).toList();
    showAlbumMixModal(
      context,
      c,
      badgeLabel: 'SPY MIX',
      title: '${artist.name} Mix',
      subtitle: '${artist.name}, ${sideArtists.join(', ')} và nhiều hơn nữa',
      artistName: artist.name,
      accent: artist.accent,
      coverUrl: artist.artUrl ?? (tracks.isNotEmpty ? tracks.first.coverArt : null),
      tracks: tracks,
    );
  }

  List<
    ({
      _DailyMixSpec spec,
      List<TrackItem> tracks,
      String? coverUrl,
      String artistsLabel,
    })
  >
  _buildDynamicDailyMixes(FerrumController c) {
    final seenIds = <String>{};
    final pool = <TrackItem>[];
    for (final t in [...c.realArtistHistory, ...c.favorites, ...c.smartDjTracks]) {
      if (t.id.isEmpty || !seenIds.add(t.id)) continue;
      if (c.isNonArtistTrack(t)) continue;
      pool.add(t);
    }
    if (pool.isEmpty) return const [];

    // Cluster tracks by primary artist so each Daily Mix has coherent artists.
    final byArtist = <String, List<TrackItem>>{};
    for (final t in pool) {
      final key = t.artist.split(',').first.trim().toLowerCase();
      final bucket = key.isEmpty ? 'unknown' : key;
      byArtist.putIfAbsent(bucket, () => []).add(t);
    }
    final artistGroups = byArtist.values.toList();
    final targetCount = _kDailyMixSpecs.length.clamp(
      1,
      artistGroups.length < pool.length ? artistGroups.length : pool.length,
    );
    final mixCount = targetCount.clamp(1, 6);
    final buckets = List<List<TrackItem>>.generate(mixCount, (_) => []);

    for (var i = 0; i < artistGroups.length; i++) {
      final dst = buckets[i % mixCount];
      dst.addAll(artistGroups[i]);
    }

    // If a bucket only got 1–2 tracks, top it up with distinct remaining tracks.
    final out =
        <
          ({
            _DailyMixSpec spec,
            List<TrackItem> tracks,
            String? coverUrl,
            String artistsLabel,
          })
        >[];
    for (var i = 0; i < mixCount; i++) {
      final raw = buckets[i];
      if (raw.isEmpty) continue;
      final mixTracks = raw.take(12).toList();
      final coverTrack = mixTracks.firstWhere(
        (t) => (t.coverArt ?? '').trim().isNotEmpty,
        orElse: () => mixTracks.first,
      );
      final coverUrl = (coverTrack.coverArt ?? '').trim().isNotEmpty
          ? coverTrack.coverArt!.trim()
          : null;
      final uniqueArtists = <String>[];
      final seenArtists = <String>{};
      for (final t in mixTracks) {
        final a = t.artist.trim();
        if (a.isEmpty) continue;
        if (seenArtists.add(a.toLowerCase())) {
          uniqueArtists.add(a);
          if (uniqueArtists.length >= 3) break;
        }
      }
      final artistsLabel = uniqueArtists.isEmpty
          ? _kDailyMixSpecs[i].artists
          : (uniqueArtists.length >= 3
                ? '${uniqueArtists.join(', ')} và nhiều hơn nữa'
                : uniqueArtists.join(', '));
      out.add((
        spec: _kDailyMixSpecs[i],
        tracks: mixTracks,
        coverUrl: coverUrl,
        artistsLabel: artistsLabel,
      ));
    }
    return out;
  }

  void _openDailyMixModal(
    FerrumController c,
    _DailyMixSpec spec, {
    required List<TrackItem> tracks,
    String? coverUrl,
    required String artistsLabel,
  }) {
    showAlbumMixModal(
      context,
      c,
      badgeLabel: 'DAILY MIX ${spec.number}',
      title: spec.title,
      subtitle: artistsLabel,
      artistName: spec.mood,
      accent: spec.accent,
      coverUrl: coverUrl,
      tracks: tracks,
    );
  }

  String _moodLabel(String mood) {
    return switch (mood) {
      'US-UK' => 'Billboard US/UK Hot 100',
      'UK Top 40' => 'UK Top 40',
      'V-Pop' => 'V-Pop Thịnh Hành',
      'K-Pop' => 'K-Pop Viral & Hits',
      'J-Pop' => 'J-Pop & Anime',
      'Pop Hits' => 'Pop Toàn Cầu',
      'Rap / Hip-Hop' => 'Hip-Hop & Rap',
      'R&B / Soul' => 'R&B & Soul',
      'EDM' => 'EDM & Dance',
      'Rock / Indie' => 'Rock & Alternative',
      'Ballad' => 'Ballad Việt',
      'Latin' => 'Latin & Reggaeton',
      'Acoustic' => 'Acoustic & Indie',
      'Lo-fi Chill' => 'Lo-Fi & Chill',
      _ => mood,
    };
  }

  List<TrackItem> _trendingTracks(FerrumController c) {
    if (c.smartDjTracks.length >= 4) return c.smartDjTracks;
    final realHist = c.realArtistHistory;
    if (realHist.length >= 4) return realHist.take(10).toList();
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final artists = _buildArtists(c);
    final hasHistory = artists.isNotEmpty;
    final hero = hasHistory
        ? artists[_heroIndex.clamp(0, artists.length - 1)]
        : null;
    final heroIndex = hasHistory ? _heroIndex.clamp(0, artists.length - 1) : 0;
    final handle = _handle(c);
    final trending = _trendingTracks(c);

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 28),
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: p.accent.withValues(alpha: 0.082),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.accent.withValues(alpha: 0.19)),
              ),
              child: Text(
                'Trang chủ & Smart DJ',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,

                  color: p.accent,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Dành riêng cho',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,

                color: p.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              handle,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Khám phá âm nhạc cùng Smart DJ',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 14),
        if (!hasHistory)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            decoration: BoxDecoration(
              color: p.surface.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.accent.withValues(alpha: 0.3)),
                  ),
                  alignment: Alignment.center,
                  child: SpyIcon('headphones', size: 20, color: p.accent),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bắt đầu hành trình âm nhạc của bạn',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Chọn một bài hát yêu thích ngay bây giờ — Spytify sẽ tự động tạo mix và gợi ý đúng gu dành riêng cho bạn.',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: () => c.setSection(NavSection.search),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    shape: const StadiumBorder(),
                  ),
                  icon: SpyIcon('search', size: 14, color: p.onAccent),
                  label: const Text(
                    'Tìm nhạc ngay',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          )
        else ...[
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 236),
          child: _HeroBillboard(
            palette: p,
            accentColor: hero!.accent,
            blurEnabled: p.isGlass && !c.profile.lowPowerEffects,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.082),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.19),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SpyIcon(
                                  'spytify_mark',
                                  size: 13,
                                  color: p.accent,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'ARTIST MIX • NGHỆ SĨ HAY NGHE',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.0,
                                    color: p.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x0FFFFFFF),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0x1AFFFFFF),
                              ),
                            ),
                            child: Text(
                              '#${heroIndex + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,

                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        hero.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 38,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.0,
                          height: 1.12,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${hero.plays}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const TextSpan(text: ' lượt nghe gần đây'),
                              ],
                            ),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '•',
                            style: TextStyle(fontSize: 13, color: p.textMuted),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              hero.topSong,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontStyle: FontStyle.italic,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          SpyHoverImpact(
                            scale: 1.05,
                            glowColor: p.accent,
                            glowAlpha: 0.40,
                            glowBlur: 20,
                            borderRadius: BorderRadius.circular(999),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: [
                                  BoxShadow(
                                    color: p.accent.withValues(alpha: 0.28),
                                    blurRadius: 18,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: FilledButton.icon(
                                onPressed: () => _playArtistMix(c, hero),
                                style: FilledButton.styleFrom(
                                  backgroundColor: p.accent,
                                  foregroundColor: p.onAccent,
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 11,
                                  ),
                                ),
                                icon: SpyIcon(
                                  'play',
                                  size: 14,
                                  color: p.onAccent,
                                ),
                                label: const Text(
                                  'Phát Album Mix',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SpyHoverImpact(
                            scale: 1.05,
                            glowColor: p.accent,
                            glowAlpha: 0.22,
                            glowBlur: 12,
                            borderRadius: BorderRadius.circular(999),
                            child: OutlinedButton(
                              onPressed: () => _openArtistModal(c, hero),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.textPrimary,
                                backgroundColor: p.isLight
                                    ? const Color(0xCCFFFFFF)
                                    : const Color(0x14FFFFFF),
                                side: BorderSide(color: p.borderStrong),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 11,
                                ),
                              ),
                              child: Text(
                                'Xem Mix',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                _HeroPoster(
                  palette: p,
                  accent: hero.accent,
                  artist: hero.name,
                  artUrl: hero.artUrl,
                  ribbonLabel: '${hero.name} Mix',
                  dots: artists.length,
                  activeDot: heroIndex,
                  onSelectDot: (index) => setState(() => _heroIndex = index),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        _SectionHeader(
          palette: p,
          leadingIcon: 'headphones',
          title: 'Your Top Artists',
          trailing: handle,
        ),
        const SizedBox(height: 8),
        SpyShelf(
          palette: p,
          height: 222,
          itemCount: artists.length.clamp(0, 10),
          itemBuilder: (context, index) {
            final artist = artists[index];
            return _HoverZoomCard(
              child: _TopArtistCard(
                palette: p,
                artist: artist,
                onTap: () => _openArtistModal(c, artist),
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        _SectionHeader(
          palette: p,
          title: 'Your top mix',
          trailing: 'Mix kết hợp nhiều nghệ sĩ',
        ),
        const SizedBox(height: 8),
        SpyShelf(
          palette: p,
          height: 214,
          itemCount: artists.length.clamp(0, 10),
          itemBuilder: (context, index) {
            final artist = artists[index];
            final sideEntries = [
              for (var i = 1; i <= 3; i++)
                artists[(index + i) % artists.length],
            ];
            final next = sideEntries.map((e) => e.name).toList();
            final sideArts = sideEntries.map((e) => e.artUrl).toList();
            return _HoverZoomCard(
              child: _TopMixCard(
                palette: p,
                artist: artist,
                sideArtists: next,
                sideArtUrls: sideArts,
                caption: '${artist.name}, ${next.join(', ')} và hơn thế nữa',
                onTap: () => _openTopMixModal(c, artist, next),
              ),
            );
          },
        ),
        ],
        const SizedBox(height: 28),
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: p.accent.withValues(alpha: 0.125),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: SpyIcon('trending-up', size: 16, color: p.accent),
            ),
            const SizedBox(width: 10),
            Text(
              'Top Trending',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(width: 10),
            Builder(
              builder: (moodCtx) => InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final picked = await showSpyAnchoredPopover<String>(
                    anchorContext: moodCtx,
                    palette: p,
                    minWidth: 210,
                    items: [
                      for (final mood in _kSmartDjMoods)
                        SpyPopoverItem<String>(
                          value: mood,
                          label: _moodLabel(mood),
                          selected: c.selectedMood == mood,
                        ),
                    ],
                  );
                  if (picked != null) _playMoodFor(c)(picked);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.isLight ? p.surface : const Color(0xE614141A),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _moodLabel(c.selectedMood),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      SpyIcon('chevron-down', size: 15, color: p.textMuted),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SpyShelf(
          palette: p,
          height: 222,
          itemCount: trending.isEmpty
              ? _kTrendFallback.length
              : trending.length,
          itemBuilder: (context, index) {
            if (trending.isNotEmpty) {
              final track = trending[index];
              return _TrendCard(
                palette: p,
                rank: index + 1,
                title: track.title,
                artist: track.artist,
                duration: _formatDuration(track.durationSecs.toInt()),
                accent: _kTrendFallback[index % _kTrendFallback.length].accent,
                coverArt: track.coverArt,
                onTap: () => c.playTrack(track, queue: trending),
              );
            }
            final spec = _kTrendFallback[index];
            return _TrendCard(
              palette: p,
              rank: index + 1,
              title: spec.title,
              artist: spec.artist,
              duration: spec.duration,
              accent: spec.accent,
              onTap: () {
                c.search(spec.title);
                c.setSection(NavSection.search);
              },
            );
          },
        ),
        if (hasHistory) ...[
        const SizedBox(height: 28),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Dành riêng cho',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.3,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          c.authSession.authenticated &&
                                  c.authSession.displayName.trim().isNotEmpty
                              ? c.authSession.displayName.trim()
                              : 'Ferrum',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                            color: p.textPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: p.accent.withValues(alpha: 0.082),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.21),
                          ),
                        ),
                        child: Text(
                          'Daily Mix',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,

                            color: p.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Text(
              'Hôm nay ${_today()} • Làm mới 00:00',
              style: TextStyle(fontSize: 11, color: p.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Builder(
          builder: (context) {
            final dailyMixes = _buildDynamicDailyMixes(c);
            return SpyShelf(
              palette: p,
              height: 228,
              itemCount: dailyMixes.length,
              itemBuilder: (context, index) {
                final mix = dailyMixes[index];
                return _DailyMixCard(
                  palette: p,
                  spec: mix.spec,
                  coverUrl: mix.coverUrl,
                  artistsOverride: mix.artistsLabel,
                  trackCountOverride: mix.tracks.length,
                  onTap: () => _openDailyMixModal(
                    c,
                    mix.spec,
                    tracks: mix.tracks,
                    coverUrl: mix.coverUrl,
                    artistsLabel: mix.artistsLabel,
                  ),
                );
              },
            );
          },
        ),
        ],
      ],
    );
  }

  ValueChanged<String> _playMoodFor(FerrumController c) {
    return (mood) {
      _playMood(c, mood);
    };
  }

  String _today() {
    final now = DateTime.now();
    final day = now.day.toString().padLeft(2, '0');
    final month = now.month.toString().padLeft(2, '0');
    return '$day/$month';
  }

  String _formatDuration(int totalSeconds) {
    final m = totalSeconds ~/ 60;
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.palette,
    required this.title,
    this.trailing,
    this.leadingIcon,
  });

  final SpyPalette palette;
  final String title;
  final String? trailing;
  final String? leadingIcon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (leadingIcon != null) ...[
          SpyIcon(leadingIcon!, size: 15, color: palette.accent),
          const SizedBox(width: 8),
        ],
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
            color: palette.textPrimary,
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              trailing!,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: palette.textMuted),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }
}

class _CoverArt extends StatelessWidget {
  const _CoverArt({
    required this.palette,
    required this.accent,
    required this.label,
    this.url,
    this.iconName,
    this.fontSize = 56,
  });

  final SpyPalette palette;
  final Color accent;
  final String label;
  final String? url;
  final String? iconName;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final hasUrl =
        url != null &&
        (url!.startsWith('http://') || url!.startsWith('https://'));
    if (hasUrl) {
      return Image.network(
        url!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _assetOrFallback(),
      );
    }
    return _assetOrFallback();
  }

  Widget _assetOrFallback() {
    final asset = refArtFor(label);
    if (asset != null) {
      return Image.asset(
        asset,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
      );
    }
    return _fallback();
  }

  Widget _fallback() {
    final light = palette.isLight;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: light ? 0.55 : 0.70),
            Color.lerp(accent, Colors.black, light ? 0.55 : 0.75)!,
          ],
        ),
      ),
      alignment: Alignment.center,
      child: iconName != null
          ? SpyIcon(iconName!, size: fontSize, color: Colors.white70)
          : Text(
              label.isEmpty ? '?' : label.substring(0, 1).toUpperCase(),
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w900,
                color: const Color(0xCCFFFFFF),
              ),
            ),
    );
  }
}

class _TopArtistCard extends StatelessWidget {
  const _TopArtistCard({
    required this.palette,
    required this.artist,
    required this.onTap,
  });

  final SpyPalette palette;
  final _ArtistStat artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SizedBox(
      width: 164,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          hoverColor: p.isLight
              ? const Color(0x0F000000)
              : const Color(0x10FFFFFF),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _CoverArt(
                          palette: p,
                          accent: artist.accent,
                          label: artist.name,
                          url: artist.artUrl,
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0x26000000),
                                Color(0x00000000),
                                Color(0x80000000),
                              ],
                              stops: [0.0, 0.45, 1.0],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: artist.accent,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const SpyIcon(
                              'spytify_mark',
                              size: 13,
                              color: Color(0xFF0B0B10),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 10,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: SizedBox(
                              height: 26,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(width: 6, color: artist.accent),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      color: artist.accent,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        artist.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.2,
                                          color: Color(0xFF0B0B10),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Tuyển tập hay nhất của ${artist.name} • ${artist.plays} lượt nghe',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: p.textSecondary,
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

class _HoverZoomCard extends StatefulWidget {
  const _HoverZoomCard({required this.child});

  final Widget child;

  @override
  State<_HoverZoomCard> createState() => _HoverZoomCardState();
}

class _HoverZoomCardState extends State<_HoverZoomCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.035 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _TopMixCard extends StatelessWidget {
  const _TopMixCard({
    required this.palette,
    required this.artist,
    required this.sideArtists,
    this.sideArtUrls = const [],
    required this.caption,
    required this.onTap,
  });

  final SpyPalette palette;
  final _ArtistStat artist;
  final List<String> sideArtists;
  final List<String?> sideArtUrls;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final accent = artist.accent;
    final left = Color.lerp(accent, Colors.black, 0.35)!;
    final right = Color.lerp(accent, Colors.white, 0.25)!;
    final center = Color.lerp(accent, Colors.white, 0.45)!;
    return SizedBox(
      width: 162,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          hoverColor: p.isLight
              ? const Color(0x0F000000)
              : const Color(0x10FFFFFF),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      color: accent,
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 20,
                                height: 20,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF0D0D12),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: const SpyIcon(
                                  'spytify_mark',
                                  size: 11,
                                  color: Colors.white,
                                ),
                              ),
                              const Spacer(),
                              const Text(
                                'SPY MIX',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.4,
                                  color: Color(0xFF0D0D12),
                                ),
                              ),
                            ],
                          ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, c) {
                                final side = c.maxHeight * 0.52;
                                final centerD = c.maxHeight * 0.64;
                                return Stack(
                                  alignment: Alignment.center,
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned(
                                      left: -c.maxWidth * 0.22,
                                      child: _CollageCircle(
                                        diameter: side,
                                        colors: [left, accent],
                                        label: sideArtists.isNotEmpty
                                            ? sideArtists[0]
                                            : null,
                                        imageAsset: sideArtists.isNotEmpty
                                            ? refArtFor(sideArtists[0])
                                            : null,
                                        imageUrl: sideArtUrls.isNotEmpty
                                            ? sideArtUrls[0]
                                            : null,
                                      ),
                                    ),
                                    Positioned(
                                      right: -c.maxWidth * 0.22,
                                      child: _CollageCircle(
                                        diameter: side,
                                        colors: [accent, right],
                                        label: sideArtists.length > 1
                                            ? sideArtists[1]
                                            : null,
                                        imageAsset: sideArtists.length > 1
                                            ? refArtFor(sideArtists[1])
                                            : null,
                                        imageUrl: sideArtUrls.length > 1
                                            ? sideArtUrls[1]
                                            : null,
                                      ),
                                    ),
                                    _CollageCircle(
                                      diameter: centerD,
                                      colors: [center, accent],
                                      label: artist.name,
                                      imageAsset: refArtFor(artist.name),
                                      imageUrl: artist.artUrl,
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                          SizedBox(
                            width: double.infinity,
                            height: 22,
                            child: Row(
                              children: [
                                Container(width: 4, color: Colors.white),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    color: const Color(0xDB0D0D12),
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      '${artist.name} Mix',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.2,
                                        color: Colors.white,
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
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: p.textSecondary,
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

class _CollageCircle extends StatelessWidget {
  const _CollageCircle({
    required this.diameter,
    required this.colors,
    this.label,
    this.imageAsset,
    this.imageUrl,
  });

  final double diameter;
  final List<Color> colors;
  final String? label;
  final String? imageAsset;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final Widget fallbackLabel = label == null
        ? const SizedBox.shrink()
        : Center(
            child: Text(
              label!.isEmpty ? '?' : label!.substring(0, 1).toUpperCase(),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Colors.white70,
              ),
            ),
          );
    final hasAsset = imageAsset != null && imageAsset!.isNotEmpty;
    final hasUrl =
        imageUrl != null &&
        (imageUrl!.startsWith('http://') || imageUrl!.startsWith('https://'));

    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: Border.all(color: const Color(0x33000000), width: 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x52000000),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: (hasAsset || hasUrl)
          ? ClipOval(
              child: SpyCoverImage(
                assetPath: hasAsset ? imageAsset : null,
                url: hasUrl ? imageUrl : null,
                fit: BoxFit.cover,
                fallback: fallbackLabel,
              ),
            )
          : fallbackLabel,
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({
    required this.palette,
    required this.rank,
    required this.title,
    required this.artist,
    required this.duration,
    required this.accent,
    required this.onTap,
    this.coverArt,
  });

  final SpyPalette palette;
  final int rank;
  final String title;
  final String artist;
  final String duration;
  final Color accent;
  final VoidCallback onTap;
  final String? coverArt;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return _HoverZoomCard(
      child: SizedBox(
        width: 162,
        child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          hoverColor: p.isLight
              ? const Color(0x0F000000)
              : const Color(0x10FFFFFF),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _CoverArt(
                          palette: p,
                          accent: accent,
                          label: title,
                          url: coverArt,
                          iconName: 'music',
                          fontSize: 44,
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0x26000000),
                                Color(0x40000000),
                                Color(0xD9000000),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: const Color(0xB3000000),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0x33FFFFFF),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const SpyIcon(
                              'play',
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 8,
                          right: 44,
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xD90A0A0E),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0x26FFFFFF),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(width: 3, height: 14, color: accent),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '#$rank',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,

                                color: Color(0xFF0B0B10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  duration,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _DailyMixCard extends StatelessWidget {
  const _DailyMixCard({
    required this.palette,
    required this.spec,
    required this.onTap,
    this.coverUrl,
    this.artistsOverride,
    this.trackCountOverride,
  });

  final SpyPalette palette;
  final _DailyMixSpec spec;
  final VoidCallback onTap;
  final String? coverUrl;
  final String? artistsOverride;
  final int? trackCountOverride;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return _HoverZoomCard(
      child: SizedBox(
        width: 162,
        child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          hoverColor: p.isLight
              ? const Color(0x0F000000)
              : const Color(0x10FFFFFF),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        (coverUrl != null && coverUrl!.isNotEmpty)
                            ? SpyCoverImage(
                                url: coverUrl,
                                fit: BoxFit.cover,
                                fallback: _CoverArt(
                                  palette: p,
                                  accent: spec.accent,
                                  label:
                                      'Daily Mix ${spec.number} — ${spec.title}',
                                ),
                              )
                            : _CoverArt(
                                palette: p,
                                accent: spec.accent,
                                label:
                                    'Daily Mix ${spec.number} — ${spec.title}',
                              ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.15),
                                Colors.black.withValues(alpha: 0.35),
                                Colors.black.withValues(alpha: 0.82),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: spec.accent,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const SpyIcon(
                              'spytify_mark',
                              size: 12,
                              color: Color(0xFF0B0B10),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          right: 10,
                          bottom: 12,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: spec.accent,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Daily Mix',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF0B0B10),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: spec.accent,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  spec.number,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,

                                    height: 1.0,
                                    color: Color(0xFF0B0B10),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 4,
                          child: ColoredBox(color: spec.accent),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  artistsOverride ?? spec.artists,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${spec.title} • ${trackCountOverride ?? spec.count} bài',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _HeroBillboard extends StatelessWidget {
  const _HeroBillboard({
    required this.palette,
    required this.accentColor,
    required this.blurEnabled,
    required this.child,
  });

  final SpyPalette palette;
  final Color accentColor;
  final bool blurEnabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final heroBg = switch (p.mode) {
      SpyThemeMode.liquidGlassDark => const Color(0x57121218),
      SpyThemeMode.liquidGlassLight => const Color(0x80FFFFFF),
      SpyThemeMode.dark => const Color(0xFF0A0A0D),
      SpyThemeMode.light => const Color(0xFFF5F2EB),
      SpyThemeMode.christmas => const Color(0xFF091A14),
      SpyThemeMode.christmasLight => const Color(0xFFF6FAFE),
    };
    final scrimGradient = switch (p.mode) {
      SpyThemeMode.liquidGlassDark => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xF2050508), Color(0xE007070A), Color(0xC709090F)],
      ),
      SpyThemeMode.liquidGlassLight => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xE6FFFFFF), Color(0xB8F4F8FF), Color(0x80EBF3FF)],
      ),
      SpyThemeMode.dark => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xF2060608), Color(0xE00A0A0C), Color(0xC20D0D10)],
      ),
      SpyThemeMode.light => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xF0F6F3EC), Color(0xD6F4F0E8), Color(0xADEEE9DF)],
      ),
      SpyThemeMode.christmas => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xF006130E), Color(0xD6091B14), Color(0xB30C2219)],
      ),
      SpyThemeMode.christmasLight => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xF0F7FAFD), Color(0xD6EFF6FC), Color(0xADE2EDF8)],
      ),
    };

    final inner = Container(
      decoration: BoxDecoration(
        color: heroBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: p.isGlass
              ? (p.isLight ? const Color(0xE0FFFFFF) : const Color(0x14FFFFFF))
              : p.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isLight ? 0.10 : 0.42),
            blurRadius: 42,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: scrimGradient),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.68, 0),
                    radius: 0.9,
                    colors: [
                      accentColor.withValues(alpha: 0.10),
                      accentColor.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            if (p.isGlass)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      stops: const [0.0, 0.32, 0.6, 1.0],
                      colors: p.isLight
                          ? const [
                              Color(0x8FFFFFFF),
                              Color(0x1FFFFFFF),
                              Color(0x00FFFFFF),
                              Color(0x18FFFFFF),
                            ]
                          : const [
                              Color(0x29FFFFFF),
                              Color(0x0AFFFFFF),
                              Color(0x00000000),
                              Color(0x0DFFFFFF),
                            ],
                    ),
                  ),
                ),
              ),
            Padding(padding: const EdgeInsets.all(32), child: child),
          ],
        ),
      ),
    );

    if (!blurEnabled) return inner;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: inner,
      ),
    );
  }
}

class _HeroPoster extends StatelessWidget {
  const _HeroPoster({
    required this.palette,
    required this.accent,
    required this.artist,
    required this.artUrl,
    required this.ribbonLabel,
    required this.dots,
    required this.activeDot,
    required this.onSelectDot,
  });

  final SpyPalette palette;
  final Color accent;
  final String artist;
  final String? artUrl;
  final String ribbonLabel;
  final int dots;
  final int activeDot;
  final ValueChanged<int> onSelectDot;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 136,
          height: 136,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0xA6000000),
                blurRadius: 42,
                offset: Offset(0, 18),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _CoverArt(
                  palette: palette,
                  accent: accent,
                  label: artist,
                  url: artUrl,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x26000000),
                        Color(0x00000000),
                        Color(0x8C000000),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: const SpyIcon(
                      'spytify_mark',
                      size: 14,
                      color: Color(0xFF0B0B10),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 14,
                  child: Row(
                    children: [
                      Container(width: 8, height: 28, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Container(
                          height: 28,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          color: accent,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            ribbonLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.2,
                              color: Color(0xFF0B0B10),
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
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: palette.isLight
                ? const Color(0xD9FFFFFF)
                : const Color(0xCC07070A),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: palette.isLight ? palette.border : const Color(0x1AFFFFFF),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(dots.clamp(1, 12), (i) {
              final active = i == activeDot;
              return GestureDetector(
                onTap: () => onSelectDot(i),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 4,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: active ? 18 : 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: active ? accent : const Color(0x55A0A0B4),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}
