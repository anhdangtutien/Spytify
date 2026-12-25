import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/screens/library_source_screen.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_detail.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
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
      backgroundColor: p.isLight ? Colors.white : const Color(0xFF111114),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.borderStrong),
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
      backgroundColor: p.isLight ? Colors.white : const Color(0xFF111114),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.borderStrong),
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
        if (tab == 3 && c.selectedAlbumId == null)
          _AlbumsHeader(
            palette: p,
            onCreate: () => _showCreateAlbumDialog(context, c),
            onImport: () => _showImportAlbumDialog(context, c),
          )
        else if (tab != 3) ...[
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
        if (tab == 0)
          SpyTrackTable(
            palette: p,
            tracks: c.favorites,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage: 'Chưa có bài hát yêu thích nào. Nhấn biểu tượng tim ở kết quả tìm kiếm hoặc Player Bar.',
            onPlay: (track, _) => c.playTrack(track, queue: c.favorites),
            onToggleFavorite: c.toggleFavorite,
            onDownloadOffline: (t) => showDownloadOptionsModal(context, c, t),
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
            onDownloadOffline: (t) => showDownloadOptionsModal(context, c, t),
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
            onDownloadOffline: (t) => showDownloadOptionsModal(context, c, t),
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

Future<void> _showImportAlbumDialog(
  BuildContext context,
  FerrumController c,
) async {
  final urlCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final p = c.palette;
  var importing = false;

  String? detectProvider(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('youtube.com') || lower.contains('youtu.be')) {
      return 'youtube';
    }
    if (lower.contains('spotify.com')) return 'spotify';
    if (lower.contains('audius.co')) return 'audius';
    if (lower.contains('soundcloud.com') || lower.contains('on.soundcloud')) {
      return 'soundcloud';
    }
    return null;
  }

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'import_album_dismiss',
    barrierColor: Colors.black.withValues(alpha: 0.7),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (ctx, _, _) => StatefulBuilder(
      builder: (ctx, setState) {
        final rawUrl = urlCtrl.text.trim();
        final provider = detectProvider(rawUrl);
        final canSubmit = rawUrl.isNotEmpty && !importing;
        final cardBg = p.isLight ? p.dialogSurface : const Color(0xFF101015);

        Widget chip(String id, String label, String iconName, Color color) {
          final active = provider == id;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: active
                  ? color.withValues(alpha: 0.18)
                  : p.surfaceElevated.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active ? color.withValues(alpha: 0.7) : p.border,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SpyIcon(
                  iconName,
                  size: 13,
                  color: active ? color : p.textMuted,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? color : p.textSecondary,
                  ),
                ),
              ],
            ),
          );
        }

        return Center(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Dialog(
              backgroundColor: cardBg,
              surfaceTintColor: Colors.transparent,
              elevation: 24,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: p.borderStrong),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(22, 20, 16, 16),
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            p.accent.withValues(alpha: 0.16),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.4),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.link_rounded,
                              size: 20,
                              color: p.accent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Nhập Album từ liên kết',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Tự động lấy tên, ảnh bìa và toàn bộ bài hát',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 6, 22, 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              chip(
                                'youtube',
                                'YouTube',
                                'youtube',
                                const Color(0xFFEF4444),
                              ),
                              chip(
                                'soundcloud',
                                'SoundCloud',
                                'soundcloud',
                                const Color(0xFFF97316),
                              ),
                              chip(
                                'audius',
                                'Audius',
                                'audius',
                                const Color(0xFFA855F7),
                              ),
                              chip(
                                'spotify',
                                'Spotify',
                                'spotify',
                                const Color(0xFF10B981),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Đường link Playlist / Album *',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: urlCtrl,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Dán link YouTube, Spotify hoặc SoundCloud...',
                              hintStyle: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                              filled: true,
                              fillColor: p.surfaceElevated.withValues(
                                alpha: 0.45,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: p.borderStrong),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: p.accent,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Tên Album tùy chỉnh (không bắt buộc)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: nameCtrl,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Để trống để giữ tên gốc từ nền tảng',
                              hintStyle: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                              filled: true,
                              fillColor: p.surfaceElevated.withValues(
                                alpha: 0.45,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: p.border),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: p.accent,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton(
                                onPressed: importing
                                    ? null
                                    : () => Navigator.of(ctx).pop(),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.textSecondary,
                                  side: BorderSide(color: p.border),
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 11,
                                  ),
                                ),
                                child: const Text(
                                  'Hủy',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: !canSubmit
                                    ? null
                                    : () async {
                                        setState(() => importing = true);
                                        final customName = nameCtrl.text.trim();
                                        if (customName.isNotEmpty) {
                                          await c.createAlbum(customName);
                                        }
                                        await c.importPlaylistUrl(rawUrl);
                                        if (ctx.mounted) {
                                          Navigator.of(ctx).pop();
                                        }
                                      },
                                style: FilledButton.styleFrom(
                                  backgroundColor: p.accent,
                                  foregroundColor: p.onAccent,
                                  disabledBackgroundColor: p.accent.withValues(
                                    alpha: 0.25,
                                  ),
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 11,
                                  ),
                                ),
                                icon: importing
                                    ? SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: p.onAccent,
                                        ),
                                      )
                                    : const Icon(Icons.link_rounded, size: 16),
                                label: Text(
                                  importing
                                      ? 'Đang nhập...'
                                      : 'Nhập thành Album',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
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
            ),
          ),
        );
      },
    ),
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _AlbumsHeader extends StatelessWidget {
  const _AlbumsHeader({
    required this.palette,
    required this.onCreate,
    required this.onImport,
  });

  final SpyPalette palette;
  final VoidCallback onCreate;
  final VoidCallback onImport;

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
        const SizedBox(width: 10),
        OutlinedButton.icon(
          onPressed: onImport,
          style: OutlinedButton.styleFrom(
            foregroundColor: p.textPrimary,
            backgroundColor: p.surfaceElevated.withValues(alpha: 0.45),
            side: BorderSide(color: p.borderStrong),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          icon: Icon(Icons.link_rounded, size: 15, color: p.accent),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Nhập',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 7),
              SpyIcon('youtube', size: 13, color: p.textSecondary),
              const SizedBox(width: 4),
              SpyIcon('soundcloud', size: 13, color: p.textSecondary),
              const SizedBox(width: 4),
              SpyIcon('audius', size: 13, color: p.textSecondary),
              const SizedBox(width: 4),
              SpyIcon('spotify', size: 13, color: p.textSecondary),
            ],
          ),
        ),
        const SizedBox(width: 8),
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

Future<void> _showEditAlbumDialog(
  BuildContext context,
  FerrumController c,
  AlbumSummary album,
) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng',
    barrierColor: Colors.black.withValues(alpha: 0.65),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, _, _) => _EditAlbumDialog(controller: c, album: album),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: 10 * curved.value,
          sigmaY: 10 * curved.value,
        ),
        child: FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
}

class _EditAlbumDialog extends StatefulWidget {
  const _EditAlbumDialog({required this.controller, required this.album});

  final FerrumController controller;
  final AlbumSummary album;

  @override
  State<_EditAlbumDialog> createState() => _EditAlbumDialogState();
}

class _EditAlbumDialogState extends State<_EditAlbumDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  String? _coverPath;
  bool _coverChanged = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.album.name);
    _descCtrl = TextEditingController(
      text: widget.controller.albumDescription(widget.album.id),
    );
    _coverPath = widget.album.coverArt;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: widget.controller.palette,
      title: 'Cắt ảnh bìa album',
    );
    if (cropped != null && mounted) {
      setState(() {
        _coverPath = cropped;
        _coverChanged = true;
      });
    }
  }

  Future<void> _save() async {
    final cleanName = _nameCtrl.text.trim();
    if (cleanName.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.controller.updateAlbumDetails(
        widget.album.id,
        name: cleanName,
        description: _descCtrl.text.trim(),
        coverPath: _coverPath,
        updateCover: _coverChanged,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final bg = p.isLight ? Colors.white : const Color(0xFF101015);
    final inputFill = p.isLight
        ? const Color(0xFFF3F4F7)
        : const Color(0xFF181820);
    final hasCover = _coverPath != null && _coverPath!.trim().isNotEmpty;

    InputDecoration fieldDecoration(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 12.5, color: p.textMuted),
      filled: true,
      fillColor: inputFill,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.accent, width: 1.4),
      ),
    );

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 480,
          margin: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.borderStrong),
            boxShadow: const [
              BoxShadow(
                color: Color(0xB3000000),
                blurRadius: 40,
                offset: Offset(0, 18),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(22, 18, 14, 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      p.accent.withValues(alpha: 0.14),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: p.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: p.accent.withValues(alpha: 0.35),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.edit_rounded,
                        size: 17,
                        color: p.accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chỉnh sửa Album',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            'Cập nhật ảnh bìa, tên và mô tả bộ sưu tập',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 112,
                          height: 112,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.borderStrong),
                            color: inputFill,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: hasCover
                              ? SpyCoverImage(
                                  filePath: _coverPath,
                                  url: _coverPath,
                                  fallback: Center(
                                    child: Icon(
                                      Icons.album_rounded,
                                      size: 40,
                                      color: p.textMuted,
                                    ),
                                  ),
                                )
                              : Center(
                                  child: Icon(
                                    Icons.album_rounded,
                                    size: 40,
                                    color: p.textMuted,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ảnh bìa Album',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Khuyên dùng ảnh vuông độ phân giải cao (PNG/JPG).',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _saving ? null : _pickCover,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: p.textPrimary,
                                      side: BorderSide(color: p.borderStrong),
                                      shape: const StadiumBorder(),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                    icon: Icon(
                                      Icons.photo_camera_outlined,
                                      size: 14,
                                      color: p.accent,
                                    ),
                                    label: const Text(
                                      'Đổi ảnh bìa',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (hasCover)
                                    TextButton(
                                      onPressed: _saving
                                          ? null
                                          : () => setState(() {
                                              _coverPath = null;
                                              _coverChanged = true;
                                            }),
                                      style: TextButton.styleFrom(
                                        foregroundColor: p.textMuted,
                                        shape: const StadiumBorder(),
                                      ),
                                      child: const Text(
                                        'Xóa ảnh',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Tên Album *',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _nameCtrl,
                      style: TextStyle(fontSize: 13, color: p.textPrimary),
                      decoration: fieldDecoration('Nhập tên Album...'),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Mô tả (Tùy chọn)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _descCtrl,
                      maxLines: 3,
                      minLines: 2,
                      style: TextStyle(fontSize: 13, color: p.textPrimary),
                      decoration: fieldDecoration(
                        'Mô tả ngắn về album của bạn...',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textSecondary,
                            side: BorderSide(color: p.border),
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                          ),
                          child: const Text(
                            'Hủy',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 11,
                            ),
                          ),
                          icon: _saving
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: p.onAccent,
                                  ),
                                )
                              : const Icon(Icons.check_rounded, size: 16),
                          label: Text(
                            _saving ? 'Đang lưu...' : 'Lưu thay đổi',
                            style: const TextStyle(fontWeight: FontWeight.w700),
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
      ),
    );
  }
}

Future<void> _showAddTracksToAlbumDialog(
  BuildContext context,
  FerrumController c,
  AlbumSummary album,
) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng',
    barrierColor: Colors.black.withValues(alpha: 0.65),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (_, _, _) =>
        _AddTracksToAlbumDialog(controller: c, album: album),
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: 10 * curved.value,
          sigmaY: 10 * curved.value,
        ),
        child: FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
}

class _AddTracksToAlbumDialog extends StatefulWidget {
  const _AddTracksToAlbumDialog({
    required this.controller,
    required this.album,
  });

  final FerrumController controller;
  final AlbumSummary album;

  @override
  State<_AddTracksToAlbumDialog> createState() =>
      _AddTracksToAlbumDialogState();
}

class _AddTracksToAlbumDialogState extends State<_AddTracksToAlbumDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _selectedIds = {};
  late final List<TrackItem> _candidates;
  String _query = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final existingIds = c.selectedAlbumTracks.map((t) => t.id).toSet();
    final seen = <String>{};
    final list = <TrackItem>[];
    for (final source in [c.localTracks, c.favorites, c.history]) {
      for (final t in source) {
        if (existingIds.contains(t.id)) continue;
        if (!seen.add(t.id)) continue;
        list.add(t);
      }
    }
    _candidates = list;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _addSelected() async {
    if (_saving || _selectedIds.isEmpty) return;
    setState(() => _saving = true);
    final c = widget.controller;
    final targets = _candidates
        .where((t) => _selectedIds.contains(t.id))
        .toList();
    try {
      for (final track in targets) {
        await c.addTrackToAlbum(widget.album.id, track);
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Đã thêm ${targets.length} bài hát vào "${widget.album.name}".',
            style: const TextStyle(fontSize: 12),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final bg = p.isLight ? Colors.white : const Color(0xFF111114);
    final cardBg = p.isLight
        ? const Color(0xFFF6F7F9)
        : const Color(0xFF16161B);
    final inputFill = p.isLight
        ? const Color(0xFFF2F3F6)
        : const Color(0xFF18181E);

    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _candidates
        : _candidates
              .where(
                (t) =>
                    t.title.toLowerCase().contains(q) ||
                    t.artist.toLowerCase().contains(q),
              )
              .toList();

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 520,
          constraints: const BoxConstraints(maxHeight: 620),
          margin: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.borderStrong),
            boxShadow: const [
              BoxShadow(
                color: Color(0xB3000000),
                blurRadius: 44,
                offset: Offset(0, 20),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: p.isLight
                            ? const Color(0xFFF1F5F9)
                            : const Color(0xFF1C1C22),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.borderStrong),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.create_new_folder_outlined,
                        size: 18,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Thêm bài hát vào "${widget.album.name}"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'Chọn các bài hát bạn muốn đưa vào album này',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(30, 30),
                        padding: EdgeInsets.zero,
                      ),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 19,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(height: 1, color: p.border),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      'Đã chọn: ${_selectedIds.length} / ${_candidates.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => setState(() {
                        _selectedIds
                          ..clear()
                          ..addAll(filtered.map((t) => t.id));
                      }),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: p.borderStrong),
                        ),
                        child: Text(
                          'Chọn tất cả',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => setState(() => _selectedIds.clear()),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          'Bỏ chọn',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Tìm bài hát...',
                    hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 16,
                      color: p.textMuted,
                    ),
                    filled: true,
                    fillColor: inputFill,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.border),
                    ),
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
                Flexible(
                  child: Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: filtered.isEmpty
                        ? SizedBox(
                            height: 140,
                            child: Center(
                              child: Text(
                                _candidates.isEmpty
                                    ? 'Chưa có bài hát nào để thêm (quét nhạc local hoặc nghe thêm bài hát).'
                                    : 'Không tìm thấy bài hát phù hợp.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            shrinkWrap: true,
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: p.border),
                            itemBuilder: (_, idx) {
                              final t = filtered[idx];
                              final checked = _selectedIds.contains(t.id);
                              final isLocal = t.source == TrackSource.local;
                              return InkWell(
                                onTap: () => setState(() {
                                  if (checked) {
                                    _selectedIds.remove(t.id);
                                  } else {
                                    _selectedIds.add(t.id);
                                  }
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          color: checked
                                              ? p.accent
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                          border: Border.all(
                                            color: checked
                                                ? p.accent
                                                : p.borderStrong,
                                            width: 1.4,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: checked
                                            ? Icon(
                                                Icons.check_rounded,
                                                size: 13,
                                                color: p.onAccent,
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              t.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              t.artist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (isLocal) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(
                                              0xFF10B981,
                                            ).withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: const Color(
                                                0xFF10B981,
                                              ).withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: const Text(
                                            'LOCAL',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF10B981),
                                              letterSpacing: 0.4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textSecondary,
                        side: BorderSide(color: p.borderStrong),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                      child: const Text(
                        'Hủy',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: (_saving || _selectedIds.isEmpty)
                          ? null
                          : _addSelected,
                      style: FilledButton.styleFrom(
                        backgroundColor: _selectedIds.isEmpty
                            ? p.surfaceElevated
                            : p.accent,
                        foregroundColor: _selectedIds.isEmpty
                            ? p.textMuted
                            : p.onAccent,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 15,
                      ),
                      label: Text(
                        _saving
                            ? 'Đang thêm...'
                            : 'Thêm (${_selectedIds.length} bài)',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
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
        description: c.albumDescription(selectedAlbum.id),
        coverLabel: selectedAlbum.name,
        coverPath: selectedAlbum.coverArt,
        coverUrl: selectedAlbum.coverArt,
        overline: 'Album Của Bạn',
        tracks: c.selectedAlbumTracks,
        onBack: c.closeAlbum,
        onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
        onDownloadAlbum: () => showAlbumDownloadOptionsModal(
          context,
          c,
          albumTitle: selectedAlbum.name,
          tracks: c.selectedAlbumTracks,
        ),
        onAddTrack: () => _showAddTracksToAlbumDialog(
          context,
          c,
          selectedAlbum,
        ),
        onEditAlbum: () => _showEditAlbumDialog(context, c, selectedAlbum),
        onDeleteAlbum: () => c.deleteAlbum(selectedAlbum.id),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 16.0;
            final cols = (constraints.maxWidth / 176).floor().clamp(2, 6);
            final cardW = ((constraints.maxWidth - spacing * (cols - 1)) / cols)
                .clamp(120.0, 176.0);
            return Wrap(
              spacing: spacing,
              runSpacing: 18,
              children: List.generate(c.albums.length, (index) {
                final alb = c.albums[index];
                final selected = c.selectedAlbumId == alb.id;
                final accent = index.isEven
                    ? p.accent
                    : Color.lerp(p.accent, const Color(0xFF6366F1), 0.55)!;
                return _AlbumVinylCard(
                  width: cardW,
                  album: alb,
                  accent: accent,
                  palette: p,
                  selected: selected,
                  onTap: () => c.openAlbum(alb.id),
                  onDelete: () => c.deleteAlbum(alb.id),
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
            onDownloadOffline: (t) => showDownloadOptionsModal(context, c, t),
          ),
        ],
      ],
    );
  }
}

class _AlbumVinylCard extends StatefulWidget {
  const _AlbumVinylCard({
    required this.width,
    required this.album,
    required this.accent,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final double width;
  final AlbumSummary album;
  final Color accent;
  final SpyPalette palette;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  State<_AlbumVinylCard> createState() => _AlbumVinylCardState();
}

class _AlbumVinylCardState extends State<_AlbumVinylCard>
    with SingleTickerProviderStateMixin {
  bool _hovered = false;
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  void _setHover(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
    if (value) {
      _spinCtrl.repeat();
    } else {
      _spinCtrl.stop();
    }
  }

  Widget _coverGraphic({double dimOpacity = 1.0}) {
    final hasArt =
        widget.album.coverArt != null && widget.album.coverArt!.isNotEmpty;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(widget.accent, Colors.white, 0.22)!,
                Color.lerp(widget.accent, Colors.black, 0.62)!,
              ],
            ),
          ),
        ),
        if (hasArt)
          Opacity(
            opacity: dimOpacity,
            child: SpyCoverImage(
              url: widget.album.coverArt,
              filePath: widget.album.coverArt,
              fit: BoxFit.cover,
              fallback: const SizedBox.shrink(),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    final p = widget.palette;
    final alb = widget.album;
    final vinylSize = w * 0.86;
    final hasArt = alb.coverArt != null && alb.coverArt!.isNotEmpty;
    const dur = Duration(milliseconds: 300);
    const vinylDur = Duration(milliseconds: 460);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: w,
          padding: const EdgeInsets.fromLTRB(6, 28, 6, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: _hovered
                ? p.surfaceElevated.withValues(alpha: 0.35)
                : Colors.transparent,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Layer 3: Back tilted obsidian sleeve
                    Positioned.fill(
                      child: AnimatedOpacity(
                        duration: dur,
                        curve: Curves.easeOut,
                        opacity: _hovered ? 0.85 : 0.0,
                        child: AnimatedContainer(
                          duration: dur,
                          curve: Curves.easeOut,
                          transformAlignment: Alignment.center,
                          transform: Matrix4.identity()
                            ..translateByDouble(
                              _hovered ? 12.0 : 0.0,
                              _hovered ? -8.0 : 0.0,
                              0.0,
                              1.0,
                            )
                            ..rotateZ(_hovered ? 4.5 * math.pi / 180.0 : 0.0)
                            ..scaleByDouble(
                              _hovered ? 1.0 : 0.96,
                              _hovered ? 1.0 : 0.96,
                              1.0,
                              1.0,
                            ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: const Color(0xFF181820),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x73000000),
                                blurRadius: 24,
                                offset: Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: _coverGraphic(dimOpacity: 0.45),
                          ),
                        ),
                      ),
                    ),

                    // Layer 2: Middle tilted obsidian sleeve
                    Positioned.fill(
                      child: AnimatedOpacity(
                        duration: dur,
                        curve: Curves.easeOut,
                        opacity: _hovered ? 0.95 : 0.0,
                        child: AnimatedContainer(
                          duration: dur,
                          curve: Curves.easeOut,
                          transformAlignment: Alignment.center,
                          transform: Matrix4.identity()
                            ..translateByDouble(
                              _hovered ? 7.0 : 0.0,
                              _hovered ? -4.0 : 0.0,
                              0.0,
                              1.0,
                            )
                            ..rotateZ(_hovered ? 2.2 * math.pi / 180.0 : 0.0)
                            ..scaleByDouble(
                              _hovered ? 1.0 : 0.98,
                              _hovered ? 1.0 : 0.98,
                              1.0,
                              1.0,
                            ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: const Color(0xFF121219),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x8C000000),
                                blurRadius: 28,
                                offset: Offset(0, 12),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: _coverGraphic(dimOpacity: 0.70),
                          ),
                        ),
                      ),
                    ),

                    // Rising & Spinning Glossy Vinyl Disc
                    Positioned(
                      top: 0,
                      left: (w - 12 - vinylSize) / 2,
                      width: vinylSize,
                      height: vinylSize,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          duration: vinylDur,
                          curve: Curves.easeOut,
                          opacity: _hovered ? 1.0 : 0.0,
                          child: AnimatedContainer(
                            duration: vinylDur,
                            curve: Curves.easeOut,
                            transformAlignment: Alignment.center,
                            transform: Matrix4.identity()
                              ..translateByDouble(
                                0.0,
                                _hovered ? -w * 0.30 : 8.0,
                                0.0,
                                1.0,
                              )
                              ..scaleByDouble(
                                _hovered ? 1.0 : 0.90,
                                _hovered ? 1.0 : 0.90,
                                1.0,
                                1.0,
                              ),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0xEB000000),
                                  blurRadius: 28,
                                  offset: Offset(0, 12),
                                ),
                              ],
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                RotationTransition(
                                  turns: _spinCtrl,
                                  child: ClipOval(
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        const ColoredBox(
                                          color: Color(0xFF08080C),
                                        ),
                                        if (hasArt)
                                          Opacity(
                                            opacity: 0.22,
                                            child: SpyCoverImage(
                                              url: alb.coverArt,
                                              filePath: alb.coverArt,
                                              fit: BoxFit.cover,
                                              fallback: const SizedBox.shrink(),
                                            ),
                                          ),
                                        CustomPaint(
                                          painter: _VinylGroovePainter(
                                            showSheen: false,
                                          ),
                                        ),
                                        Center(
                                          child: Container(
                                            width: vinylSize * 0.50,
                                            height: vinylSize * 0.50,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              gradient: RadialGradient(
                                                center: const Alignment(
                                                  -0.3,
                                                  -0.4,
                                                ),
                                                radius: 0.95,
                                                colors: [
                                                  widget.accent,
                                                  const Color(0xFF14141C),
                                                ],
                                              ),
                                              border: Border.all(
                                                color: Colors.white.withValues(
                                                  alpha: 0.22,
                                                ),
                                                width: 1.5,
                                              ),
                                              boxShadow: const [
                                                BoxShadow(
                                                  color: Color(0xE0000000),
                                                  blurRadius: 4,
                                                  spreadRadius: 1,
                                                ),
                                              ],
                                            ),
                                            child: ClipOval(
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  if (hasArt)
                                                    SpyCoverImage(
                                                      url: alb.coverArt,
                                                      filePath: alb.coverArt,
                                                      fit: BoxFit.cover,
                                                      fallback: const SizedBox
                                                          .shrink(),
                                                    ),
                                                  Center(
                                                    child: Container(
                                                      width: vinylSize * 0.085,
                                                      height: vinylSize * 0.085,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: const Color(
                                                          0xFF09090C,
                                                        ),
                                                        border: Border.all(
                                                          color: Colors.white
                                                              .withValues(
                                                                alpha: 0.35,
                                                              ),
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
                                IgnorePointer(
                                  child: CustomPaint(
                                    painter: _VinylGroovePainter(
                                      showSheen: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Layer 1: Front Square Cover
                    Positioned.fill(
                      child: AnimatedContainer(
                        duration: dur,
                        curve: Curves.easeOut,
                        transformAlignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..translateByDouble(
                            _hovered ? -4.0 : 0.0,
                            _hovered ? 2.0 : 0.0,
                            0.0,
                            1.0,
                          )
                          ..scaleByDouble(
                            _hovered ? 1.01 : 1.0,
                            _hovered ? 1.01 : 1.0,
                            1.0,
                            1.0,
                          ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: const Color(0xFF0E0E0E),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: _hovered ? 0.68 : 0.48,
                              ),
                              blurRadius: _hovered ? 34 : 24,
                              offset: Offset(0, _hovered ? 16 : 10),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _coverGraphic(),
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
                              if (!hasArt)
                                Center(
                                  child: Icon(
                                    Icons.album_rounded,
                                    size: w * 0.28,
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
                              if (widget.selected)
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
                                  onPressed: widget.onDelete,
                                  iconSize: 16,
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
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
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
      ),
    );
  }
}

class _VinylGroovePainter extends CustomPainter {
  _VinylGroovePainter({required this.showSheen});

  final bool showSheen;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    if (!showSheen) {
      final groovePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Colors.white.withValues(alpha: 0.08);
      for (var r = radius * 0.56; r < radius * 0.96; r += 3.5) {
        canvas.drawCircle(center, r, groovePaint);
      }
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.14);
      canvas.drawCircle(center, radius * 0.72, ringPaint);
      return;
    }

    final sheenRect = Rect.fromCircle(center: center, radius: radius);
    final sheenPaint = Paint()
      ..shader = const SweepGradient(
        startAngle: 0.55,
        colors: [
          Color(0x00FFFFFF),
          Color(0x3DFFFFFF),
          Color(0x00FFFFFF),
          Color(0x00FFFFFF),
          Color(0x24FFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: [0.0, 0.09, 0.19, 0.54, 0.63, 0.74],
      ).createShader(sheenRect);
    canvas.drawCircle(center, radius, sheenPaint);

    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = Colors.white.withValues(alpha: 0.22);
    canvas.drawCircle(center, radius - 0.5, rimPaint);
  }

  @override
  bool shouldRepaint(covariant _VinylGroovePainter oldDelegate) =>
      oldDelegate.showSheen != showSheen;
}
