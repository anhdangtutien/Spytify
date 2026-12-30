import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Mời dùng thử theme đang vào mùa. App không tự đổi theme của ai.
class ThemeInviteNotice extends StatelessWidget {
  const ThemeInviteNotice({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final invite = c.themeInvite!;
    final preview = SpyPalette.of(c.themeForSeason(invite.theme), p.accent);
    final size = MediaQuery.sizeOf(context);
    final phone = size.width < 700;
    final (title, body) = invite.theme == 'lunar'
        ? (
            tr('Theme Tết đã mở', 'Lunar New Year theme is here'),
            tr(
              'Cành mai, hoa đào và cánh hoa rơi khắp app.',
              'Blossom branches and petals falling across the app.',
            ),
          )
        : (
            tr('Theme Giáng sinh đã mở', 'Christmas theme is here'),
            tr(
              'Nền Giáng sinh và tuyết rơi khắp app.',
              'A Christmas background with snow falling across the app.',
            ),
          );
    return Positioned(
      top: phone ? MediaQuery.paddingOf(context).top + 12 : 84,
      right: phone ? 12 : 28,
      left: phone ? 12 : null,
      width: phone ? null : 372,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(invite.inviteId),
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * -8),
            child: child,
          ),
        ),
        child: Semantics(
          container: true,
          liveRegion: true,
          // Tấm thiệp mang màu của chính theme được mời.
          child: Material(
            color: preview.dialogSurface,
            borderRadius: BorderRadius.circular(28),
            elevation: 12,
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: preview.borderStrong),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: spyDisplayStyle(preview, size: 24)),
                  const SizedBox(height: 6),
                  Text(
                    '$body ${tr('Đổi lại lúc nào cũng được trong Giao diện.', 'Change it back any time in Theme.')}',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: preview.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SpyPillButton(
                        palette: preview,
                        label: tr('Dùng thử', 'Try it'),
                        primary: true,
                        onTap: c.acceptThemeInvite,
                      ),
                      SpyPillButton(
                        palette: preview,
                        label: tr('Để sau', 'Later'),
                        onTap: c.dismissThemeInvite,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
