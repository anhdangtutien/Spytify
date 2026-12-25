import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Link mời kèm danh sách người để mời thẳng, dùng chung cho hộp thoại mời và
/// phần mời trong cài đặt máy chủ.
class SpyInvitePanel extends StatefulWidget {
  const SpyInvitePanel({
    super.key,
    required this.palette,
    required this.link,
    required this.people,
    required this.emptyText,
    required this.onInvite,
  });

  final SpyPalette palette;
  final String link;
  final List<SpyJamMember> people;
  final String emptyText;

  /// Trả về `true` khi lời mời đã gửi được.
  final Future<bool> Function(SpyJamMember member) onInvite;

  @override
  State<SpyInvitePanel> createState() => _SpyInvitePanelState();
}

class _SpyInvitePanelState extends State<SpyInvitePanel> {
  final Set<String> _sending = {};
  final Set<String> _sent = {};
  final Set<String> _failed = {};
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.link));
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _invite(SpyJamMember member) async {
    setState(() {
      _failed.remove(member.id);
      _sending.add(member.id);
    });
    final ok = await widget.onInvite(member);
    if (!mounted) return;
    setState(() {
      _sending.remove(member.id);
      (ok ? _sent : _failed).add(member.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(18, 6, 6, 6),
          decoration: BoxDecoration(
            color: p.surfaceElevated,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.link,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: p.textSecondary),
                ),
              ),
              const SizedBox(width: 10),
              SpyPillButton(
                palette: p,
                label: _copied
                    ? tr('Đã sao chép', 'Copied')
                    : tr('Sao chép', 'Copy'),
                icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                primary: true,
                height: 44,
                onTap: _copy,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (widget.people.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              widget.emptyText,
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: p.textSecondary,
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 300),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: widget.people.length,
              itemBuilder: (_, i) => _row(p, widget.people[i]),
            ),
          ),
      ],
    );
  }

  Widget _row(SpyPalette p, SpyJamMember m) {
    final sent = _sent.contains(m.id);
    final failed = _failed.contains(m.id);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          _InviteAvatar(palette: p, member: m),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  failed
                      ? tr(
                          'Chưa gửi được, thử lại nhé',
                          "Couldn't send, try again",
                        )
                      : m.isOnline
                      ? tr('Trực tuyến', 'Online')
                      : tr('Ngoại tuyến', 'Offline'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: failed ? p.danger : p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SpyPillButton(
            palette: p,
            label: sent
                ? tr('Đã mời', 'Invited')
                : failed
                ? tr('Thử lại', 'Try again')
                : tr('Mời', 'Invite'),
            icon: sent ? Icons.check_rounded : null,
            busy: _sending.contains(m.id),
            height: 44,
            onTap: sent ? null : () => _invite(m),
          ),
        ],
      ),
    );
  }
}

class _InviteAvatar extends StatelessWidget {
  const _InviteAvatar({required this.palette, required this.member});

  final SpyPalette palette;
  final SpyJamMember member;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final url = member.avatarUrl ?? '';
    final initial = Center(
      child: Text(
        member.displayName.isEmpty
            ? '?'
            : member.displayName.characters.first.toUpperCase(),
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
    );
    return Opacity(
      opacity: member.isOnline ? 1 : 0.6,
      child: ClipOval(
        child: ColoredBox(
          color: p.surfaceElevated,
          child: SizedBox.square(
            dimension: 40,
            child: url.startsWith('http')
                ? Image.network(
                    url,
                    fit: BoxFit.cover,
                    cacheWidth: 120,
                    errorBuilder: (_, _, _) => initial,
                  )
                : initial,
          ),
        ),
      ),
    );
  }
}
