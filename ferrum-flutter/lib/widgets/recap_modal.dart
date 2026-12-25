import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

Future<void> showRecapModal(
  BuildContext context,
  FerrumController controller,
) async {
  await controller.loadRecap();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _RecapDialog(controller: controller),
  );
}

class _RecapDialog extends StatelessWidget {
  const _RecapDialog({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final p = controller.palette;
        final r = controller.recap;

        return Dialog(
          backgroundColor: p.dialogSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: p.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 560),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_graph_rounded, size: 20, color: p.accent),
                        const SizedBox(width: 8),
                        Text(
                          'Spytify Recap & Thống kê',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (r == null)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: p.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'ÂM SẮC ĐẶC TRƯNG',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                      color: p.accent,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    r.vibeLabel,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _StatPill(
                              palette: p,
                              value: '${r.totalPlays}',
                              label: 'Lượt phát',
                            ),
                            const SizedBox(width: 8),
                            _StatPill(
                              palette: p,
                              value: '${r.estimatedMinutes}p',
                              label: 'Thời gian',
                            ),
                            const SizedBox(width: 8),
                            _StatPill(
                              palette: p,
                              value: '${r.favoritesCount}',
                              label: 'Yêu thích',
                            ),
                            const SizedBox(width: 8),
                            _StatPill(
                              palette: p,
                              value: '${r.albumsCount}',
                              label: 'Album',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Nghệ sĩ nghe nhiều',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (r.topArtists.isEmpty)
                        Text(
                          'Chưa có dữ liệu nghệ sĩ.',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        )
                      else
                        ...r.topArtists.map(
                          (a) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    a.name,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${a.plays} lượt (${a.percent}%)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        'Top bài hát gần đây',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (r.topTracks.isEmpty)
                        Text(
                          'Chưa có dữ liệu bài hát.',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        )
                      else
                        ...r.topTracks.map(
                          (t) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${t.title} · ${t.artist}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  '${t.plays}x',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.palette,
    required this.value,
    required this.label,
  });

  final SpyPalette palette;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 10, color: palette.textMuted),
          ),
        ],
      ),
    );
  }
}
