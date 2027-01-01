import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/artist_albums.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

enum _ArtistAlbumsTab { albums, singles }

/// Chiều cao một thẻ album (bìa vuông + tối đa 2 dòng tên cỡ 15 + 1 dòng phụ cỡ 13),
/// tính theo [MediaQuery.textScalerOf] để không tràn chữ ở mọi cỡ chữ hệ thống.
double albumCardHeight(BuildContext context, double coverSize) {
  final scaler = MediaQuery.textScalerOf(context);
  final titleHeight = scaler.scale(15) * 1.45 * 2;
  final subtitleHeight = scaler.scale(13) * 1.45;
  return (coverSize + 8 + titleHeight + 4 + subtitleHeight + 6).ceilToDouble();
}

Future<void> showArtistAlbumsModal(
  BuildContext context,
  FerrumController controller, {
  required AlbumArtistDto artist,
  required ValueChanged<AlbumHitDto> onOpenAlbum,
}) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.78),
    builder: (ctx) => _ArtistAlbumsDialog(
      controller: controller,
      artist: artist,
      onOpenAlbum: onOpenAlbum,
    ),
  );
}

class _ArtistAlbumsDialog extends StatefulWidget {
  const _ArtistAlbumsDialog({
    required this.controller,
    required this.artist,
    required this.onOpenAlbum,
  });

  final FerrumController controller;
  final AlbumArtistDto artist;
  final ValueChanged<AlbumHitDto> onOpenAlbum;

  @override
  State<_ArtistAlbumsDialog> createState() => _ArtistAlbumsDialogState();
}

class _ArtistAlbumsDialogState extends State<_ArtistAlbumsDialog> {
  ArtistAlbumsDto? _data;
  bool _loading = true;
  String? _error;
  _ArtistAlbumsTab _tab = _ArtistAlbumsTab.albums;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.controller.readArtistAlbums(widget.artist.id);
      if (!mounted) return;
      setState(() {
        _data = result;
        _loading = false;
        if (result.albums.isEmpty && result.singles.isNotEmpty) {
          _tab = _ArtistAlbumsTab.singles;
        } else {
          _tab = _ArtistAlbumsTab.albums;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
        _loading = false;
      });
    }
  }

  String _subtitleFor(AlbumHitDto item, bool isSinglesTab) {
    final year = item.year != null ? '${item.year}' : '';
    if (!isSinglesTab) return year;
    final kindLabel = switch (item.kind) {
      AlbumKind.ep => 'EP',
      AlbumKind.single => tr('Đĩa đơn', 'Single'),
      AlbumKind.album => 'Album',
    };
    return year.isEmpty ? kindLabel : '$kindLabel, $year';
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
        final artist = _data?.artist ?? widget.artist;
        final artistName = artist.name.isNotEmpty
            ? artist.name
            : widget.artist.name;
        final picture = (artist.picture ?? '').isNotEmpty
            ? artist.picture
            : widget.artist.picture;
        final initial = artistName.isNotEmpty
            ? artistName[0].toUpperCase()
            : 'A';

        final albums = _data?.albums ?? const <AlbumHitDto>[];
        final singles = _data?.singles ?? const <AlbumHitDto>[];
        final showTabs = albums.isNotEmpty && singles.isNotEmpty;
        final activeIsSingles =
            _tab == _ArtistAlbumsTab.singles && singles.isNotEmpty;
        final visibleItems = activeIsSingles ? singles : albums;

        final modalBody = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880, maxHeight: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 16 : 24,
                  compact ? 16 : 22,
                  compact ? 10 : 16,
                  14,
                ),
                child: Row(
                  children: [
                    Container(
                      width: compact ? 48 : 56,
                      height: compact ? 48 : 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: p.border),
                      ),
                      child: ClipOval(
                        child: SpyCoverImage(
                          url: picture,
                          assetPath: refArtFor(artistName),
                          fit: BoxFit.cover,
                          fallback: ColoredBox(
                            color: p.surfaceElevated,
                            child: Center(
                              child: Text(
                                initial,
                                style: spyDisplayStyle(p, size: 22),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            artistName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: spyDisplayStyle(p, size: compact ? 22 : 28),
                          ),
                          if (!_loading && _error == null && _data != null)
                            Text(
                              tr(
                                '${albums.length} album · ${singles.length} đĩa đơn, EP',
                                '${albums.length} albums · ${singles.length} singles, EPs',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: p.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Đóng', 'Close'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        foregroundColor: p.textPrimary,
                      ),
                      icon: const Icon(Icons.close_rounded, size: 22),
                    ),
                  ],
                ),
              ),
              if (!_loading && _error == null && showTabs)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 16 : 24,
                    0,
                    compact ? 16 : 24,
                    14,
                  ),
                  child: SpySegments<_ArtistAlbumsTab>(
                    palette: p,
                    value: _tab,
                    options: [
                      (
                        _ArtistAlbumsTab.albums,
                        tr(
                          'Album (${albums.length})',
                          'Albums (${albums.length})',
                        ),
                      ),
                      (
                        _ArtistAlbumsTab.singles,
                        tr(
                          'Đĩa đơn, EP (${singles.length})',
                          'Singles, EP (${singles.length})',
                        ),
                      ),
                    ],
                    onChanged: (next) => setState(() => _tab = next),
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
                    : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!.isEmpty
                                    ? tr(
                                        'Không tải được album.',
                                        "Couldn't load albums.",
                                      )
                                    : _error!,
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
                                onTap: _load,
                              ),
                            ],
                          ),
                        ),
                      )
                    : visibleItems.isEmpty
                    ? Center(
                        child: Text(
                          tr(
                            'Nghệ sĩ này chưa có album nào.',
                            'No albums found for this artist.',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, box) {
                          final columns = compact ? 2 : 4;
                          const spacing = 16.0;
                          final horizontalPad = compact ? 16.0 : 24.0;
                          final tileWidth =
                              ((box.maxWidth -
                                          horizontalPad * 2 -
                                          spacing * (columns - 1)) /
                                      columns)
                                  .clamp(80.0, 400.0);
                          final tileHeight = albumCardHeight(
                            context,
                            tileWidth,
                          );
                          return GridView.builder(
                            padding: EdgeInsets.fromLTRB(
                              horizontalPad,
                              4,
                              horizontalPad,
                              20,
                            ),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: spacing,
                                  mainAxisSpacing: 18,
                                  mainAxisExtent: tileHeight,
                                ),
                            itemCount: visibleItems.length,
                            itemBuilder: (context, index) {
                              final item = visibleItems[index];
                              final sub = _subtitleFor(item, activeIsSingles);
                              return InkWell(
                                onTap: () => widget.onOpenAlbum(item),
                                borderRadius: BorderRadius.circular(20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    AspectRatio(
                                      aspectRatio: 1,
                                      child: SpyArt(
                                        palette: p,
                                        url: item.coverArt,
                                        label: item.title,
                                        radius: 20,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      item.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    if (sub.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        sub,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          );
                        },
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
