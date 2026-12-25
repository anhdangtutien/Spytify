import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

const _mp4Resolutions = <String>[
  'Tự động',
  '2160p',
  '1440p',
  '1080p',
  '720p',
  '480p',
  '360p',
];

int _resolutionToHeight(String label) {
  return switch (label) {
    '2160p' => 2160,
    '1440p' => 1440,
    '1080p' => 1080,
    '720p' => 720,
    '480p' => 480,
    '360p' => 360,
    _ => 1080,
  };
}

Future<void> showDownloadOptionsModal(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) => showDialog<void>(
  context: context,
  builder: (_) => _DownloadOptionsDialog(
    controller: controller,
    title: 'Tải xuống',
    subtitle: '${track.title} · ${track.artist}',
    tracks: [track],
    isAlbum: false,
  ),
);

Future<void> showAlbumDownloadOptionsModal(
  BuildContext context,
  FerrumController controller, {
  required String albumTitle,
  required List<TrackItem> tracks,
}) => showDialog<void>(
  context: context,
  builder: (_) => _DownloadOptionsDialog(
    controller: controller,
    title: 'Tải album xuống',
    subtitle: albumTitle,
    tracks: tracks,
    isAlbum: true,
  ),
);

class _DownloadOptionsDialog extends StatefulWidget {
  const _DownloadOptionsDialog({
    required this.controller,
    required this.title,
    required this.subtitle,
    required this.tracks,
    required this.isAlbum,
  });

  final FerrumController controller;
  final String title;
  final String subtitle;
  final List<TrackItem> tracks;
  final bool isAlbum;

  @override
  State<_DownloadOptionsDialog> createState() => _DownloadOptionsDialogState();
}

class _DownloadOptionsDialogState extends State<_DownloadOptionsDialog> {
  bool _includeVideo = false;
  String _resolution = '1080p';
  String _query = '';
  bool _busy = false;
  late final Set<String> _selectedIds;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    if (widget.isAlbum && widget.tracks.isNotEmpty) {
      final notDownloaded = widget.tracks
          .where((t) => !c.isTrackDownloaded(t))
          .map((t) => t.id)
          .toSet();
      _selectedIds = notDownloaded.isNotEmpty
          ? notDownloaded
          : widget.tracks.map((t) => t.id).toSet();
    } else {
      _selectedIds = widget.tracks.map((t) => t.id).toSet();
    }
  }

  void _selectNotDownloaded() {
    final c = widget.controller;
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(
          widget.tracks
              .where(
                (t) => _includeVideo
                    ? !c.isTrackVideoDownloaded(t)
                    : !c.isTrackDownloaded(t),
              )
              .map((t) => t.id),
        );
    });
  }

  void _selectAll() {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(widget.tracks.map((t) => t.id));
    });
  }

  void _clearSelection() {
    setState(() => _selectedIds.clear());
  }

  Future<void> _startDownload() async {
    if (_busy || _selectedIds.isEmpty) return;
    setState(() => _busy = true);
    final c = widget.controller;
    final targets = widget.tracks
        .where((t) => _selectedIds.contains(t.id))
        .toList();
    final height = _resolutionToHeight(_resolution);

    try {
      for (final track in targets) {
        if (_includeVideo) {
          await c.downloadTrackMp4(track, maxHeight: height);
        } else {
          await c.downloadTrackOffline(track);
        }
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      final notice = targets.length == 1
          ? (c.statusNotice ??
                'Đã tải "${targets.first.title}" (${_includeVideo ? 'MP4 $_resolution' : 'Audio'})')
          : 'Đã hoàn tất tải ${targets.length} bài hát (${_includeVideo ? 'MP4 $_resolution' : 'Audio'}).';
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 2)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final query = _query.trim().toLowerCase();
    final visible = [
      for (final track in widget.tracks)
        if (track.title.toLowerCase().contains(query) ||
            track.artist.toLowerCase().contains(query))
          track,
    ];
    final picking = widget.isAlbum && widget.tracks.isNotEmpty;

    return SpyDialog(
      palette: p,
      title: widget.title,
      subtitle: widget.subtitle,
      width: 540,
      dismissible: !_busy,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FormatOption(
            palette: p,
            icon: Icons.headphones_rounded,
            title: 'Chỉ tải nhạc',
            note: 'File .m4a hoặc .mp3, nhẹ và tải nhanh.',
            selected: !_includeVideo,
            onTap: () => setState(() => _includeVideo = false),
          ),
          const SizedBox(height: 10),
          _FormatOption(
            palette: p,
            icon: Icons.movie_outlined,
            title: 'Tải kèm video',
            note: 'File .mp4, xem được khi không có mạng.',
            selected: _includeVideo,
            onTap: () => setState(() => _includeVideo = true),
          ),
          if (_includeVideo) ...[
            const SizedBox(height: 18),
            SpyFieldLabel(palette: p, label: 'Độ nét video YouTube'),
            Wrap(
              children: [
                for (final resolution in _mp4Resolutions)
                  SpyChoicePill(
                    palette: p,
                    label: resolution,
                    selected: _resolution == resolution,
                    onTap: () => setState(() => _resolution = resolution),
                  ),
              ],
            ),
          ],
          if (picking) ...[
            const SizedBox(height: 18),
            SpyFieldLabel(
              palette: p,
              label:
                  'Đã chọn ${_selectedIds.length} trên ${widget.tracks.length} bài',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, action) in [
                  ('Chưa tải', _selectNotDownloaded),
                  ('Tất cả', _selectAll),
                  ('Bỏ chọn', _clearSelection),
                ])
                  SpyPillButton(
                    palette: p,
                    label: label,
                    height: 44,
                    onTap: action,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              onChanged: (value) => setState(() => _query = value),
              style: TextStyle(fontSize: 15, color: p.textPrimary),
              decoration: spyFieldDecoration(
                p,
                hint: 'Tìm trong album',
                prefix: Icon(Icons.search_rounded, color: p.textSecondary),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 260,
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        'Không có bài nào khớp.',
                        style: TextStyle(fontSize: 15, color: p.textSecondary),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, index) => _trackRow(p, visible[index]),
                    ),
            ),
          ],
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: 'Hủy',
          height: 44,
          onTap: _busy ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _busy
              ? 'Đang tải'
              : picking
              ? 'Tải ${_selectedIds.length} bài'
              : 'Tải xuống ngay',
          primary: true,
          busy: _busy,
          height: 44,
          onTap: _selectedIds.isEmpty ? null : _startDownload,
        ),
      ],
    );
  }

  Widget _trackRow(SpyPalette p, TrackItem track) {
    final c = widget.controller;
    final checked = _selectedIds.contains(track.id);
    final downloaded = _includeVideo
        ? c.isTrackVideoDownloaded(track)
        : c.isTrackDownloaded(track);
    return CheckboxListTile(
      value: checked,
      onChanged: (_) => setState(
        () => checked
            ? _selectedIds.remove(track.id)
            : _selectedIds.add(track.id),
      ),
      activeColor: p.accent,
      checkColor: p.onAccent,
      side: BorderSide(color: p.textSecondary, width: 1.5),
      contentPadding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      secondary: buildTrackArtwork(
        url: track.coverArt,
        palette: p,
        size: 44,
        radius: 13,
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
      ),
      subtitle: Text(
        downloaded
            ? 'Đã tải, ${track.artist}'
            : '${track.artist}, ${trackSourceName(track.source)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, color: p.textSecondary),
      ),
    );
  }
}

class _FormatOption extends StatelessWidget {
  const _FormatOption({
    required this.palette,
    required this.icon,
    required this.title,
    required this.note,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final IconData icon;
  final String title;
  final String note;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final shape = BorderRadius.circular(20);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: p.surfaceElevated,
        borderRadius: shape,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: selected ? p.accent : Colors.transparent,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 24, color: p.textPrimary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        note,
                        style: TextStyle(fontSize: 14, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                if (selected) Icon(Icons.check_rounded, color: p.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
