import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';

/// Số chữ đã hát trong một câu.
///
/// Dữ liệu lời chỉ có mốc giờ của từng câu, nên nhịp từng chữ là ước lượng:
/// chữ chạy đều trong câu, và không kéo dài qua đoạn nhạc dạo.
int estimateSungWords({
  required int wordCount,
  required double elapsed,
  required double lineSecs,
}) {
  if (wordCount <= 0 || elapsed <= 0) return 0;
  final span = math.min(lineSecs * 0.86, wordCount * 0.75 + 0.8);
  if (span <= 0) return wordCount;
  return (elapsed / span * wordCount).round().clamp(0, wordCount);
}

/// Lời bài hát cỡ lớn: câu đang hát ở giữa, câu trước và hai câu sau mờ hơn.
class KaraokeLyrics extends StatefulWidget {
  const KaraokeLyrics({
    super.key,
    required this.controller,
    required this.offsetSec,
    required this.lineSize,
    required this.sideSize,
  });

  final FerrumController controller;

  /// Lời chạy sớm hơn nhạc bao nhiêu giây.
  final double offsetSec;

  /// Cỡ chữ lớn nhất của câu đang hát, tự thu nhỏ khi câu quá dài.
  final double lineSize;
  final double sideSize;

  @override
  State<KaraokeLyrics> createState() => _KaraokeLyricsState();
}

class _KaraokeLyricsState extends State<KaraokeLyrics> {
  /// Câu và số chữ đang hiện. Chỉ vẽ lại khi giá trị này đổi.
  Object? _shown;
  String _requestedTrack = '';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _requestLyrics());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    _requestLyrics();
    if (_view() != _shown) setState(() {});
  }

  void _requestLyrics() {
    final c = widget.controller;
    final id = c.snapshot.trackId;
    if (!mounted || id == _requestedTrack) return;
    _requestedTrack = id;
    if (id.isNotEmpty && c.currentLyrics == null && !c.lyricsLoading) {
      unawaited(c.loadLyricsForCurrentTrack());
    }
  }

  Object _view() {
    final c = widget.controller;
    final (index, sung) = _position();
    return (c.palette, c.lyricsLoading, c.currentLyrics, index, sung);
  }

  /// Câu đang hát (-1 khi nhạc dạo đầu) và số chữ đã hát trong câu đó.
  (int, int) _position() {
    final c = widget.controller;
    final lyrics = c.currentLyrics;
    if (lyrics == null || !lyrics.synced) return (-1, 0);
    final lines = lyrics.lines;
    final now = c.snapshot.positionSec + 0.35 + widget.offsetSec;
    var index = -1;
    while (index + 1 < lines.length && lines[index + 1].timeSecs <= now) {
      index++;
    }
    if (index < 0) return (-1, 0);
    final start = lines[index].timeSecs;
    final end = index + 1 < lines.length
        ? lines[index + 1].timeSecs
        : math.max(start + 4, c.snapshot.durationSec.toDouble());
    return (
      index,
      estimateSungWords(
        wordCount: _words(lines[index].text).length,
        elapsed: now - start,
        lineSecs: end - start,
      ),
    );
  }

  static List<String> _words(String text) {
    final clean = text.trim();
    return clean.isEmpty ? const ['♪'] : clean.split(RegExp(r'\s+'));
  }

  @override
  Widget build(BuildContext context) {
    _shown = _view();
    final c = widget.controller;
    final p = c.palette;
    if (c.lyricsLoading) {
      return Center(child: CircularProgressIndicator(color: p.accent));
    }
    final lyrics = c.currentLyrics;
    if (lyrics != null && lyrics.synced && lyrics.lines.isNotEmpty) {
      return LayoutBuilder(builder: _buildSynced);
    }
    final plain = lyrics?.plainText.trim() ?? '';
    if (plain.isNotEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          plain,
          style: TextStyle(fontSize: 20, height: 1.7, color: p.textPrimary),
        ),
      );
    }
    final hasTrack = c.snapshot.hasTrack;
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              hasTrack
                  ? (c.lyricsFailed
                        ? tr('Chưa tải được lời', 'Lyrics did not load')
                        : tr('Chưa có lời đồng bộ', 'No synced lyrics yet'))
                  : tr('Chưa chọn bài hát', 'No song selected'),
              style: spyDisplayStyle(p, size: widget.sideSize * 1.3),
            ),
            const SizedBox(height: 12),
            Text(
              hasTrack
                  ? (c.lyricsFailed
                        ? tr(
                            'Không kết nối được tới kho lời LRCLIB.',
                            'Could not reach the LRCLIB lyrics library.',
                          )
                        : tr(
                            'Kho lời LRCLIB chưa có lời khớp thời gian cho bài này.',
                            'LRCLIB has no timed lyrics for this song.',
                          ))
                  : tr(
                      'Phát một bài để hiện lời ở đây.',
                      'Play a song to see its lyrics here.',
                    ),
              style: TextStyle(
                fontSize: 16,
                height: 1.5,
                color: p.textSecondary,
              ),
            ),
            if (hasTrack) ...[
              const SizedBox(height: 20),
              SpyPillButton(
                palette: p,
                label: tr('Tìm lại lời', 'Search again'),
                icon: Icons.refresh_rounded,
                onTap: c.loadLyricsForCurrentTrack,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSynced(BuildContext context, BoxConstraints box) {
    final c = widget.controller;
    final p = c.palette;
    final lines = c.currentLyrics!.lines;
    final (index, sung) = _position();
    // Đang dạo đầu thì câu đầu tiên chờ sẵn ở vị trí chính.
    final current = math.max(0, index);
    final words = _words(lines[current].text);
    final sides = [
      if (current > 0) current - 1,
      for (var i = current + 1; i <= current + 2 && i < lines.length; i++) i,
    ];
    final scaler = MediaQuery.textScalerOf(context);

    TextStyle mainStyle(double k) => spyDisplayStyle(
      p,
      size: widget.lineSize * k,
      weight: FontWeight.w800,
    ).copyWith(height: 1.04);
    TextStyle sideStyle(double k) => spyDisplayStyle(
      p,
      size: math.max(16, widget.sideSize * k),
      weight: FontWeight.w600,
    ).copyWith(color: p.textSecondary);
    double gap(double k) => widget.sideSize * 0.83 * k;

    double heightOf(String text, TextStyle style, {int? maxLines}) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: maxLines,
      )..layout(maxWidth: box.maxWidth);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    var k = 1.0;
    while (k > 0.4) {
      var total = heightOf(words.join(' '), mainStyle(k));
      for (final i in sides) {
        total +=
            gap(k) +
            heightOf(
              _words(lines[i].text).join(' '),
              sideStyle(k),
              maxLines: 2,
            );
      }
      if (total <= box.maxHeight) break;
      k -= 0.08;
    }

    Widget line(int i, Widget child) => Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => c.seekTo(lines[i].timeSecs.floor()),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: gap(k) / 2),
            child: SizedBox(width: double.infinity, child: child),
          ),
        ),
      ),
    );
    Widget side(int i, {double opacity = 1}) => line(
      i,
      Opacity(
        opacity: opacity,
        child: Text(
          _words(lines[i].text).join(' '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: sideStyle(k),
        ),
      ),
    );

    final sungText = words.take(sung).join(' ');
    final restText = words.skip(sung).join(' ');
    final still = MediaQuery.disableAnimationsOf(context);
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minHeight: 0,
        maxHeight: double.infinity,
        child: AnimatedSwitcher(
          duration: Duration(milliseconds: still ? 0 : 240),
          layoutBuilder: (child, previous) => Stack(
            alignment: Alignment.centerLeft,
            children: [...previous, ?child],
          ),
          child: Column(
            key: ValueKey((c.snapshot.trackId, current)),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (current > 0) side(current - 1),
              line(
                current,
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: sungText,
                        style: TextStyle(
                          color: p.isLiquidGlass ? p.textPrimary : p.accent,
                        ),
                      ),
                      if (sungText.isNotEmpty && restText.isNotEmpty)
                        const TextSpan(text: ' '),
                      TextSpan(
                        text: restText,
                        // Nền đổi màu theo bài nên phần chưa hát chỉ mờ đi, không dùng màu nhấn.
                        style: p.isLiquidGlass
                            ? const TextStyle(color: Color(0x8FFFFFFF))
                            : null,
                      ),
                    ],
                  ),
                  style: mainStyle(k),
                ),
              ),
              if (current + 1 < lines.length) side(current + 1),
              if (current + 2 < lines.length) side(current + 2, opacity: 0.78),
            ],
          ),
        ),
      ),
    );
  }
}
