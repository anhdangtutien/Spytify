import 'dart:math';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/mix_cover.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';

typedef AlbumMixLoadResult = ({List<TrackItem> tracks, int? total});

Future<void> showAlbumMixModal(
  BuildContext context,
  FerrumController controller, {
  required String badgeLabel,
  required String title,
  required String subtitle,
  required String artistName,
  List<String>? mixArtists,
  String? coverUrl,
  List<String> moreCovers = const [],
  List<TrackItem> tracks = const [],
  bool fixedTracks = false,
  Future<AlbumMixLoadResult> Function()? load,
  Future<void> Function()? onSave,
  String? saveLabel,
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
      mixArtists: mixArtists,
      coverUrl: coverUrl,
      moreCovers: moreCovers,
      tracks: tracks,
      fixedTracks: fixedTracks,
      load: load,
      onSave: onSave,
      saveLabel: saveLabel,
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
    required this.tracks,
    this.mixArtists,
    this.coverUrl,
    this.moreCovers = const [],
    this.fixedTracks = false,
    this.load,
    this.onSave,
    this.saveLabel,
  });

  final FerrumController controller;
  final String badgeLabel;
  final String title;
  final String subtitle;
  final String artistName;
  final List<String>? mixArtists;
  final String? coverUrl;

  /// Ảnh các nghệ sĩ còn lại trong mix nhiều người.
  final List<String> moreCovers;
  final List<TrackItem> tracks;

  /// Danh sách đã chốt, không tự tìm thêm bài của nghệ sĩ.
  final bool fixedTracks;

  /// Nạp danh sách bài bất đồng bộ sau khi mở khung.
  final Future<AlbumMixLoadResult> Function()? load;

  /// Ghi đè hành động lưu album (ví dụ nhập kèm ảnh bìa).
  final Future<void> Function()? onSave;

  /// Nhãn tùy chỉnh cho nút lưu.
  final String? saveLabel;

  @override
  State<_AlbumMixDialog> createState() => _AlbumMixDialogState();
}

class _AlbumMixDialogState extends State<_AlbumMixDialog> {
  late List<TrackItem> _tracks;
  int? _totalCount;
  bool _loading = false;
  String? _loadError;
  bool _hydrating = false;
  bool _savingAlbum = false;

  List<String> get _normalizedMixArtists {
    final raw = widget.mixArtists ?? [widget.artistName];
    final out = <String>[];
    final seen = <String>{};
    for (final a in raw) {
      final clean = FerrumController.canonicalArtistName(a);
      if (clean.isNotEmpty && seen.add(clean.toLowerCase())) {
        out.add(clean);
      }
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    if (widget.load != null) {
      _tracks = List<TrackItem>.from(widget.tracks);
      _loadTracks();
      return;
    }
    if (widget.fixedTracks) {
      _tracks = widget.tracks;
      return;
    }
    final artists = _normalizedMixArtists;
    _tracks = artists.length > 1
        ? widget.controller.getCachedGroupMix(
            artists,
            seedTracks: widget.tracks,
          )
        : widget.controller.getCachedArtistMix(
            artists.isNotEmpty ? artists.first : widget.artistName,
            seedTracks: widget.tracks,
          );
    if (widget.controller.rustReady &&
        _tracks.length < FerrumController.mixEnough &&
        artists.isNotEmpty) {
      _hydrateMixTracks();
    }
  }

  Future<void> _loadTracks() async {
    final loader = widget.load;
    if (loader == null) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final res = await loader();
      if (!mounted) return;
      setState(() {
        _tracks = res.tracks;
        _totalCount = res.total;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
        _loading = false;
      });
    }
  }

  Future<void> _hydrateMixTracks() async {
    setState(() => _hydrating = true);
    try {
      final artists = _normalizedMixArtists;
      final hydrated = artists.length > 1
          ? await widget.controller.fetchGroupMix(
              artists,
              seedTracks: _tracks,
            )
          : await widget.controller.fetchArtistMix(
              artists.isNotEmpty ? artists.first : widget.artistName,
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
      if (widget.onSave != null) {
        await widget.onSave!();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Đã lưu "${widget.title}" (${_tracks.length} bài) vào thư viện.',
                'Saved "${widget.title}" (${_tracks.length} songs) to your library.',
              ),
              style: const TextStyle(fontSize: 14),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
        return;
      }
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
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
            style: const TextStyle(fontSize: 14),
          ),
          duration: const Duration(seconds: 3),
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

  /// Tối đa ba ảnh khác nhau để ghép đầu khung: ảnh của mix, rồi ảnh các bài.
  List<({String? url, String label})> _covers(int count) {
    final seen = <String>{};
    final artists = <String>{};
    final covers = <({String? url, String label})>[
      for (final url in [?widget.coverUrl, ...widget.moreCovers])
        if (url.isNotEmpty && seen.add(url))
          (url: url, label: widget.artistName),
      for (final t in _tracks)
        if ((t.coverArt ?? '').isNotEmpty &&
            artists.add(t.artist) &&
            seen.add(t.coverArt!))
          (url: t.coverArt, label: t.title),
    ];
    if (covers.isEmpty) return [(url: null, label: widget.artistName)];
    return covers.take(count).toList();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final screen = MediaQuery.sizeOf(context);
        final compact = screen.width < 640;
        final tracks = _tracks;
        final empty = tracks.isEmpty;

        final hero = SizedBox(
          height: compact ? 210 : (screen.height < 720 ? 190 : 250),
          child: Stack(
            fit: StackFit.expand,
            children: [
              SpyMixCover(
                palette: p,
                title: widget.title,
                subtitle: widget.subtitle,
                covers: _covers(compact ? 2 : 3),
                titleSize: compact ? 32 : 46,
              ),
              Positioned(
                top: 14,
                left: 14,
                child: DecoratedBox(
                  decoration: const ShapeDecoration(
                    color: Color(0xB3000000),
                    shape: StadiumBorder(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    child: Text(
                      widget.badgeLabel,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: IconButton(
                  tooltip: tr('Đóng', 'Close'),
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    backgroundColor: const Color(0xB3000000),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close_rounded, size: 22),
                ),
              ),
            ],
          ),
        );

        final play = SpyPillButton(
          palette: p,
          label: tr('Phát', 'Play'),
          icon: Icons.play_arrow_rounded,
          primary: true,
          onTap: empty ? null : _playAll,
        );
        final shuffle = SpyPillButton(
          palette: p,
          label: tr('Trộn bài', 'Shuffle'),
          icon: Icons.shuffle_rounded,
          onTap: empty ? null : () => _playAll(shuffle: true),
        );
        final save = SpyPillButton(
          palette: p,
          label:
              widget.saveLabel ??
              (widget.onSave != null
                  ? tr('Lưu vào thư viện', 'Save to library')
                  : tr('Lưu thành album', 'Save as album')),
          icon: Icons.library_add_outlined,
          busy: _savingAlbum,
          onTap: (empty || _hydrating) ? null : _saveAsAlbum,
        );
        final count = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading || _hydrating) ...[
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.accent,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                _loading
                    ? tr('Đang tải danh sách bài', 'Loading tracks')
                    : _hydrating
                    ? tr('Đang tìm thêm bài', 'Finding more songs')
                    : _loadError != null
                    ? ''
                    : (_totalCount != null && tracks.length < _totalCount!)
                    ? tr(
                        '${tracks.length}/$_totalCount bài nghe được, ${_formatTotalDuration(tracks)}',
                        '${tracks.length}/$_totalCount playable songs, ${_formatTotalDuration(tracks)}',
                      )
                    : tr(
                        '${tracks.length} bài, ${_formatTotalDuration(tracks)}',
                        '${tracks.length} songs, ${_formatTotalDuration(tracks)}',
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, color: p.textSecondary),
              ),
            ),
          ],
        );

        final modalBody = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820, maxHeight: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hero,
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 14 : 22,
                  16,
                  compact ? 14 : 22,
                  10,
                ),
                child: compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: play),
                              const SizedBox(width: 8),
                              Expanded(child: shuffle),
                            ],
                          ),
                          const SizedBox(height: 8),
                          save,
                          const SizedBox(height: 10),
                          count,
                        ],
                      )
                    : Row(
                        children: [
                          play,
                          const SizedBox(width: 10),
                          shuffle,
                          const SizedBox(width: 10),
                          save,
                          const SizedBox(width: 16),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: count,
                            ),
                          ),
                        ],
                      ),
              ),
              Expanded(
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(
                          color: p.accent,
                          semanticsLabel: tr('Đang tải', 'Loading'),
                        ),
                      )
                    : _loadError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _loadError!.isEmpty
                                    ? tr(
                                        'Không tải được album.',
                                        "Couldn't load album.",
                                      )
                                    : _loadError!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 14),
                              SpyPillButton(
                                palette: p,
                                label: tr('Thử lại', 'Try again'),
                                onTap: _loadTracks,
                              ),
                            ],
                          ),
                        ),
                      )
                    : empty
                    ? Center(
                        child: Text(
                          tr(
                            'Chưa có bài hát trong mix này.',
                            'No songs in this mix yet.',
                          ),
                          style: TextStyle(
                            fontSize: 16,
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          compact ? 14 : 12,
                          0,
                          compact ? 4 : 12,
                          16,
                        ),
                        itemCount: tracks.length,
                        itemBuilder: (context, index) => SpyTrackRow(
                          controller: c,
                          track: tracks[index],
                          number: index + 1,
                          compact: compact,
                          onPlay: () =>
                              c.playTrack(tracks[index], queue: tracks),
                        ),
                      ),
              ),
            ],
          ),
        );

        final inset = EdgeInsets.symmetric(
          horizontal: compact ? 10 : 40,
          vertical: 24,
        );
        if (p.isLiquidGlass) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: inset,
            child: SpyGlass(
              palette: p,
              blurEnabled: !c.profile.lowPowerEffects,
              radius: 32,
              rim: 6,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: Material(
                  type: MaterialType.transparency,
                  child: modalBody,
                ),
              ),
            ),
          );
        }

        return Dialog(
          backgroundColor: p.dialogSurface,
          insetPadding: inset,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
            side: BorderSide(color: p.borderStrong),
          ),
          child: modalBody,
        );
      },
    );
  }
}
