import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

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

Future<void> showImportAlbumDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _ImportAlbumDialog(controller: controller),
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
    Navigator.of(context).pop();
    await widget.controller.addTrackToAlbum(albumId, widget.track);
  }

  Future<void> _createAndAdd() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final c = widget.controller;
    Navigator.of(context).pop();
    await c.createAlbum(name);
    final albumId = c.selectedAlbumId;
    if (albumId != null) await c.addTrackToAlbum(albumId, widget.track);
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
                        child: _TitleAndNote(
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

class _CreateAlbumDialog extends StatefulWidget {
  const _CreateAlbumDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_CreateAlbumDialog> createState() => _CreateAlbumDialogState();
}

class _CreateAlbumDialogState extends State<_CreateAlbumDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final description = _descCtrl.text.trim();
    final c = widget.controller;
    Navigator.of(context).pop();
    final before = c.selectedAlbumId;
    await c.createAlbum(name);
    final albumId = c.selectedAlbumId;
    if (description.isNotEmpty && albumId != null && albumId != before) {
      await c.updateAlbumDetails(albumId, name: name, description: description);
    }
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
      body: Column(
        children: [
          SpyField(
            palette: p,
            controller: _nameCtrl,
            label: tr('Tên album', 'Album name'),
            hint: tr(
              'Ví dụ: Nhạc tập trung làm việc',
              'For example: Focus music',
            ),
            autofocus: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _create(),
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _descCtrl,
            label: tr('Mô tả (không bắt buộc)', 'Description (optional)'),
            hint: tr('Album này dành cho lúc nào?', 'When is this album for?'),
            maxLines: 3,
          ),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: tr('Tạo album', 'Create album'),
          primary: true,
          height: 44,
          onTap: _nameCtrl.text.trim().isEmpty ? null : _create,
        ),
      ],
    );
  }
}

class _ImportAlbumDialog extends StatefulWidget {
  const _ImportAlbumDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ImportAlbumDialog> createState() => _ImportAlbumDialogState();
}

class _ImportAlbumDialogState extends State<_ImportAlbumDialog> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  bool _importing = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  /// Nguồn nhạc nhận ra từ đường link, hoặc null khi chưa hỗ trợ.
  String? get _provider {
    final url = _urlCtrl.text.toLowerCase();
    if (url.contains('youtube.com') || url.contains('youtu.be')) {
      return 'YouTube';
    }
    if (url.contains('spotify.com')) return 'Spotify';
    if (url.contains('audius.co')) return 'Audius';
    if (url.contains('soundcloud.com')) return 'SoundCloud';
    return null;
  }

  Future<void> _import() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty || _importing) return;
    setState(() => _importing = true);
    final c = widget.controller;
    final name = _nameCtrl.text.trim();
    final before = c.selectedAlbumId;
    await c.importPlaylistUrl(url);
    final albumId = c.selectedAlbumId;
    if (name.isNotEmpty && albumId != null && albumId != before) {
      await c.updateAlbumDetails(albumId, name: name);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final hasUrl = _urlCtrl.text.trim().isNotEmpty;
    final provider = _provider;
    return SpyDialog(
      palette: p,
      title: tr('Nhập từ link', 'Import from a link'),
      subtitle: tr(
        'Lấy tên, ảnh bìa và toàn bộ bài hát của một playlist.',
        'Gets the name, cover and every song of a playlist.',
      ),
      dismissible: !_importing,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyField(
            palette: p,
            controller: _urlCtrl,
            label: tr('Link playlist hoặc album', 'Playlist or album link'),
            hint: tr('Dán link vào đây', 'Paste the link here'),
            autofocus: true,
            enabled: !_importing,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _import(),
          ),
          const SizedBox(height: 8),
          Text(
            provider != null
                ? tr('Đã nhận ra link $provider.', '$provider link recognized.')
                : tr(
                    'Hỗ trợ YouTube, SoundCloud, Audius và Spotify.',
                    'Works with YouTube, SoundCloud, Audius and Spotify.',
                  ),
            style: TextStyle(
              fontSize: 14,
              color: hasUrl && provider != null
                  ? p.textPrimary
                  : p.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _nameCtrl,
            label: tr('Tên album (không bắt buộc)', 'Album name (optional)'),
            hint: tr(
              'Để trống để giữ tên gốc',
              'Leave empty to keep the original name',
            ),
            enabled: !_importing,
          ),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: _importing ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _importing
              ? tr('Đang nhập', 'Importing')
              : tr('Nhập album', 'Import album'),
          primary: true,
          busy: _importing,
          height: 44,
          onTap: hasUrl ? _import : null,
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
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: widget.controller.palette,
      title: tr('Cắt ảnh bìa album', 'Crop album cover'),
    );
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
    final hasCover = _coverPath?.trim().isNotEmpty ?? false;
    return SpyDialog(
      palette: p,
      title: tr('Sửa album', 'Edit album'),
      dismissible: !_saving,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 112,
                child: SpyArt(
                  palette: p,
                  url: _coverPath,
                  label: hasCover || _coverChanged ? null : widget.album.name,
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
                      palette: p,
                      label: tr('Đổi ảnh bìa', 'Change cover'),
                      height: 44,
                      onTap: _saving ? null : _pickCover,
                    ),
                    if (hasCover)
                      SpyPillButton(
                        palette: p,
                        label: tr('Xóa ảnh', 'Remove picture'),
                        height: 44,
                        onTap: _saving
                            ? null
                            : () => setState(() {
                                _coverPath = null;
                                _coverChanged = true;
                              }),
                      ),
                  ],
                ),
              ),
            ],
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
  final Set<String> _selectedIds = {};
  late final List<TrackItem> _candidates;
  String _query = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final seen = c.selectedAlbumTracks.map((t) => t.id).toSet();
    _candidates = [
      for (final track in [...c.localTracks, ...c.favorites, ...c.history])
        if (seen.add(track.id)) track,
    ];
  }

  Future<void> _addSelected() async {
    if (_saving || _selectedIds.isEmpty) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final targets = _candidates
        .where((t) => _selectedIds.contains(t.id))
        .toList();
    try {
      for (final track in targets) {
        await widget.controller.addTrackToAlbum(widget.album.id, track);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Đã thêm ${targets.length} bài vào "${widget.album.name}".',
              'Added ${targets.length} songs to "${widget.album.name}".',
            ),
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
    final query = _query.trim().toLowerCase();
    final visible = [
      for (final track in _candidates)
        if (track.title.toLowerCase().contains(query) ||
            track.artist.toLowerCase().contains(query))
          track,
    ];
    final allSelected =
        visible.isNotEmpty && visible.every((t) => _selectedIds.contains(t.id));

    return SpyDialog(
      palette: p,
      title: tr('Thêm bài hát', 'Add songs'),
      subtitle: tr(
        'Chọn từ những bài đã thả tim, vừa nghe hoặc có trên máy.',
        'Choose from songs you liked, just played or have on this device.',
      ),
      width: 520,
      scrollable: false,
      dismissible: !_saving,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            onChanged: (value) => setState(() => _query = value),
            style: TextStyle(fontSize: 15, color: p.textPrimary),
            decoration: spyFieldDecoration(
              p,
              hint: tr('Tìm bài hát', 'Search songs'),
              prefix: Icon(Icons.search_rounded, color: p.textSecondary),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(
                    'Đã chọn ${_selectedIds.length} trên ${_candidates.length} bài',
                    '${_selectedIds.length} of ${_candidates.length} songs selected',
                  ),
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ),
              TextButton(
                onPressed: visible.isEmpty
                    ? null
                    : () => setState(() {
                        final ids = visible.map((t) => t.id);
                        allSelected
                            ? _selectedIds.removeAll(ids)
                            : _selectedIds.addAll(ids);
                      }),
                child: Text(
                  allSelected
                      ? tr('Bỏ chọn', 'Clear selection')
                      : tr('Chọn tất cả', 'Select all'),
                ),
              ),
            ],
          ),
          Flexible(
            child: visible.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Text(
                      _candidates.isEmpty
                          ? tr(
                              'Chưa có bài nào để thêm. Hãy nghe hoặc thả tim vài bài trước.',
                              'No songs to add yet. Play or like a few songs first.',
                            )
                          : tr('Không có bài nào khớp.', 'No matching songs.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: p.textSecondary),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: visible.length,
                    itemBuilder: (_, index) => _pickRow(p, visible[index]),
                  ),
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
          label: _selectedIds.isEmpty
              ? tr('Thêm vào album', 'Add to album')
              : tr(
                  'Thêm ${_selectedIds.length} bài',
                  'Add ${_selectedIds.length} songs',
                ),
          primary: true,
          busy: _saving,
          height: 44,
          onTap: _selectedIds.isEmpty ? null : _addSelected,
        ),
      ],
    );
  }

  Widget _pickRow(SpyPalette p, TrackItem track) {
    final checked = _selectedIds.contains(track.id);
    void toggle() => setState(
      () =>
          checked ? _selectedIds.remove(track.id) : _selectedIds.add(track.id),
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: toggle,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              buildTrackArtwork(
                url: track.coverArt,
                palette: p,
                size: 44,
                radius: 13,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _TitleAndNote(
                  palette: p,
                  title: track.title,
                  note: track.artist,
                ),
              ),
              Checkbox(
                value: checked,
                onChanged: (_) => toggle(),
                activeColor: p.accent,
                checkColor: p.onAccent,
                side: BorderSide(color: p.textSecondary, width: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TitleAndNote extends StatelessWidget {
  const _TitleAndNote({
    required this.palette,
    required this.title,
    required this.note,
  });

  final SpyPalette palette;
  final String title;
  final String note;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.textPrimary,
        ),
      ),
      Text(
        note,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, color: palette.textSecondary),
      ),
    ],
  );
}
