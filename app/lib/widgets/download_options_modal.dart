import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/services/download_queue.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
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
      batchKey: 'track:${song.id}',
      name: song.title,
      tracks: [song],
      isAlbum: false,
    ),
  );
}

Future<void> showAlbumDownloadOptionsModal(
  BuildContext context,
  FerrumController controller, {
  required String albumId,
  required String albumTitle,
  required List<TrackItem> tracks,
}) => showDialog<void>(
  context: context,
  builder: (_) => _DownloadOptionsDialog(
    controller: controller,
    title: tr('Tải album xuống', 'Download album'),
    subtitle: albumTitle,
    batchKey: albumBatchKey(albumId),
    name: albumTitle,
    tracks: tracks,
    isAlbum: true,
  ),
);

String albumBatchKey(String albumId) => 'album:$albumId';

/// Mở lại cửa sổ của một lượt tải đang chạy hoặc vừa xong mà còn bài lỗi.
Future<void> showDownloadBatchModal(
  BuildContext context,
  FerrumController controller,
  DownloadBatch batch,
) => showDialog<void>(
  context: context,
  builder: (_) => _DownloadOptionsDialog(
    controller: controller,
    title: batch.isAlbum
        ? tr('Tải album xuống', 'Download album')
        : tr('Tải xuống', 'Download'),
    subtitle: batch.title,
    batchKey: batch.key,
    name: batch.title,
    tracks: batch.tracks,
    isAlbum: batch.isAlbum,
  ),
);

/// Vòng tiến độ của một lượt tải, xoay đều khi chưa xong bài nào.
class DownloadRing extends StatelessWidget {
  const DownloadRing({super.key, required this.palette, required this.batch});

  final SpyPalette palette;
  final DownloadBatch batch;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator(
      value: batch.done == 0 ? null : batch.done / batch.targets.length,
      strokeWidth: 2.5,
      color: palette.accent,
      backgroundColor: palette.textPrimary.withValues(alpha: 0.2),
    ),
  );
}

/// Thanh nhỏ báo đang tải trên điện thoại, chạm vào để mở lại cửa sổ tải.
class DownloadPill extends StatelessWidget {
  const DownloadPill({
    super.key,
    required this.controller,
    required this.batch,
    required this.height,
  });

  final FerrumController controller;
  final DownloadBatch batch;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    return SizedBox(
      height: height,
      child: SpyGlass(
        palette: p,
        blurEnabled: !controller.profile.lowPowerEffects,
        radius: height / 2,
        rim: 6,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => showDownloadBatchModal(context, controller, batch),
            borderRadius: BorderRadius.circular(height / 2),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  if (batch.finished)
                    Icon(
                      Icons.error_outline_rounded,
                      size: 20,
                      color: p.textPrimary,
                    )
                  else
                    DownloadRing(palette: p, batch: batch),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      batch.finished
                          ? tr(
                              'Tải chưa đủ: ${batch.title}',
                              'Download incomplete: ${batch.title}',
                            )
                          : tr(
                              'Đang tải ${batch.title}',
                              'Downloading ${batch.title}',
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    batch.finished
                        ? tr('Xem', 'View')
                        : '${batch.done}/${batch.targets.length}',
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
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

class _DownloadOptionsDialog extends StatefulWidget {
  const _DownloadOptionsDialog({
    required this.controller,
    required this.title,
    required this.subtitle,
    required this.batchKey,
    required this.name,
    required this.tracks,
    required this.isAlbum,
  });

  final FerrumController controller;
  final String title;
  final String subtitle;
  final String batchKey;
  final String name;
  final List<TrackItem> tracks;
  final bool isAlbum;

  @override
  State<_DownloadOptionsDialog> createState() => _DownloadOptionsDialogState();
}

class _DownloadOptionsDialogState extends State<_DownloadOptionsDialog> {
  bool _includeVideo = false;
  bool _withInstrumental = false;
  bool _skipDuplicates = true;

  /// Lý do chưa tải được bản không lời, hiện ngay trong hộp thoại.
  String? _problem;
  String _resolution = '1080p';
  String _query = '';

  /// Lượt tải đang chạy. Đóng cửa sổ thì lượt này vẫn tải tiếp.
  DownloadBatch? _batch;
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
    final batch = c.downloads.find(widget.batchKey);
    if (batch != null && batch.finished) {
      _problem = _problemOf(batch);
      // Bỏ sau khung hình này vì các phần khác đang nghe danh sách tải.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => c.downloads.remove(batch),
      );
    } else {
      _batch = batch;
    }
    c.downloads.addListener(_onDownloads);
  }

  @override
  void dispose() {
    widget.controller.downloads.removeListener(_onDownloads);
    super.dispose();
  }

  void _onDownloads() {
    final batch = _batch;
    if (batch == null) return;
    if (!batch.finished) return setState(() {});
    // Đang đóng dở thì để lượt lỗi lại cho lần mở sau.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _batch = null;
    if (!batch.hasProblem) return Navigator.of(context).pop();
    setState(() => _problem = _problemOf(batch));
    widget.controller.downloads.remove(batch);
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

  static String _problemOf(DownloadBatch batch) {
    final missing = batch.withoutInstrumental;
    final single = batch.targets.length == 1;
    return [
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
      if (batch.failedInstrumentals > 0)
        single
            ? tr(
                'Chưa tải được bản không lời. Kiểm tra mạng rồi thử lại.',
                "Couldn't download the instrumental. Check your connection "
                    'and try again.',
              )
            : tr(
                '${batch.failedInstrumentals} bản không lời chưa tải được. Kiểm tra mạng rồi thử lại.',
                "Couldn't download ${batch.failedInstrumentals} instrumentals. Check your "
                    'connection and try again.',
              ),
      if (batch.failedOriginals > 0)
        single
            ? tr(
                'Chưa tải được bài này. Kiểm tra mạng rồi thử lại.',
                "Couldn't download this song. Check your connection and try "
                    'again.',
              )
            : tr(
                '${batch.failedOriginals} bài chưa tải được. Kiểm tra mạng rồi '
                    'thử lại.',
                "Couldn't download ${batch.failedOriginals} songs. Check your "
                    'connection and try again.',
              ),
    ].join('\n');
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
    if (_batch != null || _selectedIds.isEmpty) return;
    final c = widget.controller;
    // Lấy sẵn vì cửa sổ có thể đã đóng khi tải xong.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final batch = DownloadBatch(
      key: widget.batchKey,
      title: widget.name,
      isAlbum: widget.isAlbum,
      tracks: widget.tracks,
      targets: [
        for (final track in widget.tracks)
          if (_selectedIds.contains(track.id)) track,
      ],
      videoHeight: _includeVideo ? _resolutionToHeight(_resolution) : null,
      withInstrumental: _withInstrumental,
      skipDuplicates: _skipDuplicates,
    );
    final format = _includeVideo ? 'MP4 $_resolution' : 'Audio';
    setState(() {
      _batch = batch;
      _problem = null;
    });
    await c.downloads.add(batch);
    // Còn bài lỗi thì cửa sổ này hoặc thanh báo tải sẽ nói rõ.
    if (batch.hasProblem && mounted) return;
    final single = batch.targets.length == 1;
    final notice = batch.hasProblem
        ? tr(
            'Tải chưa đủ: ${batch.title}. Mở lại mục tải để xem.',
            'Download incomplete: ${batch.title}. Open it again for details.',
          )
        : batch.withInstrumental
        ? tr(
            'Đã tải xong kèm bản không lời, karaoke sẽ tự dùng.',
            'Downloaded with the instrumental. Karaoke will use it.',
          )
        : single
        ? c.statusNotice ??
              tr(
                'Đã tải "${batch.targets.first.title}" ($format)',
                'Downloaded "${batch.targets.first.title}" ($format)',
              )
        : tr(
            'Đã hoàn tất tải ${batch.targets.length} bài hát ($format).',
            'Downloaded ${batch.targets.length} songs ($format).',
          );
    if (messenger == null || !messenger.mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(notice), duration: const Duration(seconds: 3)),
    );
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

    if (_batch case final batch?) return _progress(p, batch);
    return SpyDialog(
      palette: p,
      title: widget.title,
      subtitle: widget.subtitle,
      width: 540,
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
            onChanged: (value) => setState(() {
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
          CheckboxListTile(
            value: _skipDuplicates,
            onChanged: (value) => setState(() {
              _skipDuplicates = value ?? true;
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
              tr(
                'Chặn tải trùng bài đã có trên máy',
                'Skip songs already on this device',
              ),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            subtitle: Text(
              tr(
                'Không tải lại hoặc tạo file (2) nếu bài hát đã nằm trong thư mục.',
                'Avoids re-downloading or creating (2) duplicates in your folder.',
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
          label:
              (_batch != null ||
                  widget.controller.isAnyTrackDownloading(widget.tracks))
              ? tr('Ẩn xuống nền', 'Run in background')
              : tr('Hủy', 'Cancel'),
          height: 44,
          onTap: () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: picking
              ? tr(
                  'Tải ${_selectedIds.length} bài',
                  'Download ${_selectedIds.length} songs',
                )
              : tr('Tải xuống ngay', 'Download now'),
          primary: true,
          height: 44,
          onTap: _selectedIds.isEmpty ? null : _startDownload,
        ),
      ],
    );
  }

  Widget _progress(SpyPalette p, DownloadBatch batch) {
    final total = batch.targets.length;
    final current = batch.current;
    return SpyDialog(
      palette: p,
      title: widget.title,
      subtitle: widget.subtitle,
      width: 540,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            current == null
                ? tr('Đang chờ lượt tải trước', 'Waiting for another download')
                : total == 1
                ? tr('Đang tải', 'Downloading')
                : tr(
                    'Đang tải bài ${batch.done + 1} trên $total',
                    'Downloading song ${batch.done + 1} of $total',
                  ),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          if (current != null) ...[
            const SizedBox(height: 4),
            Text(
              '${current.title} · ${current.artist}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: p.textSecondary),
            ),
          ],
          const SizedBox(height: 14),
          LinearProgressIndicator(
            value: batch.done == 0 ? null : batch.done / total,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            color: p.accent,
            backgroundColor: p.surfaceElevated,
          ),
          const SizedBox(height: 14),
          Text(
            tr(
              'Đóng cửa sổ này thì nhạc vẫn tải tiếp.',
              'You can close this window. The download keeps going.',
            ),
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Ẩn và tải tiếp', 'Hide and keep downloading'),
          primary: true,
          height: 44,
          onTap: () => Navigator.of(context).pop(),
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
