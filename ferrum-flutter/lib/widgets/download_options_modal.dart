import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

Future<void> showDownloadOptionsModal(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) => _DownloadOptionsDialog(
      controller: controller,
      track: track,
    ),
  );
}

class _QualityOption {
  const _QualityOption({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.badge,
  });

  final String id;
  final String title;
  final String subtitle;
  final String badge;
}

const _qualityOptions = <_QualityOption>[
  _QualityOption(
    id: 'flac',
    title: 'FLAC Lossless (24-bit)',
    subtitle: 'Âm thanh nguyên bản không nén • ~35 MB',
    badge: 'HI-RES',
  ),
  _QualityOption(
    id: 'mp3_320',
    title: 'MP3 320 kbps (Chất lượng cao)',
    subtitle: 'Tương thích mọi thiết bị • ~9 MB',
    badge: '320K',
  ),
  _QualityOption(
    id: 'm4a_256',
    title: 'M4A AAC 256 kbps',
    subtitle: 'Nhẹ, tiết kiệm dung lượng • ~6 MB',
    badge: 'AAC',
  ),
  _QualityOption(
    id: 'wav',
    title: 'WAV Studio',
    subtitle: 'Không nén PCM cho hậu kỳ • ~52 MB',
    badge: 'PCM',
  ),
  _QualityOption(
    id: 'mp4_1080',
    title: 'MP4 Video 1080p Full HD',
    subtitle: 'Video MV từ YouTube (H.264 MP4)',
    badge: '1080P',
  ),
  _QualityOption(
    id: 'mp4_720',
    title: 'MP4 Video 720p HD',
    subtitle: 'Cân bằng dung lượng & độ nét MP4',
    badge: '720P',
  ),
  _QualityOption(
    id: 'mp4_480',
    title: 'MP4 Video 480p',
    subtitle: 'Nhẹ, tải nhanh về máy tính',
    badge: '480P',
  ),
];

class _DownloadOptionsDialog extends StatefulWidget {
  const _DownloadOptionsDialog({
    required this.controller,
    required this.track,
  });

  final FerrumController controller;
  final TrackItem track;

  @override
  State<_DownloadOptionsDialog> createState() => _DownloadOptionsDialogState();
}

class _DownloadOptionsDialogState extends State<_DownloadOptionsDialog> {
  String _selectedId = 'flac';
  bool _busy = false;

  Future<void> _startDownload() async {
    if (_busy) return;
    setState(() => _busy = true);
    final selected = _qualityOptions.firstWhere(
      (o) => o.id == _selectedId,
      orElse: () => _qualityOptions.first,
    );
    if (_selectedId.startsWith('mp4_')) {
      final height = int.tryParse(_selectedId.substring(4)) ?? 720;
      await widget.controller.downloadTrackMp4(
        widget.track,
        maxHeight: height,
      );
    } else {
      await widget.controller.downloadTrackOffline(widget.track);
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final notice = widget.controller.statusNotice;
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          notice ?? 'Đang tải "${widget.track.title}" (${selected.title})',
          style: const TextStyle(fontSize: 12),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final dest = c.localFolderPath.isEmpty
        ? 'Downloads/Spytify'
        : c.localFolderPath;

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.download_rounded,
                      size: 16,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Chọn định dạng tải xuống',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    buildTrackArtwork(
                      url: widget.track.coverArt,
                      palette: p,
                      size: 44,
                      radius: 8,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.track.artist,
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
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'CHẤT LƯỢNG ÂM THANH & VIDEO MP4',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              ..._qualityOptions.map((opt) {
                final selected = _selectedId == opt.id;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () => setState(() => _selectedId = opt.id),
                    borderRadius: BorderRadius.circular(11),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? p.accent.withValues(alpha: 0.12)
                            : p.surfaceElevated.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: selected ? p.accent : p.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 17,
                            color: selected ? p.accent : p.textMuted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  opt.title,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  opt.subtitle,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? p.accent.withValues(alpha: 0.2)
                                  : p.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: selected
                                    ? p.accent.withValues(alpha: 0.45)
                                    : p.border,
                              ),
                            ),
                            child: Text(
                              opt.badge,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: selected ? p.accent : p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Icon(Icons.folder_outlined, size: 15, color: p.textMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Thư mục lưu: $dest',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textSecondary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Hủy'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : _startDownload,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    icon: const Icon(Icons.download_rounded, size: 15),
                    label: Text(_busy ? 'Đang tải...' : 'Tải xuống'),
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
