import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';

Future<void> showRecapModal(
  BuildContext context,
  FerrumController controller,
) async {
  await controller.loadRecap();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _RecapDialog(controller: controller),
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
        final recap = controller.recap;
        if (recap == null) {
          return SpyDialog(
            palette: p,
            title: 'Spytify Recap',
            body: const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        return SpyDialog(
          palette: p,
          title: 'Spytify Recap',
          subtitle: tr(
            'Gu nhạc của bạn: ${recap.vibeLabel}',
            'Your music vibe: ${recap.vibeLabel}',
          ),
          width: 560,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 32,
                runSpacing: 16,
                children: [
                  for (final (value, label) in [
                    ('${recap.totalPlays}', tr('Lượt phát', 'Plays')),
                    (
                      '${recap.estimatedMinutes}',
                      tr('Phút nghe', 'Minutes listened'),
                    ),
                    ('${recap.favoritesCount}', tr('Yêu thích', 'Like')),
                    ('${recap.albumsCount}', 'Album'),
                  ])
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(value, style: spyDisplayStyle(p, size: 34)),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              _RankedList(
                palette: p,
                title: tr('Nghệ sĩ nghe nhiều', 'Top artists'),
                emptyText: tr(
                  'Chưa có dữ liệu nghệ sĩ.',
                  'No artist data yet.',
                ),
                rows: [
                  for (final artist in recap.topArtists)
                    (
                      artist.name,
                      null,
                      tr('${artist.plays} lượt', '${artist.plays} plays'),
                    ),
                ],
              ),
              _RankedList(
                palette: p,
                title: tr('Bài nghe nhiều', 'Top songs'),
                emptyText: tr('Chưa có dữ liệu bài hát.', 'No song data yet.'),
                rows: [
                  for (final track in recap.topTracks)
                    (
                      track.title,
                      track.artist,
                      tr('${track.plays} lượt', '${track.plays} plays'),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RankedList extends StatelessWidget {
  const _RankedList({
    required this.palette,
    required this.title,
    required this.emptyText,
    required this.rows,
  });

  final SpyPalette palette;
  final String title;
  final String emptyText;

  /// Tên, dòng phụ và số lượt nghe.
  final List<(String, String?, String)> rows;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final muted = TextStyle(fontSize: 14, color: p.textSecondary);
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: spyDisplayStyle(p, size: 20)),
          const SizedBox(height: 6),
          if (rows.isEmpty) Text(emptyText, style: muted),
          for (final (index, (name, note, plays)) in rows.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text('${index + 1}', style: muted),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                        if (note != null)
                          Text(
                            note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(plays, style: muted),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
