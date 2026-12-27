import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Floating bottom-right incoming voice/DM call invite card matching Spytify Main.
class IncomingInviteOverlay extends StatefulWidget {
  const IncomingInviteOverlay({
    super.key,
    required this.controller,
    required this.playerBarHeight,
  });

  final FerrumController controller;
  final double playerBarHeight;

  @override
  State<IncomingInviteOverlay> createState() => _IncomingInviteOverlayState();
}

class _IncomingInviteOverlayState extends State<IncomingInviteOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  Widget _avatar(SpyPalette p, String name, String? rawUrl) {
    final fallback = ColoredBox(
      color: const Color(0xFF10B981).withValues(alpha: 0.2),
      child: Center(
        child: Text(
          name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: Color(0xFF34D399),
          ),
        ),
      ),
    );
    final src = rawUrl?.trim() ?? '';
    if (src.startsWith('http://') || src.startsWith('https://')) {
      return Image.network(
        src,
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 176,
      );
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final invite = c.pendingIncomingInvite;
    if (invite == null) return const SizedBox.shrink();
    final p = c.palette;
    final opaqueBg = p.isLight ? Colors.white : const Color(0xFF12151E);

    final subtitle = invite.isDmCall
        ? tr(
            'Đang gọi thoại riêng tư cho bạn...',
            'Private voice call for you...',
          )
        : (invite.isVoice
              ? tr(
                  'Mời vào phòng thoại · ${invite.channelName}',
                  'Voice room invite · ${invite.channelName}',
                )
              : tr(
                  'Mời vào kênh · #${invite.channelName}',
                  'Channel invite · #${invite.channelName}',
                ));

    final compactWidth = MediaQuery.sizeOf(context).width < 420;
    return Positioned(
      left: compactWidth ? 16 : null,
      right: compactWidth ? 16 : 18,
      bottom: widget.playerBarHeight + 16,
      child: AnimatedBuilder(
        animation: _pulseCtrl,
        builder: (_, child) {
          final t = Curves.easeInOut.transform(_pulseCtrl.value);
          return Container(
            width: compactWidth ? null : 320,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: opaqueBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF10B981)
                    .withValues(alpha: 0.45 + 0.4 * t),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF10B981)
                      .withValues(alpha: 0.14 + 0.18 * t),
                  blurRadius: 22 + 8 * t,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: child,
          );
        },
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: ClipOval(
                      child: _avatar(p, invite.fromName, invite.fromAvatar),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              invite.isDmCall
                                  ? tr('CUỘC GỌI ĐẾN', 'INCOMING CALL')
                                  : tr('LỜI MỜI MỚI', 'NEW INVITE'),
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: Color(0xFF34D399),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          invite.fromName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: c.declineIncomingInvite,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.danger,
                        side: BorderSide(
                          color: p.danger.withValues(alpha: 0.55),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.call_end_rounded, size: 15),
                      label: Text(
                        tr('Từ chối', 'Decline'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: c.acceptIncomingInvite,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.call_rounded, size: 15),
                      label: Text(
                        tr('Chấp nhận', 'Accept'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
