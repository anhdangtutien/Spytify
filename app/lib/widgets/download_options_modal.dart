import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/services/offline_instrumentals.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

const _mp4Resolutions = <String>[
  'Auto',
  '2160p',
  '1440p',
  '1080p',
  '720p',
  '480p',
  '360p',
];

String _resolutionLabel(String r) => r == 'Auto' ? tr('Tự động', 'Auto') : r;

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
) {
  final song = controller.originalOf(track);
  return showDialog<void>(
    context: context,
    builder: (_) => _DownloadOptionsDialog(
      controller: controller,
      title: tr('Tải xuống', 'Download'),
      subtitle: '${song.title} · ${song.artist}',
      tracks: [song],
      isAlbum: false,
    ),
  );
}

Future<void> showAlbumDownloadOptionsModal(
  BuildContext context,
  FerrumController controller, {
  required String albumTitle,
  required List<TrackItem> tracks,
}) => showDialog<void>(
  context: context,
  builder: (_) => _DownloadOptionsDialog(
    controller: controller,
    title: tr('Tải album xuống', 'Download album'),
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
  bool _withInstrumental = false;

  /// Lý do chưa tải được bản không lời, hiện ngay trong hộp thoại.
  String? _problem;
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

  bool _isOriginalDownloaded(TrackItem track) => _includeVideo
      ? widget.controller.isTrackVideoDownloaded(track)
      : widget.controller.isTrackDownloaded(track);

  bool _isDownloaded(TrackItem track) =>
      _isOriginalDownloaded(track) &&
      (!_withInstrumental ||
          widget.controller.savedInstrumental(track) != null);

  void _pickFormat({required bool video}) => setState(() {
    _includeVideo = video;
    _problem = null;
  });

  Future<void> _downloadOriginal(TrackItem track) => _includeVideo
      ? widget.controller.downloadTrackMp4(
          track,
          maxHeight: _resolutionToHeight(_resolution),
        )
      : widget.controller.downloadTrackOffline(track);

  /// Tải bài gốc (bỏ qua nếu đã có) kèm bản không lời. Có bài không tìm thấy
  /// thì giữ hộp thoại mở để báo rõ.
  Future<void> _downloadWithInstrumentals(
    List<TrackItem> targets,
    ScaffoldMessengerState? messenger,
  ) async {
    final c = widget.controller;
    final missing = <TrackItem>[];
    var failed = 0;
    var originalFailed = 0;
    for (final track in targets) {
      if (!_isOriginalDownloaded(track)) {
        await _downloadOriginal(track);
        if (!_isOriginalDownloaded(track)) originalFailed++;
      }
      switch (await c.downloadInstrumental(track)) {
        case InstrumentalDownload.notFound:
          missing.add(track);
        case InstrumentalDownload.failed:
          failed++;
        case InstrumentalDownload.saved || InstrumentalDownload.alreadySaved:
      }
    }
    if (missing.isEmpty && failed == 0 && originalFailed == 0) {
      if (mounted) {
        Navigator.of(context).pop();
      }
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Đã tải xong kèm bản không lời, karaoke sẽ tự dùng.',
              'Downloaded with the instrumental. Karaoke will use it.',
            ),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    if (!mounted) return;
    final single = targets.length == 1;
    setState(() {
      _problem = [
        if (missing.isNotEmpty)
          single
              ? tr(
                  'Không tìm thấy bản không lời khớp với bài này. Karaoke vẫn '
                      'tách giọng được trên bản gốc.',
                  'No matching instrumental found for this song. Karaoke can '
                      'still remove vocals from the original.',
                )
              : tr(
                  '${missing.length} bài không có bản không lời: '
                      '${missing.map((t) => t.title).join(', ')}.',
                  'No instrumental found for ${missing.length} songs: '
                      '${missing.map((t) => t.title).join(', ')}.',
                ),
        if (failed > 0)
          single
              ? tr(
                  'Chưa tải được bản không lời. Kiểm tra mạng rồi thử lại.',
                  "Couldn't download the instrumental. Check your connection "
                      'and try again.',
                )
              : tr(
                  '$failed bản không lời chưa tải được. Kiểm tra mạng rồi thử lại.',
                  "Couldn't download $failed instrumentals. Check your "
                      'connection and try again.',
                ),
        if (originalFailed > 0)
          single
              ? tr('Chưa tải được bản gốc.', "Couldn't download the original.")
              : tr(
                  '$originalFailed bản gốc chưa tải được.',
                  "Couldn't download $originalFailed originals.",
                ),
      ].join('\n');
    });
  }

  void _selectNotDownloaded() {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(
          widget.tracks.where((t) => !_isDownloaded(t)).map((t) => t.id),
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
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy = true;
      _problem = null;
    });
    final c = widget.controller;
    final targets = widget.tracks
        .where((t) => _selectedIds.contains(t.id))
        .toList();
    c.startBatchDownloadQueue(targets);

    try {
      if (_withInstrumental) {
        await _downloadWithInstrumentals(targets, messenger);
        return;
      }
      for (final track in targets) {
        await _downloadOriginal(track);
        c.finishBatchDownloadItem(track);
      }
      final notice = targets.length == 1
          ? (c.statusNotice ??
                tr(
                  'Đã tải "${targets.first.title}" (${_includeVideo ? 'MP4 $_resolution' : 'Audio'})',
                  'Downloaded "${targets.first.title}" (${_includeVideo ? 'MP4 $_resolution' : 'Audio'})',
                ))
          : tr(
              'Đã hoàn tất tải ${targets.length} bài hát (${_includeVideo ? 'MP4 $_resolution' : 'Audio'}).',
              'Downloaded ${targets.length} songs (${_includeVideo ? 'MP4 $_resolution' : 'Audio'}).',
            );
      if (mounted) {
        Navigator.of(context).pop();
      }
      messenger?.showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 2)),
      );
    } finally {
      c.clearBatchDownloadQueue(targets);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildDialog(context),
    );
  }

  Widget _buildDialog(BuildContext context) {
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
      dismissible: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FormatOption(
            palette: p,
            icon: Icons.headphones_rounded,
            title: tr('Chỉ tải nhạc', 'Music only'),
            note: tr(
              'File .m4a hoặc .mp3, nhẹ và tải nhanh.',
              '.m4a or .mp3 file, small and quick.',
            ),
            selected: !_includeVideo,
            onTap: () => _pickFormat(video: false),
          ),
          const SizedBox(height: 10),
          _FormatOption(
            palette: p,
            icon: Icons.movie_outlined,
            title: tr('Tải kèm video', 'With video'),
            note: tr(
              'File .mp4, xem được khi không có mạng.',
              '.mp4 file, plays without internet.',
            ),
            selected: _includeVideo,
            onTap: () => _pickFormat(video: true),
          ),
          if (_includeVideo) ...[
            const SizedBox(height: 18),
            SpyFieldLabel(
              palette: p,
              label: tr('Độ nét video YouTube', 'YouTube video quality'),
            ),
            Wrap(
              children: [
                for (final resolution in _mp4Resolutions)
                  SpyChoicePill(
                    palette: p,
                    label: _resolutionLabel(resolution),
                    selected: _resolution == resolution,
                    onTap: () => setState(() => _resolution = resolution),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          CheckboxListTile(
            value: _withInstrumental,
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    _withInstrumental = value ?? false;
                    _problem = null;
                  }),
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: p.accent,
            checkColor: p.onAccent,
            side: BorderSide(color: p.textSecondary, width: 1.5),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              tr('Tải thêm bản không lời', 'Also download the instrumental'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            subtitle: Text(
              tr(
                'Để hát karaoke, dùng được khi không có mạng.',
                'For karaoke, works without internet.',
              ),
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
          ),
          if (picking) ...[
            const SizedBox(height: 18),
            SpyFieldLabel(
              palette: p,
              label: tr(
                'Đã chọn ${_selectedIds.length} trên ${widget.tracks.length} bài',
                '${_selectedIds.length} of ${widget.tracks.length} songs selected',
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, action) in [
                  (tr('Chưa tải', 'Not downloaded'), _selectNotDownloaded),
                  (tr('Tất cả', 'All'), _selectAll),
                  (tr('Bỏ chọn', 'Clear selection'), _clearSelection),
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
                hint: tr('Tìm trong album', 'Search in album'),
                prefix: Icon(Icons.search_rounded, color: p.textSecondary),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 260,
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        tr('Không có bài nào khớp.', 'No matching songs.'),
                        style: TextStyle(fontSize: 15, color: p.textSecondary),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, index) => _trackRow(p, visible[index]),
                    ),
            ),
          ],
          if (_problem case final problem?) ...[
            const SizedBox(height: 14),
            Text(
              problem,
              style: TextStyle(fontSize: 15, height: 1.4, color: p.textPrimary),
            ),
          ],
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: (_busy || widget.controller.isAnyTrackDownloading(widget.tracks))
              ? tr('Ẩn xuống nền', 'Run in background')
              : tr('Hủy', 'Cancel'),
          height: 44,
          onTap: () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: (_busy || widget.controller.isAnyTrackDownloading(widget.tracks))
              ? tr('Đang tải', 'Downloading')
              : picking
              ? tr(
                  'Tải ${_selectedIds.length} bài',
                  'Download ${_selectedIds.length} songs',
                )
              : tr('Tải xuống ngay', 'Download now'),
          primary: true,
          busy: _busy || widget.controller.isAnyTrackDownloading(widget.tracks),
          height: 44,
          onTap: (_selectedIds.isEmpty ||
                  _busy ||
                  widget.controller.isAnyTrackDownloading(widget.tracks))
              ? null
              : _startDownload,
        ),
      ],
    );
  }

  Widget _trackRow(SpyPalette p, TrackItem track) {
    final checked = _selectedIds.contains(track.id);
    final downloading = widget.controller.isTrackDownloading(track);
    final downloaded = _isDownloaded(track);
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
      secondary: Stack(
        alignment: Alignment.center,
        children: [
          buildTrackArtwork(
            url: track.coverArt,
            palette: p,
            size: 44,
            radius: 13,
          ),
          if (downloading)
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(13),
              ),
              alignment: Alignment.center,
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: p.accent,
                ),
              ),
            ),
        ],
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: downloading ? p.accent : p.textPrimary,
        ),
      ),
      subtitle: Text(
        downloading
            ? tr('Đang tải xuống...', 'Downloading...')
            : downloaded
            ? tr('Đã tải, ${track.artist}', 'Downloaded, ${track.artist}')
            : '${track.artist}, ${trackSourceName(track.source)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          color: downloading ? p.accent : p.textSecondary,
        ),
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
