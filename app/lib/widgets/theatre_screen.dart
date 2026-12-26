import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/song_picker.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';
import 'package:spytify_ferrum/widgets/window_controls.dart';

/// Vị trí các phần của rạp hát toàn cửa sổ.
///
/// Video luôn 16:9, lấy cỡ lớn nhất vừa giữa hàng nút trên và thanh phát. Tên bài
/// chỉ hiện dưới video khi mở danh sách, vì thanh phát đã có sẵn.
class TheatreLayout {
  TheatreLayout(this.window, {required bool listOpen})
    : listWidth = listOpen ? (window.width * 0.27).clamp(320.0, 410.0) : 0 {
    final free = Rect.fromLTRB(
      edge,
      topRow,
      window.width - edge - (listOpen ? listWidth + 20 : 0),
      window.height - _playerArea - (listOpen ? infoHeight + 12 : 0),
    );
    final height = math.max(0.0, math.min(free.height, free.width * 9 / 16));
    video = Rect.fromLTWH(
      free.left + (free.width - height * 16 / 9) / 2,
      free.top + (free.height - height) / 2,
      height * 16 / 9,
      height,
    );
  }

  static const edge = 24.0;
  static const topRow = 80.0;
  static const infoHeight = 60.0;
  static const _playerArea =
      ShellMetrics.playerHeight + ShellMetrics.margin + 12;

  final Size window;
  final double listWidth;
  late final Rect video;

  Rect get info =>
      Rect.fromLTWH(video.left, video.bottom + 12, video.width, infoHeight);
  Rect get list => Rect.fromLTRB(
    window.width - edge - listWidth,
    topRow,
    window.width - edge,
    window.height - _playerArea,
  );
}

String theatreSourceLabel(String raw) => switch (raw.toLowerCase()) {
  'youtube' => 'YouTube',
  'audius' => 'Audius',
  'soundcloud' => 'SoundCloud',
  'local' => tr('Trên máy', 'On this device'),
  'catalog' => 'Spytify',
  _ => raw,
};

/// Mọi thứ quanh video khi rạp hát chiếm trọn cửa sổ: hàng nút, tên bài, danh
/// sách và thanh phát. Video do [MiniTheatreOverlay] đặt lên trên.
class TheatreScreen extends StatelessWidget {
  const TheatreScreen({
    super.key,
    required this.controller,
    required this.layout,
    required this.listOpen,
    required this.onToggleList,
    required this.captionsEnabled,
    required this.onToggleCaptions,
    required this.onHelp,
  });

  final FerrumController controller;
  final TheatreLayout layout;
  final bool listOpen;
  final VoidCallback onToggleList;

  /// Null khi bài này không có phụ đề để bật.
  final bool? captionsEnabled;
  final VoidCallback onToggleCaptions;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: TheatreLayout.topRow,
            child: _buildTopRow(),
          ),
          if (listOpen)
            Positioned.fromRect(rect: layout.info, child: _buildInfo(context)),
          if (listOpen)
            Positioned.fromRect(
              rect: layout.list,
              child: _TheatreList(controller: c),
            ),
          Positioned(
            left: ShellMetrics.margin,
            right: ShellMetrics.margin,
            bottom: ShellMetrics.margin,
            child: PlayerBar(controller: c, onOpenLocalPrompt: () {}),
          ),
        ],
      ),
    );
  }

  Widget _glass(Widget child) => SpyGlass(
    palette: controller.palette,
    blurEnabled: !controller.profile.lowPowerEffects,
    radius: ShellMetrics.topBarHeight / 2,
    rim: 6,
    child: Material(type: MaterialType.transparency, child: child),
  );

  Widget _buildTopRow() {
    final c = controller;
    final p = c.palette;
    final frame = Win32Bridge.drawsWindowFrame;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: frame ? (_) => Win32Bridge.dragWindow() : null,
      onDoubleTap: frame ? toggleWindowMaximized : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
        child: Row(
          children: [
            SpyPillButton(
              palette: p,
              label: tr('Thu nhỏ', 'Shrink'),
              icon: Icons.close_fullscreen_rounded,
              onTap: () => c.setMiniTheatreSize(MiniTheatreSize.small),
            ),
            const Spacer(),
            _glass(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (captionsEnabled case final on?)
                    IconButton(
                      tooltip: on
                          ? tr('Tắt phụ đề (CC)', 'Turn captions off (CC)')
                          : tr('Bật phụ đề (CC)', 'Turn captions on (CC)'),
                      onPressed: onToggleCaptions,
                      color: on ? p.accent : p.textPrimary,
                      iconSize: 22,
                      icon: Icon(
                        on
                            ? Icons.closed_caption_rounded
                            : Icons.closed_caption_off_rounded,
                      ),
                    ),
                  IconButton(
                    tooltip: tr('Hướng dẫn sử dụng', 'How to use'),
                    onPressed: onHelp,
                    color: p.textPrimary,
                    iconSize: 22,
                    icon: const Icon(Icons.help_outline_rounded),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SpyPillButton(
              palette: p,
              label: tr('Danh sách', 'Queue'),
              icon: Icons.queue_music_rounded,
              primary: listOpen,
              onTap: onToggleList,
            ),
            const SizedBox(width: 10),
            if (frame)
              _glass(SpyWindowControls(controller: c))
            else
              _glass(
                IconButton(
                  tooltip: tr('Đóng', 'Close'),
                  onPressed: c.closeMiniTheatre,
                  color: p.textPrimary,
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfo(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final s = c.snapshot;
    final track = c.queue.where((t) => t.id == s.trackId).firstOrNull;
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.hasTrack
                    ? s.title
                    : tr('Chưa phát bài hát', 'Nothing playing'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: spyDisplayStyle(p, size: 28),
              ),
              if (s.hasTrack)
                Text(
                  [
                    if (s.artist.isNotEmpty) s.artist,
                    if (s.source.isNotEmpty) theatreSourceLabel(s.source),
                  ].join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: p.textSecondary),
                ),
            ],
          ),
        ),
        if (track != null) ...[
          const SizedBox(width: 16),
          SpyPillButton(
            palette: p,
            label: tr('Lưu vào album', 'Save to album'),
            icon: Icons.add_rounded,
            height: 44,
            onTap: () => showAddToAlbumDialog(context, c, track),
          ),
        ],
      ],
    );
  }
}

/// Danh sách bài đang chờ, tự cuộn tới bài đang phát.
class _TheatreList extends StatefulWidget {
  const _TheatreList({required this.controller});

  final FerrumController controller;

  @override
  State<_TheatreList> createState() => _TheatreListState();
}

class _TheatreListState extends State<_TheatreList> {
  static const _rowHeight = 60.0;

  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: math.max(
      0,
      (widget.controller.snapshot.queueIndex - 2) * _rowHeight,
    ),
  );
  late int _index = widget.controller.snapshot.queueIndex;

  @override
  void didUpdateWidget(covariant _TheatreList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = widget.controller.snapshot.queueIndex;
    if (index == _index) return;
    _index = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        ((index - 2) * _rowHeight).clamp(0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final queue = c.queue;
    final minutes =
        queue.fold(0, (sum, t) => sum + t.durationSecs.toInt()) ~/ 60;
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Hàng chờ', 'Queue'),
                    style: spyDisplayStyle(p, size: 26),
                  ),
                  Text(
                    tr(
                      '${queue.length} bài, $minutes phút',
                      '${queue.length} ${queue.length == 1 ? 'song' : 'songs'}, $minutes min',
                    ),
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                itemExtent: _rowHeight,
                itemCount: queue.length,
                itemBuilder: (_, index) => _row(p, index, queue[index]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(SpyPalette p, int index, TrackItem track) {
    final c = widget.controller;
    final current = index == c.snapshot.queueIndex;
    final liked = c.favoriteIds.contains(track.id);
    return InkWell(
      onTap: () => current ? c.togglePause() : c.playQueueIndex(index),
      borderRadius: BorderRadius.circular(18),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Center(
              child: current
                  ? Icon(Icons.graphic_eq_rounded, size: 20, color: p.accent)
                  : Text(
                      '${index + 1}',
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
            ),
          ),
          buildTrackArtwork(
            url: track.coverArt,
            palette: p,
            size: 44,
            radius: 13,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SongTitleAndNote(
              palette: p,
              title: track.title,
              note: track.artist,
              highlighted: current,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatTrackTime(track.durationSecs.toInt()),
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
          IconButton(
            tooltip: liked
                ? tr('Bỏ yêu thích', 'Unlike')
                : tr('Yêu thích', 'Like'),
            onPressed: () => c.toggleFavorite(track),
            iconSize: 20,
            color: liked ? p.accent : p.textPrimary,
            icon: Icon(
              liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            ),
          ),
        ],
      ),
    );
  }
}

/// Hướng dẫn dùng rạp hát, kèm trạng thái video để dễ báo lỗi.
void showTheatreHelp(BuildContext context, SpyPalette p, String videoStatus) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.help_outline_rounded, size: 18, color: p.accent),
          const SizedBox(width: 8),
          Text(
            tr('Hướng dẫn dùng rạp hát', 'How to use the video window'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _helpRow(
              p,
              tr('Kéo hàng tên bài', 'Drag the title row'),
              tr(
                'Di chuyển tự do và tự hít 4 góc màn hình',
                'Move it freely or snap it to a corner',
              ),
            ),
            _helpRow(
              p,
              tr('Nút phóng to', 'Expand button'),
              tr(
                'Chiếm trọn cửa sổ; menu Tùy chọn có thêm cỡ vừa',
                'Fills the window; the options menu has a medium size',
              ),
            ),
            _helpRow(
              p,
              tr(
                'Đúp chuột nửa trái / phím ←',
                'Double-click the left half / ← key',
              ),
              tr('Lùi nhanh 5 giây', 'Back 5 seconds'),
            ),
            _helpRow(
              p,
              tr(
                'Đúp chuột nửa phải / phím →',
                'Double-click the right half / → key',
              ),
              tr('Tua tới nhanh 5 giây', 'Forward 5 seconds'),
            ),
            _helpRow(
              p,
              tr('Phím Space', 'Space key'),
              tr('Phát / Tạm dừng bài hát', 'Play / pause'),
            ),
            _helpRow(
              p,
              tr('Phím Esc', 'Esc key'),
              tr('Đóng rạp hát', 'Close the video window'),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              child: Text(
                tr('Trạng thái: $videoStatus', 'Status: $videoStatus'),
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          style: FilledButton.styleFrom(
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
          ),
          child: Text(tr('Đã hiểu', 'Got it')),
        ),
      ],
    ),
  );
}

Widget _helpRow(SpyPalette p, String keyLabel, String desc) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 175,
          child: Text(
            keyLabel,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            desc,
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ),
      ],
    ),
  );
}
