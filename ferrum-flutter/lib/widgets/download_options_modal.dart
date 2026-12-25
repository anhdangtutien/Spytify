import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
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

const _emerald = Color(0xFF10B981);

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

Future<void> _showBlurredDownloadDialog(
  BuildContext context,
  Widget child,
) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng',
    barrierColor: Colors.black.withValues(alpha: 0.65),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (_, _, _) => child,
    transitionBuilder: (_, anim, _, dialogChild) {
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
            child: dialogChild,
          ),
        ),
      );
    },
  );
}

Future<void> showDownloadOptionsModal(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) async {
  await _showBlurredDownloadDialog(
    context,
    _DownloadOptionsDialog(
      controller: controller,
      title: 'Tùy chọn tải xuống',
      subtitle: '${track.title} · ${track.artist}',
      tracks: [track],
      isAlbum: false,
    ),
  );
}

Future<void> showAlbumDownloadOptionsModal(
  BuildContext context,
  FerrumController controller, {
  required String albumTitle,
  required List<TrackItem> tracks,
}) async {
  await _showBlurredDownloadDialog(
    context,
    _DownloadOptionsDialog(
      controller: controller,
      title: 'Tùy chọn tải xuống Album',
      subtitle: albumTitle,
      tracks: tracks,
      isAlbum: true,
    ),
  );
}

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
  final TextEditingController _searchCtrl = TextEditingController();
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

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _sourceTag(TrackSource s) => switch (s) {
    TrackSource.youTube => 'YOUTUBE',
    TrackSource.soundCloud => 'SOUNDCLOUD',
    TrackSource.audius => 'AUDIUS',
    TrackSource.local => 'LOCAL',
    TrackSource.catalog => 'SPYTIFY',
  };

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
        SnackBar(
          content: Text(notice, style: const TextStyle(fontSize: 12)),
          duration: const Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final bg = p.isLight ? Colors.white : const Color(0xFF111114);
    final cardBg = p.isLight ? const Color(0xFFF6F7F9) : const Color(0xFF16161B);
    final inputFill = p.isLight
        ? const Color(0xFFF2F3F6)
        : const Color(0xFF18181E);

    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.tracks
        : widget.tracks
              .where(
                (t) =>
                    t.title.toLowerCase().contains(q) ||
                    t.artist.toLowerCase().contains(q),
              )
              .toList();

    final selectedCount = widget.tracks
        .where((t) => _selectedIds.contains(t.id))
        .length;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: widget.isAlbum ? 640 : 580,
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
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
                        Icons.download_rounded,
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
                            widget.title,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            widget.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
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
                const SizedBox(height: 16),
                Divider(height: 1, color: p.border),
                const SizedBox(height: 16),

                // Format section
                Text(
                  'Định dạng tải về máy',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _FormatCard(
                        selected: !_includeVideo,
                        activeColor: p.accent,
                        cardBg: cardBg,
                        borderColor: p.border,
                        icon: Icons.headphones_rounded,
                        title: 'Chỉ tải nhạc',
                        subtitleTag: '.m4a / .mp3',
                        subtitleTagColor: p.textMuted,
                        description:
                            'Dung lượng nhẹ, tải nhanh, nghe nền & Equalizer mượt mà.',
                        onTap: () => setState(() => _includeVideo = false),
                        textPrimary: p.textPrimary,
                        textMuted: p.textMuted,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _FormatCard(
                        selected: _includeVideo,
                        activeColor: _emerald,
                        cardBg: cardBg,
                        borderColor: p.border,
                        icon: Icons.video_library_outlined,
                        title: 'Tải kèm Video (MP4)',
                        subtitleTag: '.mp4 • LOSSLESS',
                        subtitleTagColor: _emerald,
                        description:
                            'Lưu video MP4 xem offline trong khung phát nổi kèm mác LOSSLESS.',
                        onTap: () => setState(() => _includeVideo = true),
                        textPrimary: p.textPrimary,
                        textMuted: p.textMuted,
                      ),
                    ),
                  ],
                ),

                // Conditional MP4 Resolution section
                if (_includeVideo) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Độ phân giải MP4',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Áp dụng cho mọi video YouTube',
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _mp4Resolutions.map((res) {
                      final active = _resolution == res;
                      return InkWell(
                        onTap: () => setState(() => _resolution = res),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? _emerald.withValues(alpha: 0.14)
                                : cardBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: active
                                  ? _emerald.withValues(alpha: 0.7)
                                  : p.border,
                            ),
                          ),
                          child: Text(
                            res,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: active
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: active ? _emerald : p.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],

                // Album Track Picker
                if (widget.isAlbum && widget.tracks.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Icon(
                        Icons.music_note_rounded,
                        size: 15,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Chọn bài hát cần tải xuống',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          '$selectedCount/${widget.tracks.length}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: 'Chưa tải',
                        onTap: _selectNotDownloaded,
                        bg: cardBg,
                        border: p.border,
                        textColor: p.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      _FilterPill(
                        label: 'Tất cả',
                        onTap: _selectAll,
                        bg: cardBg,
                        border: p.border,
                        textColor: p.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      _FilterPill(
                        label: 'Bỏ chọn',
                        onTap: _clearSelection,
                        bg: cardBg,
                        border: p.border,
                        textColor: p.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Tìm nhanh bài hát hoặc nghệ sĩ trong album...',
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
                        borderSide: BorderSide(
                          color: _includeVideo ? _emerald : p.accent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    height: 270,
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'Không tìm thấy bài hát phù hợp.',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: p.border),
                            itemBuilder: (context, idx) {
                              final t = filtered[idx];
                              final checked = _selectedIds.contains(t.id);
                              final hasVideo = c.isTrackVideoDownloaded(t);
                              final hasAudio = c.isTrackDownloaded(t);
                              return InkWell(
                                onTap: () => setState(() {
                                  if (checked) {
                                    _selectedIds.remove(t.id);
                                  } else {
                                    _selectedIds.add(t.id);
                                  }
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  color: hasAudio && !checked
                                      ? Colors.white.withValues(alpha: 0.025)
                                      : Colors.transparent,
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
                                      const SizedBox(width: 10),
                                      buildTrackArtwork(
                                        url: t.coverArt,
                                        palette: p,
                                        size: 36,
                                        radius: 7,
                                      ),
                                      const SizedBox(width: 10),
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
                                              '${t.artist} • ${formatTrackDuration(t.durationSecs.toInt())}',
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
                                      if (hasVideo || hasAudio) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _emerald.withValues(
                                              alpha: 0.16,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: _emerald.withValues(
                                                alpha: 0.45,
                                              ),
                                            ),
                                          ),
                                          child: Text(
                                            hasVideo ? 'ĐÃ CÓ VIDEO' : 'ĐÃ TẢI',
                                            style: const TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                              color: _emerald,
                                              letterSpacing: 0.3,
                                            ),
                                          ),
                                        ),
                                      ],
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.surfaceElevated,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Text(
                                          _sourceTag(t.source),
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.textMuted,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],

                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textSecondary,
                        side: BorderSide(color: p.borderStrong),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 11,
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
                      onPressed: (_busy || selectedCount == 0)
                          ? null
                          : _startDownload,
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 11,
                        ),
                      ),
                      icon: _busy
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: p.onAccent,
                              ),
                            )
                          : const Icon(Icons.download_rounded, size: 16),
                      label: Text(
                        _busy
                            ? 'Đang tải...'
                            : (widget.isAlbum
                                  ? 'Tải xuống ($selectedCount bài)'
                                  : 'Tải xuống'),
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

class _FormatCard extends StatelessWidget {
  const _FormatCard({
    required this.selected,
    required this.activeColor,
    required this.cardBg,
    required this.borderColor,
    required this.icon,
    required this.title,
    required this.subtitleTag,
    required this.subtitleTagColor,
    required this.description,
    required this.onTap,
    required this.textPrimary,
    required this.textMuted,
  });

  final bool selected;
  final Color activeColor;
  final Color cardBg;
  final Color borderColor;
  final IconData icon;
  final String title;
  final String subtitleTag;
  final Color subtitleTagColor;
  final String description;
  final VoidCallback onTap;
  final Color textPrimary;
  final Color textMuted;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? activeColor.withValues(alpha: 0.08) : cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? activeColor.withValues(alpha: 0.72) : borderColor,
            width: selected ? 1.3 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: selected
                        ? activeColor.withValues(alpha: 0.16)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    icon,
                    size: 18,
                    color: selected ? activeColor : textMuted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitleTag,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: subtitleTagColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 19,
                  height: 19,
                  decoration: BoxDecoration(
                    color: selected ? activeColor : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? activeColor
                          : Colors.white.withValues(alpha: 0.25),
                      width: 1.4,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 12,
                          color: Color(0xFF09090D),
                        )
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              description,
              style: TextStyle(fontSize: 11, color: textMuted, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.onTap,
    required this.bg,
    required this.border,
    required this.textColor,
  });

  final String label;
  final VoidCallback onTap;
  final Color bg;
  final Color border;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ),
    );
  }
}
