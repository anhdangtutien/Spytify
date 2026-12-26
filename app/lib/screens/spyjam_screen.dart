import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/platform/external_video.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/state/voice_room.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/livekit_room_host.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_grain_reveal.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/create_channel_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/create_server_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/server_icon.dart';
import 'package:spytify_ferrum/widgets/spyjam/server_settings_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/screen_share_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/voice_video_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/spyjam/profile_card.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart';
import 'package:spytify_ferrum/widgets/spyjam/member_profile_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/profile_editor_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/rename_room_dialog.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';
import 'package:webview_windows/webview_windows.dart';

part 'spyjam/spyjam_chat.dart';
part 'spyjam/spyjam_dialogs.dart';
part 'spyjam/spyjam_friends.dart';
part 'spyjam/spyjam_members.dart';
part 'spyjam/spyjam_message.dart';
part 'spyjam/spyjam_room.dart';
part 'spyjam/spyjam_shared.dart';
part 'spyjam/spyjam_side_panel.dart';
part 'spyjam/spyjam_voice.dart';

class SpyJamScreen extends StatefulWidget {
  const SpyJamScreen({
    super.key,
    required this.controller,
    this.compact = false,
  });

  final FerrumController controller;

  /// Bố cục một cột cho điện thoại.
  final bool compact;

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
  SpyJamMessageDto? _editing;

  /// Chữ đang gõ dở trước khi bấm sửa một tin.
  String _draft = '';
  bool _showFriends = false;
  bool? _showMembers;
  bool _watchPartyOpen = false;
  late final _DirectMessages _directMessages;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _directMessages = _DirectMessages(c);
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
    _directMessages.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    if (_editing case final editing?) {
      _stopEditing();
      final ok = await widget.controller.editSpyJamMessage(editing, text);
      if (!ok && mounted) {
        _notAvailable(
          context,
          tr('Chưa sửa được tin nhắn.', "Couldn't edit the message."),
        );
      }
      return;
    }
    final reply = _replyingTo;
    _msgCtrl.clear();
    setState(() => _replyingTo = null);
    await widget.controller.sendSpyJamMessage(
      text,
      replyToId: reply?.id,
      replyPreview: reply?.body,
    );
  }

  void _startEditing(SpyJamMessageDto message) {
    if (_editing == null) _draft = _msgCtrl.text;
    _msgCtrl.value = TextEditingValue(
      text: message.body,
      selection: TextSelection.collapsed(offset: message.body.length),
    );
    setState(() {
      _editing = message;
      _replyingTo = null;
    });
  }

  void _stopEditing() {
    _msgCtrl.text = _draft;
    _draft = '';
    setState(() => _editing = null);
  }

  void _reply(SpyJamMessageDto message) {
    if (_editing != null) _stopEditing();
    setState(() => _replyingTo = message);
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
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SpyGrainLogo(controller: c, width: 220),
              const SizedBox(height: 12),
              Text(
                tr('Đăng nhập để sử dụng Spy Jam', 'Sign in to use Spy Jam'),
                textAlign: TextAlign.center,
                style: spyDisplayStyle(p, size: 32),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Nghe nhạc cùng bạn bè, trò chuyện và vào phòng thoại bằng tài khoản Spytify của bạn.',
                  'Listen with friends, chat and join voice rooms with your Spytify account.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              SpyPillButton(
                palette: p,
                label: tr('Đăng nhập / Đăng ký', 'Sign in / Sign up'),
                icon: Icons.login_rounded,
                primary: true,
                onTap: () async {
                  await showAuthModal(context, c);
                  if (mounted &&
                      c.authSession.authenticated &&
                      !c.spyJamLoaded &&
                      !c.spyJamLoading) {
                    unawaited(c.loadSpyJam());
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openServer(String id) async {
    final c = widget.controller;
    // Vừa được duyệt vào thì máy chủ chưa có trong danh sách đã tải.
    if (!c.spyServers.any((server) => server.id == id)) await c.loadSpyJam();
    if (!mounted || !c.spyServers.any((server) => server.id == id)) return;
    setState(() => _showFriends = false);
    c.setListeningRoomOpen(false);
    c.selectServer(id);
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

    final showFriends = _showFriends || server == null;
    if (c.inListeningRoom && !showFriends) {
      return _buildRoom(context, c, p, server, channel);
    }
    final serverRow = _ServerRow(
      controller: c,
      palette: p,
      showFriends: showFriends,
      onShowFriends: () => setState(() => _showFriends = true),
      onSelectServer: _openServer,
    );

    return ListenableBuilder(
      listenable: _directMessages,
      builder: (context, _) => widget.compact
          ? _buildCompact(
              context,
              c,
              p,
              serverRow,
              server,
              channel,
              showFriends,
            )
          : _buildWide(context, c, p, serverRow, server, channel, showFriends),
    );
  }

  Widget _buildWide(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
    Widget serverRow,
    SpyJamServerDto? server,
    SpyJamChannelDto? channel,
    bool showFriends,
  ) {
    return LayoutBuilder(
      builder: (context, box) {
        // Cửa sổ hẹp thì nhường chỗ cho đoạn chat, bấm nút mới hiện thành viên.
        final showMembers = _showMembers ?? box.maxWidth >= 1040;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SidePanel(
              controller: c,
              palette: p,
              serverRow: serverRow,
              onOpenVoiceRoom: _openCurrentRoom,
              body: showFriends || server == null
                  ? _DmList(
                      controller: c,
                      palette: p,
                      messages: _directMessages,
                    )
                  : _ChannelList(
                      controller: c,
                      palette: p,
                      server: server,
                      screenSharing: c.screenSharing,
                      onSelectTextChannel: _openTextChannel,
                      onSelectVoiceChannel: _openVoiceRoom,
                      onOpenSettings: () => showSpyJamServerSettingsDialog(
                        context,
                        c,
                        serverId: server.id,
                      ),
                    ),
            ),
            if (showFriends || server == null)
              Expanded(
                child: _FriendsView(
                  controller: c,
                  palette: p,
                  messages: _directMessages,
                  onOpenServer: _openServer,
                ),
              )
            else ...[
              Expanded(
                child: _buildChatPane(
                  context,
                  c,
                  p,
                  server,
                  channel,
                  showMembers,
                ),
              ),
              if (showMembers) ...[
                const SizedBox(width: 12),
                VerticalDivider(width: 1, color: p.borderStrong),
                _buildMembers(c, p),
              ],
            ],
          ],
        );
      },
    );
  }

  /// Bản điện thoại: mọi thứ trong bảng bên trái chuyển thành các hàng ngang.
  Widget _buildCompact(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
    Widget serverRow,
    SpyJamServerDto? server,
    SpyJamChannelDto? channel,
    bool showFriends,
  ) {
    final chatting = showFriends && _directMessages.activeFriend != null;
    return Column(
      children: [
        if (!chatting)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: serverRow,
          ),
        if (c.inVoiceCall)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _ConnectedVoiceCard(
              controller: c,
              palette: p,
              onOpen: _openCurrentRoom,
            ),
          ),
        if (showFriends || server == null)
          Expanded(
            child: _FriendsView(
              controller: c,
              palette: p,
              messages: _directMessages,
              onOpenServer: _openServer,
              compact: true,
            ),
          )
        else ...[
          _CompactServerHeader(
            controller: c,
            palette: p,
            server: server,
            onSelectTextChannel: _openTextChannel,
            onSelectVoiceChannel: _openVoiceRoom,
            onShowMembers: () => showModalBottomSheet<void>(
              context: context,
              backgroundColor: p.dialogSurface,
              showDragHandle: true,
              builder: (sheet) => ListenableBuilder(
                listenable: c,
                builder: (_, _) => Center(
                  child: _buildMembers(
                    c,
                    p,
                    beforeMessage: () => Navigator.pop(sheet),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: _buildChatPane(context, c, p, server, channel, false),
          ),
        ],
      ],
    );
  }

  void _openTextChannel(String id) {
    widget.controller.setListeningRoomOpen(false);
    widget.controller.selectChannel(id);
  }

  /// Mở phòng đang nghe từ thẻ cuộc gọi.
  void _openCurrentRoom(String name) {
    if (name.startsWith('DM · ')) return _openVoiceRoom(name);
    setState(() => _showFriends = false);
    unawaited(widget.controller.openCurrentListeningRoom());
  }

  void _openVoiceRoom(String name) {
    // Cuộc gọi riêng nằm trong đoạn chat với người đó.
    final friend = name.startsWith('DM · ') ? name.substring(5) : null;
    setState(() => _showFriends = friend != null);
    if (friend != null) _directMessages.open(friend);
    widget.controller
      ..joinVoiceRoom(name)
      ..setListeningRoomOpen(friend == null);
  }

  Widget _buildMembers(
    FerrumController c,
    SpyPalette p, {
    VoidCallback? beforeMessage,
  }) {
    return _MemberSidebar(
      controller: c,
      palette: p,
      onMessageMember: (name) {
        beforeMessage?.call();
        setState(() => _showFriends = true);
        _directMessages.open(name);
      },
    );
  }

  Widget _buildChatPane(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
    SpyJamServerDto server,
    SpyJamChannelDto? channel,
    bool showMembers, {
    bool compact = false,
  }) {
    return _ChatPane(
      controller: c,
      palette: p,
      serverName: server.name,
      channel: channel,
      msgCtrl: _msgCtrl,
      replyingTo: _replyingTo,
      showMembers: showMembers,
      editing: _editing,
      onReply: _reply,
      onEdit: _startEditing,
      onCancelEdit: _stopEditing,
      onCancelReply: () => setState(() => _replyingTo = null),
      onSend: _send,
      onToggleMembers: () => setState(() => _showMembers = !showMembers),
      compact: compact || widget.compact,
      onUnavailable: (msg) => _notAvailable(context, msg),
    );
  }

  Widget _buildRoom(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
    SpyJamServerDto server,
    SpyJamChannelDto? channel,
  ) {
    return _ListeningRoom(
      controller: c,
      palette: p,
      serverName: server.name,
      compact: widget.compact,
      chat: _buildChatPane(
        context,
        c,
        p,
        server,
        channel,
        false,
        compact: true,
      ),
      watchPartyOpen: _watchPartyOpen,
      screenSharing: c.screenSharing,
      deafened: c.voiceDeafened,
      cameraOn: c.cameraEnabled,
      onToggleWatchParty: () =>
          setState(() => _watchPartyOpen = !_watchPartyOpen),
      onToggleScreenShare: () => _toggleScreenShare(context, c, p),
      onToggleDeafen: c.toggleVoiceDeafened,
      onToggleCamera: c.toggleCamera,
      onMinimize: () => c.setListeningRoomOpen(false),
      onLeave: () {
        setState(() {
          _watchPartyOpen = false;
        });
        c
          ..setListeningRoomOpen(false)
          ..toggleVoiceCall();
      },
    );
  }
}
