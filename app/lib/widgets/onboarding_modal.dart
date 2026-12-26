import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/guide_steps.dart';
import 'package:spytify_ferrum/widgets/guided_tour.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Mở hướng dẫn: chọn chặng, xem lại hoặc học tiếp. [whatsNew] bỏ qua màn chọn
/// và chỉ chạy các bước về điều mới của bản này.
Future<void> showOnboardingModal(
  BuildContext context,
  FerrumController controller, {
  bool whatsNew = false,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (whatsNew) {
    final phone = MediaQuery.sizeOf(context).width < 760;
    _run(navigator, controller, _whatsNew(controller, phone: phone));
    return;
  }
  await _openHub(navigator, controller);
}

typedef _Tour = ({String title, List<String> ids});

Future<void> _openHub(
  NavigatorState navigator,
  FerrumController controller,
) async {
  final picked = await showDialog<_Tour>(
    context: navigator.context,
    builder: (_) => _GuideHub(controller: controller),
  );
  if (picked == null || !navigator.mounted) return;
  _run(navigator, controller, picked);
}

void _run(NavigatorState navigator, FerrumController controller, _Tour tour) =>
    startGuidedTour(
      navigator,
      controller,
      title: tour.title,
      ids: tour.ids,
      // Xong một chặng thì quay về màn chọn; bấm thoát thì thôi hẳn.
      onEnd: (finished) {
        if (finished && navigator.mounted) _openHub(navigator, controller);
      },
    );

_Tour _whatsNew(FerrumController c, {required bool phone}) => (
  title: tr('Có gì mới', "What's new"),
  ids: [
    for (final chapter in guideChapters(c, phone: phone))
      for (final step in chapter.steps)
        if (step.isNew) step.id,
  ],
);

_Tour _tourOf(GuideChapter chapter) =>
    (title: chapter.title, ids: [for (final step in chapter.steps) step.id]);

class _GuideHub extends StatelessWidget {
  const _GuideHub({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final size = MediaQuery.sizeOf(context);
    final phone = size.width < 760;
    final wide = size.width >= 900;
    final chapters = guideChapters(c, phone: phone);
    final steps = [for (final chapter in chapters) ...chapter.steps];
    final done = steps.where((s) => c.guideDone.contains(s.id)).length;
    final all = done == steps.length;
    final news = _whatsNew(c, phone: phone);

    void open(_Tour tour) => Navigator.of(context).pop(tour);

    void start() {
      if (all) c.restartGuide();
      final chapter = chapters.firstWhere(
        (chapter) => chapter.steps.any((s) => !c.guideDone.contains(s.id)),
      );
      open((
        title: chapter.title,
        ids: [
          for (final step in chapter.steps)
            if (!c.guideDone.contains(step.id)) step.id,
        ],
      ));
    }

    final intro = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpyGrainLogo(controller: c, width: wide ? 230 : 110),
        const SizedBox(height: 8),
        Text(
          all
              ? tr('Bạn rành rồi đó', 'You know your way around')
              : tr('Làm quen với Spytify', 'Get to know Spytify'),
          style: spyDisplayStyle(
            p,
            size: wide ? 42 : 34,
            weight: FontWeight.w800,
          ).copyWith(height: 1.04),
        ),
        const SizedBox(height: 10),
        Text(
          all
              ? tr(
                  'Muốn xem lại chặng nào thì bấm vào chặng đó.',
                  'Pick any chapter to see it again.',
                )
              : done > 0
              ? tr(
                  'Đã xong $done trong ${steps.length} bước.',
                  '$done of ${steps.length} steps done.',
                )
              : tr(
                  'Bấm thử ngay trên app. Dừng lúc nào cũng được.',
                  'Try things right in the app. Stop whenever you like.',
                ),
          style: TextStyle(fontSize: 15, height: 1.5, color: p.textSecondary),
        ),
        const SizedBox(height: 18),
        SpyPillButton(
          palette: p,
          primary: true,
          label: all
              ? tr('Làm lại từ đầu', 'Start over')
              : done > 0
              ? tr('Học tiếp', 'Continue')
              : tr('Bắt đầu', 'Start'),
          onTap: start,
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => open(news),
          style: TextButton.styleFrom(
            foregroundColor: p.textSecondary,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 22),
          ),
          child: Text(
            tr(
              'Chỉ xem ${news.ids.length} điều mới',
              "Just the ${news.ids.length} new things",
            ),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
    final list = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final chapter in chapters)
          _ChapterRow(
            palette: p,
            chapter: chapter,
            done: chapter.steps.where((s) => c.guideDone.contains(s.id)).length,
            onTap: () => open(_tourOf(chapter)),
          ),
      ],
    );

    return Dialog(
      backgroundColor: p.dialogSurface,
      insetPadding: const EdgeInsets.all(12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(32),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 940 : 520),
        child: Stack(
          children: [
            SingleChildScrollView(
              padding: EdgeInsets.all(wide ? 28 : 12),
              child: wide
                  ? Row(
                      children: [
                        SizedBox(width: 280, child: intro),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 24),
                            child: list,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                          child: intro,
                        ),
                        list,
                      ],
                    ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: IconButton(
                tooltip: tr('Đóng', 'Close'),
                onPressed: () => Navigator.of(context).pop(),
                color: p.textSecondary,
                iconSize: 22,
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.palette,
    required this.chapter,
    required this.done,
    required this.onTap,
  });

  final SpyPalette palette;
  final GuideChapter chapter;
  final int done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final total = chapter.steps.length;
    final finished = done == total;
    final shape = BorderRadius.circular(24);
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          hoverColor: p.border,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: finished ? p.accent : p.surfaceElevated,
                  child: Icon(
                    finished ? Icons.check_rounded : chapter.icon,
                    size: 22,
                    color: finished ? p.onAccent : p.textPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(chapter.title, style: spyDisplayStyle(p, size: 21)),
                      const SizedBox(height: 2),
                      Text(
                        chapter.summary,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    GuideProgress(palette: p, done: done, total: total),
                    const SizedBox(height: 6),
                    Text(
                      finished ? tr('Xem lại', 'Replay') : tr('Học', 'Learn'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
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
