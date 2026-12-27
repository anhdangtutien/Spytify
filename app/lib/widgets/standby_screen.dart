import 'dart:async';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/cover_pixels.dart';
import 'package:spytify_ferrum/widgets/liquid_backdrop.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart' show SpySeekBar;
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Màn hình chờ toàn màn hình: dùng đúng nền sóng hiện tại của app và khung
/// trình phát ghim (`CoverCornerPixels`) ở phía dưới.
class SpyStandbyScreen extends StatefulWidget {
  const SpyStandbyScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpyStandbyScreen> createState() => _SpyStandbyScreenState();
}

class _SpyStandbyScreenState extends State<SpyStandbyScreen> {
  late DateTime _now;
  Timer? _clockTimer;
  String _lyricsTrackId = '';

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _ensureLyrics();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  void _ensureLyrics() {
    final c = widget.controller;
    final id = c.snapshot.trackId;
    if (id.isNotEmpty && id != _lyricsTrackId) {
      _lyricsTrackId = id;
      if (c.currentLyrics == null && !c.lyricsLoading) {
        unawaited(c.loadLyricsForCurrentTrack());
      }
    }
  }

  String _formatDate(DateTime d) {
    const viDays = [
      'Thứ Hai',
      'Thứ Ba',
      'Thứ Tư',
      'Thứ Năm',
      'Thứ Sáu',
      'Thứ Bảy',
      'Chủ Nhật',
    ];
    const enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const enMonths = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final wd = (d.weekday - 1).clamp(0, 6);
    return tr(
      '${viDays[wd]}, ${d.day} tháng ${d.month}',
      '${enDays[wd]}, ${enMonths[(d.month - 1).clamp(0, 11)]} ${d.day}',
    );
  }

  (String?, String?) _activeLyricPair(FerrumController c) {
    final lyrics = c.currentLyrics;
    if (lyrics == null || !lyrics.synced || lyrics.lines.isEmpty) {
      return (null, null);
    }
    final lines = lyrics.lines;
    final now = c.snapshot.positionSec + 0.35;
    var index = -1;
    while (index + 1 < lines.length && lines[index + 1].timeSecs <= now) {
      index++;
    }
    if (index < 0) return (null, lines.first.text.trim());
    final prev = index > 0 ? lines[index - 1].text.trim() : null;
    final curr = lines[index].text.trim();
    return (prev, curr);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        _ensureLyrics();
        final c = widget.controller;
        final p = c.palette;
        final snap = c.snapshot;
        final playing = snap.hasTrack;
        final duration = snap.durationSec.toDouble();
        final hh = _now.hour.toString().padLeft(2, '0');
        final mm = _now.minute.toString().padLeft(2, '0');
        final (prevLine, currLine) = _activeLyricPair(c);
        final cardBg = p.isLight
            ? p.dialogSurface.withValues(alpha: 0.94)
            : const Color(0xFF08090E);
        final isFav = playing && c.favoriteIds.contains(snap.trackId);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -320) {
              c.closeStandby();
            }
          },
          onDoubleTap: c.closeStandby,
          child: Material(
            color: p.canvas,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Nền sóng giống y hệt sóng đang chọn trong app.
                LiquidBackdrop(controller: c),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                    child: Column(
                      children: [
                        // Đồng hồ & ngày
                        const SizedBox(height: 18),
                        Text(
                          _formatDate(_now),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$hh:$mm',
                          style: spyDisplayStyle(p, size: 84).copyWith(
                            height: 0.96,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: p.textPrimary.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: p.accent,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                playing
                                    ? tr(
                                        'SPYTIFY STANDBY · ĐANG PHÁT',
                                        'SPYTIFY STANDBY · PLAYING',
                                      )
                                    : 'SPYTIFY STANDBY',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Khoảng giữa: hiển thị câu lời đang hát nếu có
                        Expanded(
                          child: Center(
                            child: currLine == null || currLine.isEmpty
                                ? const SizedBox.shrink()
                                : ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 420,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (prevLine != null &&
                                              prevLine.isNotEmpty) ...[
                                            Text(
                                              prevLine,
                                              textAlign: TextAlign.center,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                color: p.textMuted,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                          ],
                                          Text(
                                            currLine,
                                            textAlign: TextAlign.center,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                              height: 1.4,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                          ),
                        ),

                        // Khung Pinned Player (y hệt SpyMiniPlayer + CoverCornerPixels)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 430),
                          child: Container(
                            height: 128,
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: p.borderStrong),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  blurRadius: 28,
                                  offset: const Offset(0, 14),
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                CoverCornerPixels(
                                  url: playing ? snap.coverArt : null,
                                  assetPath: playing
                                      ? refArtFor(snap.title)
                                      : null,
                                  fallback: p.accent,
                                  isLight: p.isLight,
                                ),
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: AspectRatio(
                                        aspectRatio: 1,
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: ColoredBox(
                                            color: p.surfaceElevated,
                                            child: playing
                                                ? SpyCoverImage(
                                                    url: snap.coverArt,
                                                    assetPath: refArtFor(
                                                      snap.title,
                                                    ),
                                                    fit: BoxFit.cover,
                                                    fallback: _logo(p),
                                                  )
                                                : _logo(p),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          4,
                                          8,
                                          8,
                                          6,
                                        ),
                                        child: Column(
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        playing
                                                            ? snap.title
                                                            : 'Spytify',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: p.textPrimary,
                                                        ),
                                                      ),
                                                      Text(
                                                        playing
                                                            ? snap.artist
                                                            : tr(
                                                                'Chưa phát bài hát',
                                                                'Nothing playing',
                                                              ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          color:
                                                              p.textSecondary,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                _cornerAction(
                                                  p,
                                                  icon: Icons.close_rounded,
                                                  tooltip: tr(
                                                    'Thoát màn hình chờ',
                                                    'Exit standby',
                                                  ),
                                                  onTap: c.closeStandby,
                                                ),
                                              ],
                                            ),
                                            const Spacer(),
                                            Row(
                                              children: [
                                                IconButton(
                                                  onPressed: playing
                                                      ? c.prevTrack
                                                      : null,
                                                  iconSize: 22,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                        minWidth: 34,
                                                        minHeight: 34,
                                                      ),
                                                  color: p.textPrimary,
                                                  icon: const Icon(
                                                    Icons.skip_previous_rounded,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                Material(
                                                  color: p.textPrimary,
                                                  shape: const CircleBorder(),
                                                  child: InkWell(
                                                    customBorder:
                                                        const CircleBorder(),
                                                    onTap: playing
                                                        ? c.togglePause
                                                        : null,
                                                    child: SizedBox(
                                                      width: 38,
                                                      height: 38,
                                                      child: Icon(
                                                        snap.isPlaying
                                                            ? Icons
                                                                  .pause_rounded
                                                            : Icons
                                                                  .play_arrow_rounded,
                                                        size: 22,
                                                        color: p.canvas,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                IconButton(
                                                  onPressed: playing
                                                      ? c.nextTrack
                                                      : null,
                                                  iconSize: 22,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                        minWidth: 34,
                                                        minHeight: 34,
                                                      ),
                                                  color: p.textPrimary,
                                                  icon: const Icon(
                                                    Icons.skip_next_rounded,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                IconButton(
                                                  onPressed: playing
                                                      ? c.toggleCurrentTrackFavorite
                                                      : null,
                                                  iconSize: 19,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                        minWidth: 34,
                                                        minHeight: 34,
                                                      ),
                                                  color: isFav
                                                      ? p.accent
                                                      : p.textSecondary,
                                                  icon: Icon(
                                                    isFav
                                                        ? Icons.favorite_rounded
                                                        : Icons
                                                              .favorite_border_rounded,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                right: 6,
                                              ),
                                              child: SpySeekBar(
                                                palette: p,
                                                progress: duration > 0
                                                    ? (snap.positionSec /
                                                              duration)
                                                          .clamp(0.0, 1.0)
                                                    : 0,
                                                durationSecs:
                                                    snap.durationSec.toInt(),
                                                enabled:
                                                    playing &&
                                                    duration > 0 &&
                                                    !c.isLiveStream,
                                                onSeek: c.seekTo,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tr(
                            'Vuốt lên hoặc chạm 2 lần để quay lại',
                            'Swipe up or double-tap to return',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _logo(SpyPalette p) => Center(
    child: SpyIcon('spytify_mark', size: 32, color: p.textMuted),
  );

  Widget _cornerAction(
    SpyPalette p, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) => Material(
    color: p.canvas.withValues(alpha: 0.62),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(icon, size: 17, color: p.textPrimary),
        ),
      ),
    ),
  );
}
