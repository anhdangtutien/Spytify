import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_invite_panel.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

Future<void> showSpyJamInviteDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required bool isVoice,
  required String channelName,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) => _SpyJamInviteDialog(
      controller: controller,
      palette: palette,
      isVoice: isVoice,
      channelName: channelName,
    ),
  );
}

class _SpyJamInviteDialog extends StatelessWidget {
  const _SpyJamInviteDialog({
    required this.controller,
    required this.palette,
    required this.isVoice,
    required this.channelName,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool isVoice;
  final String channelName;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final selfId = c.authSession.userId.trim();
    final members =
        c.spyMembers.where((m) => selfId.isEmpty || m.id != selfId).toList()
          ..sort((a, b) {
            if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
            return a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            );
          });
    return SpyDialog(
      palette: palette,
      title: isVoice
          ? tr('Mời vào phòng nghe', 'Invite to listening room')
          : tr('Mời vào kênh', 'Invite to channel'),
      subtitle: channelName,
      width: 500,
      body: SpyInvitePanel(
        palette: palette,
        link: c.buildRealInviteLink(
          serverId: c.activeServerId ?? 'srv_spytify_official',
          channelId: isVoice ? c.voiceChannelId : c.activeChannelId,
          isVoice: isVoice,
        ),
        people: members,
        emptyText: tr(
          'Máy chủ này chưa có thành viên nào khác. Sao chép link ở trên để gửi cho bạn bè.',
          'This server has no other members yet. Copy the link above to send to friends.',
        ),
        onInvite: (m) => c.sendVoiceInviteToMember(
          m,
          isVoice: isVoice,
          channelName: channelName,
        ),
      ),
    );
  }
}
