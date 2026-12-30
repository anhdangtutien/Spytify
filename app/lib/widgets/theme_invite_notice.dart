import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/notice_card.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/theme_art.dart';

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
    // Tấm thiệp mang màu của chính theme được mời.
    return NoticeCard(
      id: invite.inviteId!,
      palette: preview,
      art: SpyThemeArt(preview: preview, pitch: 5),
      title: title,
      titleSize: 28,
      body:
          '$body ${tr('Đổi lại lúc nào cũng được trong Giao diện.', 'Change it back any time in Theme.')}',
      fillFirstAction: true,
      actions: [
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
    );
  }
}
