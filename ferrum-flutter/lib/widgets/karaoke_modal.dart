import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

Future<void> showKaraokeModal(
  BuildContext context,
  FerrumController controller,
) async {
  controller.loadLyricsForCurrentTrack();
  await showDialog<void>(
    context: context,
    builder: (ctx) => _KaraokeDialog(controller: controller),
  );
}

class _KaraokeDialog extends StatefulWidget {
  const _KaraokeDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_KaraokeDialog> createState() => _KaraokeDialogState();
}

class _KaraokeDialogState extends State<_KaraokeDialog> {
  double _offsetSec = 0.0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final s = c.snapshot;
        final lyrics = c.currentLyrics;
        final pos = s.positionSec;

        var activeIdx = -1;
        if (lyrics != null && lyrics.synced) {
          for (var i = 0; i < lyrics.lines.length; i++) {
            if (lyrics.lines[i].timeSecs <= pos + 0.35 + _offsetSec) {
              activeIdx = i;
            } else {
              break;
            }
          }
        }

        final bands = List<double>.generate(
          10,
          (i) => i < s.eqBands.length ? s.eqBands[i].toDouble() : 0.0,
        );

        return Dialog(
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: p.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.hasTrack
                                ? '${s.title} · ${s.artist}'
                                : 'Chưa chọn bài hát',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => setState(() => _offsetSec -= 0.5),
                                child: Text(
                                  '-0.5s',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: Text(
                                  '${_offsetSec.toStringAsFixed(1)}s',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => setState(() => _offsetSec += 0.5),
                                child: Text(
                                  '+0.5s',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => c.setEq10Bands(
                            enabled: s.eqEnabled,
                            gains: bands,
                            vocalCut: !s.vocalCut,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: s.vocalCut
                                  ? p.accent.withValues(alpha: 0.18)
                                  : p.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: s.vocalCut ? p.accent : p.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.volume_off_rounded,
                                  size: 13,
                                  color: s.vocalCut
                                      ? p.accent
                                      : p.textSecondary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'TÁCH GIỌNG CA SĨ',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: s.vocalCut
                                        ? p.accent
                                        : p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: p.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: p.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.mic_rounded, size: 13, color: p.accent),
                              const SizedBox(width: 5),
                              Text(
                                'KARAOKE',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(30, 30),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: p.border),
                    const SizedBox(height: 14),
                    if (c.lyricsLoading)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: CircularProgressIndicator(color: p.accent),
                        ),
                      )
                    else if (lyrics == null)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 48,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: p.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: p.accent.withValues(alpha: 0.35),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.mic_none_rounded,
                                size: 22,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Chưa có lời đồng bộ',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Bài hát này hiện chưa có dữ liệu thời gian khớp từng câu trên kho mã nguồn mở LRCLIB. Hãy tận hưởng giai điệu tuyệt vời nhé!',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                  else if (lyrics.synced && lyrics.lines.isNotEmpty)
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: lyrics.lines.length,
                        itemBuilder: (context, idx) {
                          final line = lyrics.lines[idx];
                          final active = idx == activeIdx;
                          return InkWell(
                            onTap: () => c.seekTo(line.timeSecs.floor()),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? p.accent.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                line.text,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: active ? 16 : 13.5,
                                  fontWeight: active
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: active ? p.accent : p.textSecondary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    )
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        child: Text(
                          lyrics.plainText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.6,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
