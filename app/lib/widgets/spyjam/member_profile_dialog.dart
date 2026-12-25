import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/profile_card.dart';

Future<void> showMemberProfileDialog(
  BuildContext context,
  FerrumController controller, {
  required String name,
  required String handle,
  String? role,
  VoidCallback? onMessage,
}) => showDialog<void>(
  context: context,
  builder: (_) => _MemberProfileDialog(
    controller: controller,
    name: name,
    handle: handle,
    role: role ?? tr('Thành viên', 'Member'),
    onMessage: onMessage,
  ),
);

class _MemberProfileDialog extends StatelessWidget {
  const _MemberProfileDialog({
    required this.controller,
    required this.name,
    required this.handle,
    required this.role,
    this.onMessage,
  });

  final FerrumController controller;
  final String name;
  final String handle;
  final String role;
  final VoidCallback? onMessage;

  /// Tìm theo @tên trước, vì tên hiển thị có thể trùng nhau.
  SpyJamMember? get _member {
    final id = handle.replaceFirst('@', '').trim().toLowerCase();
    final label = name.trim().toLowerCase();
    final members = controller.spyMembers;
    return members
            .where((m) => m.username.trim().toLowerCase() == id)
            .firstOrNull ??
        members
            .where((m) => m.displayName.trim().toLowerCase() == label)
            .firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final member = _member;
    final isSelf =
        member != null &&
        c.authSession.authenticated &&
        member.id == c.authSession.userId;
    return SpyDialog(
      palette: p,
      title: tr('Hồ sơ', 'Profile'),
      width: 420,
      body: SpyProfileCard(
        palette: p,
        background: p.dialogSurface,
        name: name,
        handle: handle,
        avatar: member?.avatarUrl,
        banner: member?.bannerUrl,
        bannerColor: spyHexColor(member?.bannerColor),
        bio: member?.bio?.trim() ?? '',
        tags: member?.tags ?? const [],
        online: member?.isOnline ?? false,
        badge: role,
      ),
      actions: [
        if (!isSelf) ...[
          SpyPillButton(
            palette: p,
            label: tr('Gọi', 'Call'),
            icon: Icons.call_outlined,
            onTap: () {
              Navigator.of(context).pop();
              c.startDmPrivateCall(friendName: name, member: member);
            },
          ),
          SpyPillButton(
            palette: p,
            label: tr('Nhắn tin', 'Message'),
            icon: Icons.chat_bubble_outline_rounded,
            primary: true,
            onTap: () {
              Navigator.of(context).pop();
              onMessage?.call();
            },
          ),
        ],
      ],
    );
  }
}
