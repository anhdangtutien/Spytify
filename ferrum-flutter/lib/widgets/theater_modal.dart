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
    barrierColor: Colors.black.withValues(alpha: 0.9),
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
        final accent = c.palette.accent;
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
                    color: accent.withValues(alpha: 0.28),
                    blurRadius: 48,
                    spreadRadius: 4,
                    offset: const Offset(0, 16),
                  ),
                  const BoxShadow(
                    color: Color(0x88000000),
                    blurRadius: 32,
                    offset: Offset(0, 18),
                  ),
                ],
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                ),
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
                        const Color(0xFF14141D),
                      ],
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.music_note_rounded,
                      size: 64,
                      color: Colors.white54,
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
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s.hasTrack ? s.artist : 'Chọn bài hát để trải nghiệm Theater',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                color: Color(0xFF94A3B8),
              ),
            ),
          ],
        );

        final lyricsPanel = Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0x6612121B),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: c.lyricsLoading
              ? Center(child: CircularProgressIndicator(color: accent))
              : lyrics == null
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lyrics_outlined,
                        size: 36,
                        color: Colors.white38,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Chế độ Rạp hát đắm chìm',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Chưa có lời bài hát đồng bộ trên LRCLIB cho bài này.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF94A3B8),
                        ),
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
                            color: active
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.48),
                          ),
                        ),
                      ),
                    );
                  },
                )
              : SingleChildScrollView(
                  child: Text(
                    lyrics.plainText,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.75,
                      color: Color(0xFFE2E8F0),
                    ),
                  ),
                ),
        );

        return Dialog.fullscreen(
          backgroundColor: const Color(0xFF06060A),
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.35, -0.25),
                    radius: 1.25,
                    colors: [
                      accent.withValues(alpha: 0.22),
                      const Color(0xFF09090F),
                      const Color(0xFF06060A),
                    ],
                  ),
                ),
              ),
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
                                  'SPYTIFY THEATER',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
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
                                color: Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                              ),
                              child: Text(
                                s.source.toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFCBD5E1),
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          OutlinedButton.icon(
                            onPressed: () => c.setEq10Bands(
                              enabled: s.eqEnabled,
                              gains: bands,
                              vocalCut: !s.vocalCut,
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: s.vocalCut
                                  ? accent
                                  : Colors.white70,
                              side: BorderSide(
                                color: s.vocalCut
                                    ? accent
                                    : Colors.white.withValues(alpha: 0.16),
                              ),
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.volume_off_rounded, size: 14),
                            label: const Text(
                              'Tách giọng (Vocal Cut)',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Đóng chế độ Theater',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white70,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 36,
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
                                SizedBox(width: 340, child: Center(child: coverCard)),
                                const SizedBox(width: 32),
                                Expanded(child: lyricsPanel),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(28, 10, 28, 18),
                      decoration: BoxDecoration(
                        color: const Color(0xB309090E),
                        border: Border(
                          top: BorderSide(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                _fmt(pos.round()),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    activeTrackColor: accent,
                                    thumbColor: Colors.white,
                                    inactiveTrackColor:
                                        Colors.white.withValues(alpha: 0.16),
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
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              const SizedBox(width: 140),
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
                                            : Colors.white60,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Bài trước',
                                      onPressed: c.prevTrack,
                                      icon: const Icon(
                                        Icons.skip_previous_rounded,
                                        size: 26,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    FilledButton(
                                      onPressed: c.togglePause,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: const Color(0xFF09090B),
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
                                      icon: const Icon(
                                        Icons.skip_next_rounded,
                                        size: 26,
                                        color: Colors.white,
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
                                            ? Colors.white38
                                            : accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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
                                        color: Colors.white70,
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
