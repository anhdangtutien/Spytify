import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

class LibrarySourceScreen extends StatefulWidget {
  const LibrarySourceScreen({
    super.key,
    required this.controller,
    required this.kind,
  });

  final FerrumController controller;
  final String kind; // favorites | local | youtube | soundcloud | audius

  @override
  State<LibrarySourceScreen> createState() => _LibrarySourceScreenState();
}

class _LibrarySourceScreenState extends State<LibrarySourceScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<TrackItem> _demo(String kind) {
    TrackItem t(
      String id,
      String title,
      String artist,
      String album,
      int dur,
      TrackSource source,
    ) {
      return TrackItem(
        id: id,
        title: title,
        artist: artist,
        album: album,
        durationSecs: BigInt.from(dur),
        pathOrUrl: 'mock_$id',
        coverArt: refArtFor(title),
        source: source,
      );
    }

    final yt = [
      t(
        'demo_yt_1',
        'Die With A Smile',
        'Lady Gaga & Bruno Mars',
        'Single',
        251,
        TrackSource.youTube,
      ),
      t(
        'demo_yt_2',
        'APT. (feat. Bruno Mars)',
        'ROSÉ & Bruno Mars',
        'Single',
        173,
        TrackSource.youTube,
      ),
      t(
        'demo_yt_3',
        'Espresso',
        'Sabrina Carpenter',
        'Short n Sweet',
        175,
        TrackSource.youTube,
      ),
      t(
        'demo_yt_4',
        'Birds of a Feather',
        'Billie Eilish',
        'Hit Me Hard and Soft',
        196,
        TrackSource.youTube,
      ),
    ];
    final sc = [
      t(
        'demo_sc_1',
        'Lofi Study Beats',
        'Chillhop',
        'Lofi Sessions',
        180,
        TrackSource.soundCloud,
      ),
      t(
        'demo_sc_2',
        'Midnight Drive',
        'Neon Lofi',
        'Night Tapes',
        210,
        TrackSource.soundCloud,
      ),
    ];
    final aud = [
      t(
        'demo_aud_1',
        'Sunset Bloom',
        'Aria',
        'Horizons',
        205,
        TrackSource.audius,
      ),
      t(
        'demo_aud_2',
        'Deep Focus',
        'K-Oz',
        'Study Flow',
        190,
        TrackSource.audius,
      ),
    ];
    return switch (kind) {
      'youtube' => yt,
      'soundcloud' => sc,
      'audius' => aud,
      'favorites' => [yt[0], yt[2], sc[0], aud[0]],
      _ => const [],
    };
  }

  List<TrackItem> _tracks(FerrumController c) {
    List<TrackItem> real;
    switch (widget.kind) {
      case 'favorites':
        real = c.favorites;
      case 'local':
        real = c.localTracks;
      case 'youtube':
      case 'soundcloud':
      case 'audius':
        final source = switch (widget.kind) {
          'youtube' => TrackSource.youTube,
          'soundcloud' => TrackSource.soundCloud,
          _ => TrackSource.audius,
        };
        final seen = <String>{};
        real = <TrackItem>[];
        for (final t in [...c.favorites, ...c.history]) {
          if (t.source == source && seen.add(t.id)) real.add(t);
        }
        if (real.isEmpty && c.rustReady) {
          for (final t in [...c.smartDjTracks, ...c.searchResults]) {
            if (t.source == source && seen.add(t.id)) real.add(t);
          }
        }
      default:
        real = const [];
    }
    if (c.rustReady) return real;
    return real.isNotEmpty ? real : _demo(widget.kind);
  }

  String get _kindTitle => switch (widget.kind) {
    'youtube' => 'Nghe nhạc YouTube',
    'soundcloud' => 'SoundCloud Stream',
    'audius' => 'Audius Hi-Fi Lossless',
    'favorites' => 'Bài hát yêu thích',
    _ => 'Nhạc Lossless trên máy',
  };

  String get _overline => switch (widget.kind) {
    'youtube' => 'Thư viện YouTube',
    'soundcloud' => 'Thư viện SoundCloud',
    'audius' => 'Thư viện Audius Hi-Fi',
    'favorites' => 'DANH SÁCH YÊU THÍCH (SQLITE)',
    _ => 'Ổ CỨNG NỘI BỘ',
  };

  String get _subtitle => switch (widget.kind) {
    'youtube' =>
      'Truyền tải âm thanh trực tiếp từ YouTube - Hỗ trợ xem MV thu nhỏ',
    'soundcloud' => 'Kho nhạc Remix, Lo-Fi, Deep House & Indie phong phú',
    'audius' => 'Kho nhạc độc lập từ Audius Network',
    'favorites' => 'Đồng bộ cơ sở dữ liệu',
    _ => 'Đồng bộ cơ sở dữ liệu',
  };

  List<String> get _chips => switch (widget.kind) {
    'youtube' => const [
      'Thịnh hành YouTube',
      'V-Pop Thịnh Hành',
      'US/UK Pop',
      'K-Pop Viral',
      'J-Pop & Anime',
      'Lo-Fi & Chill',
      'Hip-Hop & R&B',
    ],
    'soundcloud' => const [
      'Thịnh hành SoundCloud',
      'Remix & Mashup',
      'Indie & Chill',
      'Rap & Underground',
      'Lo-Fi Beats',
      'Deep House Mix',
      'Acoustic & Cover',
    ],
    'audius' => const [
      'Thịnh hành Audius',
      'EDM & Festival',
      'House & Techno',
      'Future Bass & Trap',
      'Synthwave Đêm',
      'Phonk & Bass',
      'Lo-Fi & Ambient',
    ],
    _ => const [],
  };

  Color _sourceAccent(TrackSource s, SpyPalette p) => switch (s) {
    TrackSource.youTube => const Color(0xFFFF4D6D),
    TrackSource.soundCloud => const Color(0xFFFF9F43),
    TrackSource.audius => const Color(0xFFB86BFF),
    TrackSource.local => p.accent,
    TrackSource.catalog => p.accent,
  };

  String _badge(TrackSource s) => switch (s) {
    TrackSource.youTube => 'YouTube',
    TrackSource.soundCloud => 'SoundCloud',
    TrackSource.audius => 'Audius',
    TrackSource.local => 'LOSSLESS',
    TrackSource.catalog => 'SPYTIFY',
  };

  String _assetFor(TrackItem t) =>
      refArtFor(t.title) ?? refArtFor(t.album) ?? '';

  Widget _cover(TrackItem t, SpyPalette p, {double size = 34}) {
    final asset = _assetFor(t);
    final url = t.coverArt;
    Widget fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border),
      ),
      alignment: Alignment.center,
      child: SpyIcon('music', size: size * 0.48, color: p.textMuted),
    );
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SpyCoverImage(
          assetPath: asset.isEmpty ? null : asset,
          url: url,
          fit: BoxFit.cover,
          fallback: fallback,
        ),
      ),
    );
  }

  List<TrackItem> _recentFourTracks(
    FerrumController c,
    List<TrackItem> fallbackTracks,
  ) {
    bool matchesKind(TrackItem t) => switch (widget.kind) {
      'youtube' => t.source == TrackSource.youTube,
      'soundcloud' => t.source == TrackSource.soundCloud,
      'audius' => t.source == TrackSource.audius,
      'local' => t.source == TrackSource.local,
      'favorites' => c.favoriteIds.contains(t.id),
      _ => true,
    };

    final seen = <String>{};
    final out = <TrackItem>[];
    for (final t in c.history) {
      if (matchesKind(t) && seen.add(t.id)) {
        out.add(t);
        if (out.length >= 4) return out;
      }
    }
    for (final t in fallbackTracks) {
      if (seen.add(t.id)) {
        out.add(t);
        if (out.length >= 4) return out;
      }
    }
    return out;
  }

  Widget _heroArt(List<TrackItem> tracks, SpyPalette p) {
    Widget cell(TrackItem? t) {
      if (t == null) {
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                p.accent.withValues(alpha: 0.35),
                p.accent.withValues(alpha: 0.08),
              ],
            ),
          ),
        );
      }
      final asset = _assetFor(t);
      final url = t.coverArt?.trim() ?? '';
      final fallbackBox = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              _sourceAccent(t.source, p).withValues(alpha: 0.75),
              Color.lerp(_sourceAccent(t.source, p), Colors.black, 0.55)!,
            ],
          ),
        ),
        child: Center(child: SpyIcon('music', size: 30, color: Colors.white70)),
      );
      if (asset.isNotEmpty || url.isNotEmpty) {
        return SpyCoverImage(
          assetPath: asset.isEmpty ? null : asset,
          url: url.isEmpty ? null : url,
          fit: BoxFit.cover,
          fallback: fallbackBox,
        );
      }
      return fallbackBox;
    }

    final hasLocalArt =
        widget.kind == 'local' &&
        tracks.any(
          (t) =>
              (t.coverArt?.trim().isNotEmpty ?? false) ||
              _assetFor(t).isNotEmpty,
        );

    Widget child;
    if (widget.kind == 'local' && !hasLocalArt) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              p.accent.withValues(alpha: 0.28),
              p.accent.withValues(alpha: 0.06),
            ],
          ),
          border: Border.all(color: p.border),
        ),
        child: Center(child: SpyIcon('hard-drive', size: 72, color: p.accent)),
      );
    } else {
      final collage = Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: cell(tracks.isNotEmpty ? tracks[0] : null)),
                Expanded(child: cell(tracks.length > 1 ? tracks[1] : null)),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(child: cell(tracks.length > 2 ? tracks[2] : null)),
                Expanded(child: cell(tracks.length > 3 ? tracks[3] : null)),
              ],
            ),
          ),
        ],
      );
      if (widget.kind == 'soundcloud' || widget.kind == 'audius') {
        child = Stack(
          fit: StackFit.expand,
          children: [
            collage,
            if (tracks.isNotEmpty)
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: _sourceAccent(tracks.first.source, p),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: SpyIcon(widget.kind, size: 13, color: Colors.white),
                ),
              ),
          ],
        );
      } else {
        child = collage;
      }
    }

    Widget art = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(width: 220, height: 220, child: child),
    );
    if (widget.kind == 'favorites') {
      art = Stack(
        children: [
          art,
          Positioned(
            right: 12,
            bottom: 12,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: const Color(0xCC0B0B10),
                shape: BoxShape.circle,
                border: Border.all(color: p.accent.withValues(alpha: 0.5)),
              ),
              alignment: Alignment.center,
              child: SpyIcon('heart', size: 12, color: p.accent),
            ),
          ),
        ],
      );
    }
    return art;
  }

  Future<void> _pickFolder(FerrumController c) async {
    final path = await Win32Bridge.pickFolder();
    if (path != null) await c.scanLocalFolder(path);
  }

  Future<void> _pickFile(FerrumController c) async {
    final path = await Win32Bridge.pickAudioFile();
    if (path != null) await c.playLocal(path: path);
  }

  void _playShuffled(FerrumController c, List<TrackItem> tracks) {
    if (tracks.isEmpty) return;
    final list = [...tracks]..shuffle(math.Random());
    c.playTrack(list.first, queue: list);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final all = _tracks(c);
    final q = _query.trim().toLowerCase();
    final tracks = q.isEmpty
        ? all
        : all
              .where(
                (t) =>
                    t.title.toLowerCase().contains(q) ||
                    t.artist.toLowerCase().contains(q) ||
                    t.album.toLowerCase().contains(q),
              )
              .toList();
    final totalSecs = all.fold<int>(
      0,
      (sum, t) => sum + t.durationSecs.toInt(),
    );
    final minutes = totalSecs ~/ 60;
    final owner =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Khách';
    final isLocal = widget.kind == 'local';
    final isSearchSource =
        widget.kind == 'youtube' ||
        widget.kind == 'soundcloud' ||
        widget.kind == 'audius';
    final chips = _chips;

    final recentFour = _recentFourTracks(c, all);

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
      children: [
        Container(
          decoration: BoxDecoration(
            color: p.isLight
                ? p.surface
                : (p.isGlass
                      ? p.surface.withValues(alpha: 0.55)
                      : const Color(0xCC0B0B12)),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 28, 28, 20),
                child: Row(
                  children: [
                    _heroArt(recentFour, p),
                    const SizedBox(width: 40),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _overline,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _kindTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 38,
                              fontWeight: FontWeight.w900,
                              height: 1.1,
                              letterSpacing: -1.2,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _subtitle,
                            style: TextStyle(
                              fontSize: 13,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: p.accent.withValues(alpha: 0.22),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  owner.isEmpty
                                      ? 'M'
                                      : owner.substring(0, 1).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                owner,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Text(
                                  '•',
                                  style: TextStyle(color: p.textMuted),
                                ),
                              ),
                              Text(
                                '${all.length} bài hát',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textSecondary,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Text(
                                  '•',
                                  style: TextStyle(color: p.textMuted),
                                ),
                              ),
                              Text(
                                '$minutes phút',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textMuted,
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
                padding: const EdgeInsets.fromLTRB(28, 0, 28, 14),
                child: Row(
                  children: [
                    SpyHoverImpact(
                      scale: 1.08,
                      glowColor: all.isEmpty ? null : p.accent,
                      glowAlpha: 0.42,
                      glowBlur: 18,
                      circle: true,
                      child: InkWell(
                        onTap: all.isEmpty
                            ? null
                            : () => c.playTrack(all.first, queue: all),
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: all.isEmpty
                                ? p.accent.withValues(alpha: 0.28)
                                : p.accent,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: SpyIcon(
                            'play',
                            size: 18,
                            color: all.isEmpty ? p.textSecondary : p.onAccent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    SpyHoverImpact(
                      scale: 1.12,
                      glowColor: all.isEmpty ? null : p.accent,
                      glowAlpha: 0.26,
                      glowBlur: 12,
                      circle: true,
                      child: InkWell(
                        onTap: all.isEmpty ? null : () => _playShuffled(c, all),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: SpyIcon(
                            'shuffle',
                            size: 18,
                            color: all.isEmpty ? p.textMuted : p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (isSearchSource)
                      SpyHoverImpact(
                        scale: 1.05,
                        glowColor: p.accent,
                        glowAlpha: 0.24,
                        glowBlur: 12,
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          onTap: () => c.setSection(NavSection.search),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: p.surfaceElevated.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SpyIcon(
                                  'search',
                                  size: 13,
                                  color: p.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Tìm bài hát',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.north_east_rounded,
                                  size: 12,
                                  color: p.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (isLocal) ...[
                      _LocalAction(
                        palette: p,
                        icon: 'folder',
                        label: 'Chọn thư mục',
                        onTap: () => _pickFolder(c),
                      ),
                      const SizedBox(width: 8),
                      _LocalAction(
                        palette: p,
                        icon: 'music',
                        label: 'Thêm file nhạc',
                        onTap: () => _pickFile(c),
                      ),
                      const SizedBox(width: 8),
                      _LocalAction(
                        palette: p,
                        icon: 'hard-drive',
                        label: 'Quét lại',
                        onTap: () {
                          if (c.localFolderPath.isNotEmpty) {
                            c.scanLocalFolder(c.localFolderPath);
                          }
                        },
                      ),
                    ],
                    const Spacer(),
                    SizedBox(
                      width: 230,
                      height: 34,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _query = v),
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                        decoration: InputDecoration(
                          hintText: isLocal
                              ? 'Tìm bài hát, nghệ sĩ...'
                              : 'Tìm trong danh sách...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                          prefixIcon: Padding(
                            padding: const EdgeInsets.all(9),
                            child: SpyIcon(
                              'search',
                              size: 13,
                              color: p.textMuted,
                            ),
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 30,
                            minHeight: 30,
                          ),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _query = '');
                                  },
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: p.textMuted,
                                  ),
                                )
                              : null,
                          suffixIconConstraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          filled: true,
                          fillColor: p.surface,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(color: p.border),
                          ),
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
              if (chips.isNotEmpty)
                SizedBox(
                  height: 32,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    itemCount: chips.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final label = chips[index];
                      final accent = switch (widget.kind) {
                        'youtube' => const Color(0xFFFF4D6D),
                        'soundcloud' => const Color(0xFFFF9F43),
                        _ => const Color(0xFFB86BFF),
                      };
                      return SpyHoverImpact(
                        scale: 1.05,
                        glowColor: accent,
                        glowAlpha: 0.28,
                        glowBlur: 12,
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          onTap: () {
                            c.search(label);
                            c.setSection(NavSection.search);
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: p.surface.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SpyIcon(widget.kind, size: 12, color: accent),
                                const SizedBox(width: 6),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                child: tracks.isEmpty
                    ? _EmptyLibrary(
                        palette: p,
                        title: isLocal
                            ? 'Thư viện trống'
                            : 'Chưa có bài hát nào',
                        description: isLocal
                            ? 'Nhấn "Chọn thư mục" ở thanh bên để quét nhạc FLAC/MP3 từ ổ cứng, hoặc tìm kiếm trên YouTube / SoundCloud.'
                            : 'Hãy thêm bài hát vào thư viện để xem tại đây.',
                      )
                    : _LibraryTable(
                        controller: c,
                        palette: p,
                        tracks: tracks,
                        kind: widget.kind,
                        cover: _cover,
                        badge: _badge,
                        sourceAccent: _sourceAccent,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LocalAction extends StatelessWidget {
  const _LocalAction({
    required this.palette,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final SpyPalette palette;
  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SpyHoverImpact(
      scale: 1.05,
      glowColor: palette.accent,
      glowAlpha: 0.24,
      glowBlur: 12,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: palette.surface.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SpyIcon(icon, size: 13, color: palette.textSecondary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({
    required this.palette,
    required this.title,
    required this.description,
  });

  final SpyPalette palette;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SizedBox(
      height: 270,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: p.border),
                color: p.surfaceElevated.withValues(alpha: 0.35),
              ),
              alignment: Alignment.center,
              child: SpyIcon('music', size: 22, color: p.textSecondary),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Text(
                description,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: p.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryTable extends StatelessWidget {
  const _LibraryTable({
    required this.controller,
    required this.palette,
    required this.tracks,
    required this.kind,
    required this.cover,
    required this.badge,
    required this.sourceAccent,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final List<TrackItem> tracks;
  final String kind;
  final Widget Function(TrackItem t, SpyPalette p, {double size}) cover;
  final String Function(TrackSource s) badge;
  final Color Function(TrackSource s, SpyPalette p) sourceAccent;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final c = controller;
    Widget headerCell(String label, {double? width, int flex = 0}) {
      final child = Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: p.textMuted,
        ),
      );
      if (width != null) return SizedBox(width: width, child: child);
      return Expanded(flex: flex, child: child);
    }

    return Column(
      children: [
        SizedBox(
          height: 34,
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '#',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10.5, color: p.textMuted),
                ),
              ),
              const SizedBox(width: 12),
              headerCell('TIÊU ĐỀ', flex: 1),
              headerCell('NGHỆ SĨ / ALBUM', width: 190),
              headerCell('NGUỒN', width: 124),
              const SizedBox(width: 84),
              const SizedBox(
                width: 44,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Icon(
                    Icons.schedule_rounded,
                    size: 14,
                    color: Color(0xFF8B94A5),
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        for (var i = 0; i < tracks.length; i++)
          _LibraryRow(
            index: i,
            track: tracks[i],
            controller: c,
            palette: p,
            queue: tracks,
            cover: cover,
            badge: badge,
            sourceAccent: sourceAccent,
          ),
      ],
    );
  }
}

class _LibraryRow extends StatelessWidget {
  const _LibraryRow({
    required this.index,
    required this.track,
    required this.controller,
    required this.palette,
    required this.queue,
    required this.cover,
    required this.badge,
    required this.sourceAccent,
  });

  final int index;
  final TrackItem track;
  final FerrumController controller;
  final SpyPalette palette;
  final List<TrackItem> queue;
  final Widget Function(TrackItem t, SpyPalette p, {double size}) cover;
  final String Function(TrackSource s) badge;
  final Color Function(TrackSource s, SpyPalette p) sourceAccent;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final c = controller;
    final isFav = c.favoriteIds.contains(track.id);
    final accent = sourceAccent(track.source, p);
    final isPlaying = c.snapshot.trackId == track.id;
    return SpyHoverImpact(
      scale: 1.005,
      glowColor: p.accent,
      glowAlpha: 0.08,
      glowBlur: 10,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => c.playTrack(track, queue: queue),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: isPlaying
                ? p.accent.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
          children: [
            SizedBox(
              width: 24,
              child: isPlaying
                  ? Icon(
                      Icons.graphic_eq_rounded,
                      size: 15,
                      color: p.accent,
                    )
                  : Text(
                      '${index + 1}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
            ),
            const SizedBox(width: 12),
            cover(track, p, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: isPlaying ? p.accent : p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.textMuted),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 190,
              child: Text(
                track.album.isEmpty ? 'Single' : track.album,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
            ),
            SizedBox(
              width: 124,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        sourceBadgeIcon(track.source),
                        size: 11,
                        color: accent,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          badge(track.source),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                tooltip: track.source == TrackSource.local
                    ? 'Đã lưu Offline · Nhấn để tải lại / đổi độ phân giải MP4'
                    : 'Tải xuống Offline',
                padding: EdgeInsets.zero,
                onPressed: () => showDownloadOptionsModal(context, c, track),
                icon: Icon(
                  track.source == TrackSource.local
                      ? Icons.check_circle_rounded
                      : Icons.file_download_outlined,
                  size: track.source == TrackSource.local ? 15 : 16,
                  color: track.source == TrackSource.local
                      ? const Color(0xFF10B981)
                      : p.textMuted,
                ),
              ),
            ),
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                tooltip: 'Thêm vào Album',
                padding: EdgeInsets.zero,
                onPressed: () => showAddToAlbumDialog(context, c, track),
                icon: Icon(
                  Icons.playlist_add_rounded,
                  size: 16,
                  color: p.textMuted,
                ),
              ),
            ),
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                tooltip: isFav ? 'Bỏ yêu thích' : 'Yêu thích',
                padding: EdgeInsets.zero,
                onPressed: () => c.toggleFavorite(track),
                icon: Icon(
                  isFav
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 15,
                  color: isFav ? p.accent : p.textMuted,
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                formatTrackDuration(track.durationSecs.toInt()),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
