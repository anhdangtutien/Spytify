import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';

Future<void> showTheaterModal(
  BuildContext context,
  FerrumController controller,
) async {
  controller.loadLyricsForCurrentTrack();
  await showDialog<void>(
    context: context,
    barrierColor: controller.palette.canvas,
    builder: (ctx) => _TheaterDialog(controller: controller),
  );
}

class _TheaterDialog extends StatelessWidget {
  const _TheaterDialog({required this.controller});

  final FerrumController controller;

  String _fmt(int secs) {
    final s = secs < 0 ? 0 : secs;
    final m = s ~/ 60;
    final rem = s % 60;
    return '$m:${rem.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final p = c.palette;
        final narrow = MediaQuery.sizeOf(context).width < 760;
        final accent = p.accent;
        final s = c.snapshot;
        final dur = s.durationSec.toInt();
        final pos = s.positionSec.clamp(0.0, dur > 0 ? dur.toDouble() : 1.0);
        final lyrics = c.currentLyrics;
        final bands = List<double>.generate(
          10,
          (i) => i < s.eqBands.length ? s.eqBands[i].toDouble() : 0.0,
        );

        var activeIdx = -1;
        if (lyrics != null && lyrics.synced) {
          for (var i = 0; i < lyrics.lines.length; i++) {
            if (lyrics.lines[i].timeSecs <= s.positionSec + 0.35) {
              activeIdx = i;
            } else {
              break;
            }
          }
        }

        final coverCard = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: p.isLight
                        ? const Color(0x33000000)
                        : const Color(0x88000000),
                    blurRadius: 32,
                    offset: Offset(0, 18),
                  ),
                ],
                border: Border.all(color: p.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: SpyCoverImage(
                url: s.coverArt,
                assetPath: refArtFor(s.title) ?? refArtFor(s.artist),
                fallback: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        accent.withValues(alpha: 0.35),
                        p.surfaceElevated,
                      ],
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.music_note_rounded,
                      size: 64,
                      color: p.textMuted,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              s.hasTrack ? s.title : 'Chưa phát bài hát',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s.hasTrack ? s.artist : 'Chọn một bài để bắt đầu',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
          ],
        );

        final lyricsPanel = Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
          ),
          child: c.lyricsLoading
              ? Center(child: CircularProgressIndicator(color: accent))
              : lyrics == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lyrics_outlined, size: 36, color: p.textMuted),
                      SizedBox(height: 12),
                      Text(
                        'Chưa có lời đồng bộ',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'LRCLIB chưa có lời khớp thời gian cho bài này.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ],
                  ),
                )
              : lyrics.synced && lyrics.lines.isNotEmpty
              ? ListView.builder(
                  itemCount: lyrics.lines.length,
                  itemBuilder: (context, idx) {
                    final line = lyrics.lines[idx];
                    final active = idx == activeIdx;
                    return InkWell(
                      onTap: () => c.seekTo(line.timeSecs.floor()),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          line.text,
                          style: TextStyle(
                            fontSize: active ? 22 : 15,
                            fontWeight: active
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: active ? p.textPrimary : p.textMuted,
                          ),
                        ),
                      ),
                    );
                  },
                )
              : SingleChildScrollView(
                  child: Text(
                    lyrics.plainText,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.75,
                      color: p.textPrimary,
                    ),
                  ),
                ),
        );

        return Dialog.fullscreen(
          backgroundColor: p.canvas,
          child: Stack(
            fit: StackFit.expand,
            children: [
              SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 14, 20, 10),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.theaters_rounded,
                                  size: 13,
                                  color: accent,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Đang phát',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,

                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (s.hasTrack && s.source.isNotEmpty) ...[
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: p.border),
                              ),
                              child: Text(
                                s.source.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          if (narrow)
                            IconButton(
                              tooltip: s.vocalCut
                                  ? 'Tắt tách giọng ca sĩ'
                                  : 'Tách giọng ca sĩ',
                              onPressed: () => c.setEq10Bands(
                                enabled: s.eqEnabled,
                                gains: bands,
                                vocalCut: !s.vocalCut,
                              ),
                              icon: Icon(
                                Icons.mic_off_rounded,
                                size: 22,
                                color: s.vocalCut ? accent : p.textSecondary,
                              ),
                            )
                          else
                            OutlinedButton.icon(
                              onPressed: () => c.setEq10Bands(
                                enabled: s.eqEnabled,
                                gains: bands,
                                vocalCut: !s.vocalCut,
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: s.vocalCut
                                    ? accent
                                    : p.textSecondary,
                                side: BorderSide(
                                  color: s.vocalCut ? accent : p.borderStrong,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              icon: Icon(Icons.volume_off_rounded, size: 14),
                              label: Text(
                                'Tách giọng ca sĩ',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Đóng',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              color: p.textSecondary,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: narrow ? 20 : 36,
                          vertical: 12,
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            if (constraints.maxWidth < 760) {
                              return ListView(
                                children: [
                                  coverCard,
                                  const SizedBox(height: 24),
                                  SizedBox(height: 300, child: lyricsPanel),
                                ],
                              );
                            }
                            return Row(
                              children: [
                                SizedBox(
                                  width: 340,
                                  child: Center(child: coverCard),
                                ),
                                const SizedBox(width: 32),
                                Expanded(child: lyricsPanel),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        narrow ? 16 : 28,
                        10,
                        narrow ? 16 : 28,
                        18,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface,
                        border: Border(top: BorderSide(color: p.border)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                _fmt(pos.round()),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    activeTrackColor: accent,
                                    thumbColor: p.textPrimary,
                                    inactiveTrackColor: p.borderStrong,
                                    trackHeight: 3,
                                  ),
                                  child: Slider(
                                    min: 0,
                                    max: dur > 0 ? dur.toDouble() : 1.0,
                                    value: pos,
                                    onChanged: (v) => c.seekTo(v.round()),
                                  ),
                                ),
                              ),
                              Text(
                                _fmt(dur),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              if (!narrow) const SizedBox(width: 140),
                              Expanded(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    IconButton(
                                      tooltip: 'Trộn bài',
                                      onPressed: c.toggleShuffle,
                                      icon: Icon(
                                        Icons.shuffle_rounded,
                                        size: 18,
                                        color: s.shuffle
                                            ? accent
                                            : p.textSecondary,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Bài trước',
                                      onPressed: c.prevTrack,
                                      icon: Icon(
                                        Icons.skip_previous_rounded,
                                        size: 26,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    FilledButton(
                                      onPressed: c.togglePause,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: p.accent,
                                        foregroundColor: p.onAccent,
                                        shape: const CircleBorder(),
                                        minimumSize: const Size(44, 44),
                                        padding: EdgeInsets.zero,
                                      ),
                                      child: Icon(
                                        s.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 24,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    IconButton(
                                      tooltip: 'Bài tiếp',
                                      onPressed: c.nextTrack,
                                      icon: Icon(
                                        Icons.skip_next_rounded,
                                        size: 26,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Chế độ lặp',
                                      onPressed: c.cycleRepeatMode,
                                      icon: Icon(
                                        s.repeatMode == 'one'
                                            ? Icons.repeat_one_rounded
                                            : Icons.repeat_rounded,
                                        size: 18,
                                        color: s.repeatMode == 'off'
                                            ? p.textMuted
                                            : accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!narrow)
                                SizedBox(
                                  width: 140,
                                  child: Row(
                                    children: [
                                      IconButton(
                                        onPressed: c.toggleMute,
                                        icon: Icon(
                                          s.volume <= 0.01
                                              ? Icons.volume_off_rounded
                                              : Icons.volume_up_rounded,
                                          size: 18,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                      Expanded(
                                        child: Slider(
                                          min: 0,
                                          max: 1,
                                          value: s.volume.clamp(0.0, 1.0),
                                          onChanged: c.setVolume,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
