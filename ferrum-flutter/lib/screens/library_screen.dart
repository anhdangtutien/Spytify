import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/screens/library_source_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_detail.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

Future<void> showAddToAlbumDialog(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) async {
  if (controller.albums.isEmpty) {
    await controller.loadAlbums();
  }
  if (!context.mounted) return;
  final nameCtrl = TextEditingController();
  final p = controller.palette;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.border),
      ),
      title: Text(
        'Thêm "${track.title}" vào Album',
        style: TextStyle(fontSize: 15, color: p.textPrimary),
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (controller.albums.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Chưa có Album nào. Tạo nhanh bên dưới:',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              )
            else
              ...controller.albums
                  .take(6)
                  .map(
                    (alb) => ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.album_rounded,
                        color: p.accent,
                        size: 18,
                      ),
                      title: Text(
                        alb.name,
                        style: TextStyle(fontSize: 13, color: p.textPrimary),
                      ),
                      subtitle: Text(
                        '${alb.trackCount} bài',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await controller.addTrackToAlbum(alb.id, track);
                      },
                    ),
                  ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: nameCtrl,
                    style: TextStyle(fontSize: 12, color: p.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Tên Album mới...',
                      isDense: true,
                      filled: true,
                      fillColor: p.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    final raw = nameCtrl.text.trim();
                    if (raw.isEmpty) return;
                    await controller.createAlbum(raw);
                    if (controller.selectedAlbumId != null) {
                      await controller.addTrackToAlbum(
                        controller.selectedAlbumId!,
                        track,
                      );
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                  ),
                  child: const Text('Tạo & Thêm'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _showCreateAlbumDialog(
  BuildContext context,
  FerrumController controller,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _CreateAlbumDialog(controller: controller),
  );
}

class _CreateAlbumDialog extends StatefulWidget {
  const _CreateAlbumDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_CreateAlbumDialog> createState() => _CreateAlbumDialogState();
}

class _CreateAlbumDialogState extends State<_CreateAlbumDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _playlistCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _playlistCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final hasName = _nameCtrl.text.trim().isNotEmpty ||
        _playlistCtrl.text.trim().isNotEmpty;

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.create_new_folder_outlined,
                      size: 17,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tạo Album Mới',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          'Tự lập danh sách phát theo sở thích cá nhân',
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 17,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text.rich(
                TextSpan(
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                  children: [
                    const TextSpan(text: 'Tên Album '),
                    TextSpan(
                      text: '*',
                      style: TextStyle(color: p.accent),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 13, color: p.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Ví dụ: Nhạc Tập Trung Làm Việc, V-Pop Chill...',
                  hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                  isDense: true,
                  filled: true,
                  fillColor: p.background,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.accent),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Mô tả (Tùy chọn)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Mô tả cảm xúc hoặc thể loại của album này...',
                  hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                  isDense: true,
                  filled: true,
                  fillColor: p.background,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.accent),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _playlistCtrl,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 12, color: p.textPrimary),
                decoration: InputDecoration(
                  hintText:
                      'Hoặc nhập link Playlist (YouTube / SoundCloud / Audius)',
                  hintStyle: TextStyle(fontSize: 11.5, color: p.textMuted),
                  isDense: true,
                  filled: true,
                  fillColor: p.background,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.accent),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('Hủy', style: TextStyle(color: p.textSecondary)),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: !hasName
                        ? null
                        : () async {
                            final name = _nameCtrl.text.trim();
                            final url = _playlistCtrl.text.trim();
                            Navigator.of(context).pop();
                            if (name.isNotEmpty) {
                              await c.createAlbum(name);
                            }
                            if (url.isNotEmpty) {
                              await c.importPlaylistUrl(url);
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: p.isLight ? p.textPrimary : Colors.white,
                      foregroundColor: p.isLight
                          ? Colors.white
                          : const Color(0xFF09090B),
                      disabledBackgroundColor: p.surfaceElevated,
                      disabledForegroundColor: p.textMuted,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text('Tạo Album'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.loadLibrary();
      widget.controller.loadAlbums();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final tab = c.libraryTab;
    final sourceKind = switch (tab) {
      0 => 'favorites',
      2 => 'local',
      4 => 'youtube',
      5 => 'soundcloud',
      6 => 'audius',
      _ => null,
    };
    if (sourceKind != null) {
      return LibrarySourceScreen(controller: c, kind: sourceKind);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 4, 28, 28),
      children: [
        if (tab == 3)
          _AlbumsHeader(
            palette: p,
            onCreate: () => _showCreateAlbumDialog(context, c),
          )
        else ...[
          Text(
            switch (tab) {
              0 => 'Yêu thích',
              1 => 'Lịch sử nghe',
              2 => 'Nhạc trên máy',
              _ => 'Thư viện',
            },
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(switch (tab) {
            0 => 'Những bài hát bạn đã lưu yêu thích.',
            1 => 'Các bài hát bạn vừa nghe gần đây.',
            2 => 'Quét thư mục nhạc lossless trên máy.',
            _ => '',
          }, style: TextStyle(fontSize: 12.5, color: p.textSecondary)),
          const SizedBox(height: 14),
        ],
        if (tab == 2) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  c.localFolderPath.isEmpty
                      ? 'Chưa chọn thư mục nhạc trên máy'
                      : c.localFolderPath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: () async {
                  final path = await Win32Bridge.pickFolder();
                  if (path != null) {
                    await c.scanLocalFolder(path);
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.folder_open_rounded, size: 16),
                label: const Text('Chọn thư mục'),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (c.statusNotice != null) ...[
          Text(
            c.statusNotice!,
            style: TextStyle(fontSize: 12, color: p.accent),
          ),
          const SizedBox(height: 10),
        ],
        if (tab == 0)
          SpyTrackTable(
            palette: p,
            tracks: c.favorites,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage: 'Chưa có bài hát yêu thích nào. Nhấn biểu tượng tim ở kết quả tìm kiếm hoặc Player Bar.',
            onPlay: (track, _) => c.playTrack(track, queue: c.favorites),
            onToggleFavorite: c.toggleFavorite,
            onDownloadOffline: c.downloadTrackOffline,
            onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
          )
        else if (tab == 1)
          SpyTrackTable(
            palette: p,
            tracks: c.history,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage:
                'Chưa có lịch sử phát nhạc trong phiên bản Ferrum mới.',
            onPlay: (track, _) => c.playTrack(track, queue: c.history),
            onToggleFavorite: c.toggleFavorite,
            onDownloadOffline: c.downloadTrackOffline,
            onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
          )
        else if (tab == 2)
          SpyTrackTable(
            palette: p,
            tracks: c.localTracks,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage:
                'Chọn thư mục chứa .flac / .mp3 / .wav để quét nhạc Lossless.',
            onPlay: (track, _) => c.playTrack(track, queue: c.localTracks),
            onToggleFavorite: c.toggleFavorite,
            onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
          )
        else
          _AlbumsView(
            controller: c,
            palette: p,
            onCreate: () => _showCreateAlbumDialog(context, c),
          ),
      ],
    );
  }
}

class _AlbumsHeader extends StatelessWidget {
  const _AlbumsHeader({required this.palette, required this.onCreate});

  final SpyPalette palette;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(Icons.layers_rounded, size: 18, color: p.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Album Của Bạn',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Tự do phân loại & sáng tạo danh sách bài hát yêu thích',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        FilledButton.icon(
          onPressed: onCreate,
          style: FilledButton.styleFrom(
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          ),
          icon: const Icon(Icons.add_rounded, size: 16),
          label: const Text(
            'Tạo Album mới',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _AlbumsView extends StatelessWidget {
  const _AlbumsView({
    required this.controller,
    required this.palette,
    required this.onCreate,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;

    if (c.albums.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(top: 20),
        constraints: const BoxConstraints(minHeight: 292),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.border),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
                color: p.surfaceElevated.withValues(alpha: 0.4),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.create_new_folder_outlined,
                size: 24,
                color: p.accent,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Chưa có album nào',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Hãy tạo album đầu tiên để gom các bản nhạc yêu thích vào một danh sách phát riêng!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onCreate,
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: p.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text(
                'TẠO NGAY BÂY GIỜ',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final selectedAlbum = c.selectedAlbumId == null
        ? null
        : c.albums.where((a) => a.id == c.selectedAlbumId).firstOrNull;
    if (selectedAlbum != null) {
      return SpyAlbumDetail(
        controller: c,
        title: selectedAlbum.name,
        artist: 'Bạn',
        description: 'Bộ sưu tập bài hát bạn đã tạo trên Spytify.',
        coverLabel: selectedAlbum.name,
        coverPath: selectedAlbum.coverArt,
        coverUrl: selectedAlbum.coverArt,
        overline: 'Album Của Bạn',
        tracks: c.selectedAlbumTracks,
        onBack: c.closeAlbum,
        onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
        onEditAlbum: () async {
          final path = await Win32Bridge.pickImageFile();
          if (path == null || !context.mounted) return;
          final cropped = await showAvatarCropDialog(
            context,
            path,
            palette: p,
            title: 'Cắt ảnh bìa album',
          );
          if (cropped != null) {
            await c.setAlbumCover(selectedAlbum.id, cropped);
          }
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900
                ? 4
                : (constraints.maxWidth >= 620 ? 3 : 2);
            const spacing = 16.0;
            final cardW = (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: 20,
              children: List.generate(c.albums.length, (index) {
                final alb = c.albums[index];
                final selected = c.selectedAlbumId == alb.id;
                final accent = index.isEven
                    ? p.accent
                    : Color.lerp(p.accent, const Color(0xFF6366F1), 0.55)!;
                return SizedBox(
                  width: cardW,
                  child: InkWell(
                    onTap: () => c.openAlbum(alb.id),
                    borderRadius: BorderRadius.circular(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color.lerp(accent, Colors.white, 0.22)!,
                                        Color.lerp(accent, Colors.black, 0.62)!,
                                      ],
                                    ),
                                  ),
                                ),
                                if (alb.coverArt != null &&
                                    alb.coverArt!.isNotEmpty)
                                  Positioned.fill(
                                    child: SpyCoverImage(
                                      url: alb.coverArt,
                                      filePath: alb.coverArt,
                                      fit: BoxFit.cover,
                                      fallback: const SizedBox.shrink(),
                                    ),
                                  ),
                                const DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color(0x00000000),
                                        Color(0x99000000),
                                      ],
                                    ),
                                  ),
                                ),
                                if (alb.coverArt == null ||
                                    alb.coverArt!.isEmpty)
                                  Center(
                                    child: Icon(
                                      Icons.album_rounded,
                                      size: cardW * 0.30,
                                      color: const Color(0x66FFFFFF),
                                    ),
                                  ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 14,
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 26,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          color: const Color(0xDB0D0D12),
                                          child: Text(
                                            alb.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (selected)
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    child: Container(
                                      width: 26,
                                      height: 26,
                                      decoration: BoxDecoration(
                                        color: p.accent,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        Icons.check_rounded,
                                        size: 15,
                                        color: p.onAccent,
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: IconButton(
                                    tooltip: 'Xóa Album',
                                    onPressed: () => c.deleteAlbum(alb.id),
                                    iconSize: 15,
                                    color: Colors.white70,
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          alb.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${alb.trackCount} bài hát',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            );
          },
        ),
        if (c.selectedAlbumId != null) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                'Bài hát trong Album',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              if (c.selectedAlbumTracks.isNotEmpty)
                FilledButton.icon(
                  onPressed: () => c.playTrack(
                    c.selectedAlbumTracks.first,
                    queue: c.selectedAlbumTracks,
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: const Text('Phát Album'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SpyTrackTable(
            palette: p,
            tracks: c.selectedAlbumTracks,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage: 'Album chưa có bài hát nào.',
            onPlay: (track, _) =>
                c.playTrack(track, queue: c.selectedAlbumTracks),
            onToggleFavorite: c.toggleFavorite,
            onDownloadOffline: c.downloadTrackOffline,
          ),
        ],
      ],
    );
  }
}
