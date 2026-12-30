import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/song_picker.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';

Future<void> showAddToAlbumDialog(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) async {
  if (controller.albums.isEmpty) await controller.loadAlbums();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _AddToAlbumDialog(controller: controller, track: track),
  );
}

Future<void> showCreateAlbumDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _CreateAlbumDialog(controller: controller),
);

Future<void> showEditAlbumDialog(
  BuildContext context,
  FerrumController controller,
  AlbumSummary album,
) => showDialog<void>(
  context: context,
  builder: (_) => _EditAlbumDialog(controller: controller, album: album),
);

Future<void> showAddTracksToAlbumDialog(
  BuildContext context,
  FerrumController controller,
  AlbumSummary album,
) => showDialog<void>(
  context: context,
  builder: (_) => _AddTracksToAlbumDialog(controller: controller, album: album),
);

/// Hỏi lại rồi mới xóa album.
Future<void> confirmDeleteAlbum(
  BuildContext context,
  FerrumController controller,
  AlbumSummary album,
) async {
  final confirmed = await showSpyConfirm(
    context,
    palette: controller.palette,
    title: tr('Xóa album này?', 'Delete this album?'),
    message: tr(
      '"${album.name}" sẽ bị xóa khỏi kho nhạc. Các bài hát bên trong vẫn '
          'còn ở những danh sách khác.',
      '"${album.name}" will be removed from your library. Its songs stay in your other lists.',
    ),
    confirmLabel: tr('Xóa album', 'Delete album'),
  );
  if (confirmed) await controller.deleteAlbum(album.id);
}

class _AddToAlbumDialog extends StatefulWidget {
  const _AddToAlbumDialog({required this.controller, required this.track});

  final FerrumController controller;
  final TrackItem track;

  @override
  State<_AddToAlbumDialog> createState() => _AddToAlbumDialogState();
}

class _AddToAlbumDialogState extends State<_AddToAlbumDialog> {
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _addTo(String albumId) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    await _addAndTell(albumId, messenger);
  }

  /// Khung đã đóng, nên báo kết quả bằng thanh nhỏ: đã thêm, có sẵn hoặc lỗi.
  Future<void> _addAndTell(
    String albumId,
    ScaffoldMessengerState? messenger,
  ) async {
    final c = widget.controller;
    await c.addTrackToAlbum(albumId, widget.track);
    final notice = c.statusNotice;
    if (notice == null || messenger == null || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _createAndAdd() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final c = widget.controller;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    await c.createAlbum(name);
    final albumId = c.selectedAlbumId;
    if (albumId != null) await _addAndTell(albumId, messenger);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    return SpyDialog(
      palette: p,
      title: tr('Thêm vào album', 'Add to album'),
      subtitle: widget.track.title,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final album in c.albums)
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => _addTo(album.id),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 46,
                        child: SpyArt(
                          palette: p,
                          url: album.coverArt,
                          label: album.name,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: SongTitleAndNote(
                          palette: p,
                          title: album.name,
                          note: tr(
                            '${album.trackCount} bài',
                            '${album.trackCount} songs',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (c.albums.isNotEmpty) const SizedBox(height: 14),
          SpyField(
            palette: p,
            controller: _nameCtrl,
            label: c.albums.isEmpty
                ? tr(
                    'Bạn chưa có album nào, tạo album đầu tiên',
                    'You have no albums yet. Create your first one',
                  )
                : tr('Hoặc tạo album mới', 'Or create a new album'),
            hint: tr('Tên album', 'Album name'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _createAndAdd(),
          ),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Tạo và thêm', 'Create and add'),
          primary: true,
          height: 44,
          onTap: _nameCtrl.text.trim().isEmpty ? null : _createAndAdd,
        ),
      ],
    );
  }
}

/// Chọn rồi cắt một ảnh bìa vuông; null khi người dùng thôi.
Future<String?> _pickAlbumCover(
  BuildContext context,
  FerrumController controller,
) async {
  final path = await Win32Bridge.pickImageFile();
  if (path == null || !context.mounted) return null;
  return showAvatarCropDialog(
    context,
    path,
    palette: controller.palette,
    title: tr('Cắt ảnh bìa album', 'Crop album cover'),
  );
}

class _CoverPicker extends StatelessWidget {
  const _CoverPicker({
    required this.palette,
    required this.coverPath,
    required this.onPick,
    required this.onRemove,
    this.albumName,
    this.enabled = true,
  });

  final SpyPalette palette;
  final String? coverPath;

  /// Chữ hiện trên ô ảnh khi chưa có bìa.
  final String? albumName;
  final VoidCallback onPick;
  final VoidCallback onRemove;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final hasCover = coverPath?.trim().isNotEmpty ?? false;
    return Row(
      children: [
        SizedBox.square(
          dimension: 112,
          child: SpyArt(
            palette: palette,
            url: coverPath,
            label: hasCover ? null : albumName,
            radius: 24,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SpyPillButton(
                palette: palette,
                label: hasCover
                    ? tr('Đổi ảnh bìa', 'Change cover')
                    : tr('Thêm ảnh bìa', 'Add cover'),
                height: 44,
                onTap: enabled ? onPick : null,
              ),
              if (hasCover)
                SpyPillButton(
                  palette: palette,
                  label: tr('Xóa ảnh', 'Remove picture'),
                  height: 44,
                  onTap: enabled ? onRemove : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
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
  final PickedSongs _picked = {};
  String? _coverPath;
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final cover = await _pickAlbumCover(context, widget.controller);
    if (cover != null && mounted) setState(() => _coverPath = cover);
  }

  Future<void> _create() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() {
      _creating = true;
      _error = null;
    });
    final c = widget.controller;
    final description = _descCtrl.text.trim();
    final before = c.selectedAlbumId;
    await c.createAlbum(name);
    final albumId = c.selectedAlbumId;
    if (albumId == null || albumId == before) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = tr(
          'Chưa tạo được album. Hãy thử lại.',
          "Couldn't create the album. Try again.",
        );
      });
      return;
    }
    // Đặt bìa trước, vì album chưa có bìa sẽ lấy ảnh của bài đầu tiên.
    if (description.isNotEmpty || _coverPath != null) {
      await c.updateAlbumDetails(
        albumId,
        name: name,
        description: description,
        coverPath: _coverPath,
        updateCover: _coverPath != null,
      );
    }
    if (_picked.isNotEmpty) {
      await c.addTracksToAlbum(albumId, _picked.values.toList());
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: tr('Tạo album mới', 'Create a new album'),
      subtitle: tr(
        'Gom những bài bạn thích vào một danh sách riêng.',
        'Collect songs you like in one list.',
      ),
      width: 560,
      dismissible: !_creating,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CoverPicker(
            palette: p,
            coverPath: _coverPath,
            enabled: !_creating,
            onPick: _pickCover,
            onRemove: () => setState(() => _coverPath = null),
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _nameCtrl,
            label: tr('Tên album', 'Album name'),
            hint: tr(
              'Ví dụ: Nhạc tập trung làm việc',
              'For example: Focus music',
            ),
            autofocus: true,
            enabled: !_creating,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _create(),
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _descCtrl,
            label: tr('Mô tả (không bắt buộc)', 'Description (optional)'),
            hint: tr('Album này dành cho lúc nào?', 'When is this album for?'),
            enabled: !_creating,
            maxLines: 2,
          ),
          const SizedBox(height: 18),
          SpyFieldLabel(
            palette: p,
            label: _picked.isEmpty
                ? tr('Thêm bài (không bắt buộc)', 'Add songs (optional)')
                : tr(
                    'Đã chọn ${_picked.length} bài',
                    '${_picked.length} songs selected',
                  ),
          ),
          SongPicker(
            controller: widget.controller,
            picked: _picked,
            enabled: !_creating,
            onChanged: () => setState(() {}),
          ),
          if (_error != null) SpyDialogError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: _creating ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: tr('Tạo album', 'Create album'),
          primary: true,
          busy: _creating,
          height: 44,
          onTap: _nameCtrl.text.trim().isEmpty ? null : _create,
        ),
      ],
    );
  }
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
    final cropped = await _pickAlbumCover(context, widget.controller);
    if (cropped == null || !mounted) return;
    setState(() {
      _coverPath = cropped;
      _coverChanged = true;
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.controller.updateAlbumDetails(
        widget.album.id,
        name: name,
        description: _descCtrl.text.trim(),
        coverPath: _coverPath,
        updateCover: _coverChanged,
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: tr('Sửa album', 'Edit album'),
      dismissible: !_saving,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CoverPicker(
            palette: p,
            coverPath: _coverPath,
            albumName: _coverChanged ? null : widget.album.name,
            enabled: !_saving,
            onPick: _pickCover,
            onRemove: () => setState(() {
              _coverPath = null;
              _coverChanged = true;
            }),
          ),
          const SizedBox(height: 20),
          SpyField(
            palette: p,
            controller: _nameCtrl,
            label: tr('Tên album', 'Album name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _descCtrl,
            label: tr('Mô tả (không bắt buộc)', 'Description (optional)'),
            maxLines: 3,
          ),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: _saving ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _saving
              ? tr('Đang lưu', 'Saving')
              : tr('Lưu thay đổi', 'Save changes'),
          primary: true,
          busy: _saving,
          height: 44,
          onTap: _nameCtrl.text.trim().isEmpty ? null : _save,
        ),
      ],
    );
  }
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
  final PickedSongs _picked = {};
  bool _saving = false;

  Future<void> _addPicked() async {
    if (_saving || _picked.isEmpty) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final count = _picked.length;
    // Chỉ còn lời nhắn khi có bài bị bỏ qua vì đã có sẵn.
    widget.controller.statusNotice = null;
    final ok = await widget.controller.addTracksToAlbum(
      widget.album.id,
      _picked.values.toList(),
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _saving = false);
      return;
    }
    final skipped = widget.controller.statusNotice;
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          widget.controller.rustReady && skipped != null
              ? skipped
              : tr(
                  'Đã thêm $count bài vào "${widget.album.name}".',
                  'Added $count songs to "${widget.album.name}".',
                ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: tr('Thêm bài hát', 'Add songs'),
      subtitle: tr(
        'Chọn từ kho nhạc hoặc tìm trên YouTube, SoundCloud và Audius.',
        'Choose from your library or search YouTube, SoundCloud and Audius.',
      ),
      width: 560,
      scrollable: false,
      dismissible: !_saving,
      body: SongPicker(
        controller: widget.controller,
        picked: _picked,
        excludedIds: {
          for (final track in widget.controller.selectedAlbumTracks) track.id,
        },
        enabled: !_saving,
        scrolls: true,
        onChanged: () => setState(() {}),
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: _saving ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _picked.isEmpty
              ? tr('Thêm vào album', 'Add to album')
              : tr('Thêm ${_picked.length} bài', 'Add ${_picked.length} songs'),
          primary: true,
          busy: _saving,
          height: 44,
          onTap: _picked.isEmpty ? null : _addPicked,
        ),
      ],
    );
  }
}
