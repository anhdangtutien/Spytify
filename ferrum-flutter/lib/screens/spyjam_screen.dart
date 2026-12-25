import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart';
import 'package:webview_windows/webview_windows.dart';

part 'spyjam/spyjam_chat.dart';
part 'spyjam/spyjam_dialogs.dart';
part 'spyjam/spyjam_friends.dart';
part 'spyjam/spyjam_members.dart';
part 'spyjam/spyjam_message.dart';
part 'spyjam/spyjam_shared.dart';
part 'spyjam/spyjam_side_panel.dart';
part 'spyjam/spyjam_voice.dart';

class SpyJamScreen extends StatefulWidget {
  const SpyJamScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpyJamScreen> createState() => _SpyJamScreenState();
}

class _SpyJamLoadingView extends StatefulWidget {
  const _SpyJamLoadingView({required this.palette});

  final SpyPalette palette;

  @override
  State<_SpyJamLoadingView> createState() => _SpyJamLoadingViewState();
}

class _SpyJamLoadingViewState extends State<_SpyJamLoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ColoredBox(
      color: p.background,
      child: Center(
        child: AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, _) {
            final t = Curves.easeInOut.transform(_pulseCtrl.value);
            final scale = 0.96 + (0.06 * t);
            final glowAlpha = 0.18 + (0.18 * t);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.42),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: p.accent.withValues(alpha: glowAlpha),
                          blurRadius: 28 + (10 * t),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: SpyIcon('spytify_mark', size: 34, color: p.accent),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Spy Jam',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: p.textPrimary,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SpyJamScreenState extends State<SpyJamScreen> {
  final TextEditingController _msgCtrl = TextEditingController();
  SpyJamMessageDto? _replyingTo;
  bool _showFriends = false;
  bool _showMembers = true;
  bool _viewingVoiceStage = false;
  bool _watchPartyOpen = false;
  bool _screenSharing = false;
  bool _deafened = false;
  bool _cameraOn = false;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    if ((!c.rustReady || c.authSession.authenticated) &&
        !c.spyJamLoaded &&
        !c.spyJamLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            (!c.rustReady || c.authSession.authenticated) &&
            !c.spyJamLoaded &&
            !c.spyJamLoading) {
          c.loadSpyJam();
        }
      });
    }
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    final reply = _replyingTo;
    _msgCtrl.clear();
    setState(() => _replyingTo = null);
    await widget.controller.sendSpyJamMessage(
      text,
      replyToId: reply?.id,
      replyPreview: reply?.body,
    );
  }

  void _notAvailable(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildLoginRequiredGate(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
  ) {
    return ColoredBox(
      color: p.background,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: p.accent.withValues(alpha: 0.42),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: p.accent.withValues(alpha: 0.22),
                        blurRadius: 28,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: SpyIcon('spytify_mark', size: 34, color: p.accent),
                ),
                const SizedBox(height: 18),
                Text(
                  'Đăng nhập để sử dụng Spy Jam',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Kết nối cộng đồng nghe nhạc, trò chuyện, kết bạn và tham gia phòng thoại thời gian thực bằng tài khoản Spytify của bạn.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () async {
                    await showAuthModal(context, c);
                    if (mounted &&
                        c.authSession.authenticated &&
                        !c.spyJamLoaded &&
                        !c.spyJamLoading) {
                      unawaited(c.loadSpyJam());
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 12,
                    ),
                  ),
                  icon: const Icon(Icons.login_rounded, size: 17),
                  label: const Text(
                    'Đăng nhập / Đăng ký',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    if (c.rustReady && !c.authSession.authenticated) {
      return _buildLoginRequiredGate(context, c, p);
    }
    if (c.spyJamLoading || (c.rustReady && !c.spyJamLoaded)) {
      return _SpyJamLoadingView(palette: p);
    }
    final server = c.spyServers.isEmpty
        ? null
        : c.spyServers.firstWhere(
            (s) => s.id == c.activeServerId,
            orElse: () => c.spyServers.first,
          );
    final channel = c.spyChannels.isEmpty
        ? null
        : c.spyChannels.firstWhere(
            (ch) => ch.id == c.activeChannelId,
            orElse: () => c.spyChannels.first,
          );

    final effectiveShowFriends = _showFriends || server == null;

    return Stack(
      children: [
        Column(
          children: [
            Container(
              height: 28,
              alignment: Alignment.center,
              child: effectiveShowFriends
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SpyIcon(
                          'spytify_mark',
                          size: 14,
                          color: p.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Bạn bè',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (server.iconUrl != null &&
                            (server.iconUrl!.trim().startsWith('http://') ||
                                server.iconUrl!.trim().startsWith('https://') ||
                                server.iconUrl!
                                    .trim()
                                    .startsWith('data:image/')))
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: _buildSpyJamAvatarImage(
                              server.iconUrl,
                              size: 16,
                              fallback: Text(
                                server.iconText,
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          )
                        else if (server.iconText.trim().toLowerCase() ==
                                'spy_logo' ||
                            server.iconText.trim().toLowerCase() ==
                                'spytify_mark')
                          SpyIcon(
                            'spytify_mark',
                            size: 15,
                            color: p.textPrimary,
                          )
                        else
                          Text(
                            server.iconText,
                            style: const TextStyle(fontSize: 11),
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            server.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '·',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '#${(c.inVoiceCall && _viewingVoiceStage) ? c.voiceRoomName : (channel?.name ?? 'general')}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            Expanded(
              child: Row(
                children: [
                  _ServerRail(
                    controller: c,
                    palette: p,
                    showFriends: effectiveShowFriends,
                    onToggleFriends: () => setState(() {
                      _showFriends = c.spyServers.isEmpty
                          ? true
                          : !_showFriends;
                    }),
                    onSelectServer: (id) {
                      setState(() {
                        _showFriends = false;
                        _viewingVoiceStage = false;
                      });
                      c.selectServer(id);
                    },
                  ),
                  if (effectiveShowFriends)
                    Expanded(
                      child: _FriendsView(controller: c, palette: p),
                    )
                  else ...[
                    _ChannelSidebar(
                      controller: c,
                      palette: p,
                      server: server,
                      screenSharing: _screenSharing,
                      onSelectTextChannel: (id) {
                        setState(() => _viewingVoiceStage = false);
                        c.selectChannel(id);
                      },
                      onSelectVoiceChannel: (name) {
                        c.joinVoiceRoom(name);
                        setState(() => _viewingVoiceStage = true);
                      },
                      onUnavailable: (msg) => _notAvailable(context, msg),
                      onOpenSettings: () {
                        showSpyJamServerSettingsDialog(
                          context,
                          c,
                          p,
                          serverId: server.id,
                        );
                      },
                    ),
                    Expanded(
                      child: _ChatPane(
                        controller: c,
                        palette: p,
                        serverName: server.name,
                        channel: channel,
                        msgCtrl: _msgCtrl,
                        replyingTo: _replyingTo,
                        showMembers: _showMembers,
                        viewingVoiceStage: c.inVoiceCall && _viewingVoiceStage,
                        watchPartyOpen: _watchPartyOpen,
                        screenSharing: _screenSharing,
                        deafened: _deafened,
                        cameraOn: _cameraOn,
                        onReply: (m) => setState(() => _replyingTo = m),
                        onCancelReply: () => setState(() => _replyingTo = null),
                        onSend: _send,
                        onToggleMembers: () =>
                            setState(() => _showMembers = !_showMembers),
                        onToggleWatchParty: () =>
                            setState(() => _watchPartyOpen = !_watchPartyOpen),
                        onToggleScreenShare: () async {
                          if (_screenSharing) {
                            setState(() => _screenSharing = false);
                            return;
                          }
                          final started = await showScreenSharePickerDialog(
                            context,
                            c,
                            p,
                          );
                          if (started && mounted) {
                            setState(() => _screenSharing = true);
                          }
                        },
                        onToggleDeafen: () {
                          final next = !_deafened;
                          setState(() => _deafened = next);
                          c.setRadioBotMuted(next);
                        },
                        onToggleCamera: () =>
                            setState(() => _cameraOn = !_cameraOn),
                        onOpenVoiceStage: () =>
                            setState(() => _viewingVoiceStage = true),
                        onMinimizeVoiceStage: () =>
                            setState(() => _viewingVoiceStage = false),
                        onUnavailable: (msg) => _notAvailable(context, msg),
                      ),
                    ),
                    if (_showMembers)
                      _MemberSidebar(
                        controller: c,
                        palette: p,
                        serverName: server.name,
                        onClose: () => setState(() => _showMembers = false),
                        onMessageMember: (name) =>
                            setState(() => _showFriends = true),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: 8,
          bottom: 8,
          width: 272,
          child: _VoiceProfileCard(controller: c, palette: p),
        ),
      ],
    );
  }
}
