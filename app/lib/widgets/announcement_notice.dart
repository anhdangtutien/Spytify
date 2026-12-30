import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/notice_card.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Thông báo gửi từ Spytify Admin. Đóng rồi thì không hiện lại.
class AnnouncementNotice extends StatelessWidget {
  const AnnouncementNotice({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final notice = c.announcement!;
    final urgent = notice.kind == 'alert' || notice.kind == 'warning';
    final hasLink = notice.actionUrl != null;
    return NoticeCard(
      id: notice.id,
      palette: p,
      title: notice.title,
      body: notice.content,
      label: urgent
          ? (
              notice.kind == 'alert'
                  ? tr('Khẩn cấp', 'Urgent')
                  : tr('Cảnh báo', 'Warning'),
              notice.kind == 'alert' ? p.danger : p.warning,
            )
          : null,
      actions: [
        if (hasLink)
          SpyPillButton(
            palette: p,
            label: notice.kind == 'update'
                ? tr('Xem bản mới', 'See the update')
                : tr('Xem chi tiết', 'Learn more'),
            primary: true,
            onTap: c.openAnnouncement,
          ),
        SpyPillButton(
          palette: p,
          label: hasLink ? tr('Đóng', 'Close') : tr('Đã hiểu', 'Got it'),
          primary: !hasLink,
          onTap: c.dismissAnnouncement,
        ),
      ],
    );
  }
}
