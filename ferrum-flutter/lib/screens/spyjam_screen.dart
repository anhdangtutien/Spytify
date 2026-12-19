import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart';
import 'package:webview_windows/webview_windows.dart';

Tooltip spyJamGlassTooltip({
  required SpyPalette palette,
  required String message,
  required Widget child,
  String? hint,
}) {
  final light = palette.isLight;
  final baseStyle = TextStyle(
    fontSize: 11.5,
    height: 1.35,
    fontWeight: FontWeight.w600,
    color: light ? const Color(0xFF0F172A) : const Color(0xFFF4F4F5),
  );
  final hintStyle = baseStyle.copyWith(
    fontSize: 10.5,
    fontWeight: FontWeight.w400,
    color: light ? const Color(0xFF64748B) : const Color(0xFFA1A1AA),
  );
  return Tooltip(
    richMessage: hint == null
        ? TextSpan(text: message, style: baseStyle)
        : TextSpan(
            children: [
              TextSpan(text: message, style: baseStyle),
              TextSpan(text: '\n$hint', style: hintStyle),
            ],
          ),
    waitDuration: const Duration(milliseconds: 160),
    showDuration: const Duration(seconds: 10),
    preferBelow: false,
    verticalOffset: 12,
    margin: const EdgeInsets.symmetric(horizontal: 10),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: palette.isGlass
          ? (light ? const Color(0xF2F8FBFF) : const Color(0xED0E0E14))
          : (light ? const Color(0xFFF8FAFC) : const Color(0xFF16161D)),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: light ? const Color(0x330F172A) : const Color(0x33FFFFFF),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: light ? 0.16 : 0.5),
          blurRadius: 28,
          offset: const Offset(0, 12),
        ),
      ],
    ),
    child: child,
  );
}

class SpyJamScreen extends StatefulWidget {
  const SpyJamScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpyJamScreen> createState() => _SpyJamScreenState();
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
    if (widget.controller.spyServers.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.controller.loadSpyJam();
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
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
                      onSelectTextChannel: (id) {
                        setState(() => _viewingVoiceStage = false);
                        c.selectChannel(id);
                      },
                      onSelectVoiceChannel: (name) {
                        if (!c.inVoiceCall || c.voiceRoomName != name) {
                          c.toggleVoiceCall(roomName: name);
                        }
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
                        onToggleScreenShare: () =>
                            setState(() => _screenSharing = !_screenSharing),
                        onToggleDeafen: () =>
                            setState(() => _deafened = !_deafened),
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

class _ServerRail extends StatelessWidget {
  const _ServerRail({
    required this.controller,
    required this.palette,
    required this.showFriends,
    required this.onToggleFriends,
    required this.onSelectServer,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool showFriends;
  final VoidCallback onToggleFriends;
  final ValueChanged<String> onSelectServer;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final glass = p.isGlass;
    return SizedBox(
      width: 72,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 68),
        child: Container(
          decoration: BoxDecoration(
            color: glass
                ? null
                : (p.isLight
                      ? p.surface.withValues(alpha: 0.75)
                      : const Color(0xFF080808)),
            gradient: glass
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: p.isLight
                        ? const [Color(0xF2FFFFFF), Color(0xD9F4F7FF)]
                        : const [Color(0xF214141C), Color(0xE60A0A0F)],
                  )
                : null,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: glass
                  ? (p.isLight ? Colors.white : const Color(0x33FFFFFF))
                  : p.border,
            ),
            boxShadow: glass
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.38),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : null,
          ),
          child: Column(
            children: [
              SizedBox(
                height: 54,
                width: double.infinity,
                child: Center(
                  child: spyJamGlassTooltip(
                    palette: p,
                    message:
                        'Spy Jam - Bạn bè & Tin nhắn trực tiếp (Friends & DMs)',
                    hint: 'Bạn bè & tin nhắn trực tiếp',
                    child: InkWell(
                      key: const ValueKey('spyjam-toggle-friends'),
                      onTap: onToggleFriends,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: showFriends
                              ? p.accent.withValues(alpha: 0.16)
                              : p.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: showFriends ? p.accent : p.border,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: SpyIcon(
                          'spytify_mark',
                          size: 22,
                          color: showFriends ? p.accent : p.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Container(width: 28, height: 1, color: p.border),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    for (final srv in c.spyServers)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _ServerButton(
                          controller: c,
                          palette: p,
                          server: srv,
                          showFriends: showFriends,
                          onSelect: () => onSelectServer(srv.id),
                        ),
                      ),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: Center(
                        child: spyJamGlassTooltip(
                          palette: p,
                          message: 'Tạo Server Spy Jam mới',
                          hint: 'Chuột phải để tùy chọn',
                          child: InkWell(
                            key: const ValueKey('spyjam-create-server'),
                            onTap: () {
                              showCreateSpyJamServerDialog(context, c, p);
                            },
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: p.surfaceElevated,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: p.border),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.add_rounded,
                                size: 20,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerButton extends StatefulWidget {
  const _ServerButton({
    required this.controller,
    required this.palette,
    required this.server,
    required this.showFriends,
    required this.onSelect,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto server;
  final bool showFriends;
  final VoidCallback onSelect;

  @override
  State<_ServerButton> createState() => _ServerButtonState();
}

class _ServerButtonState extends State<_ServerButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final server = widget.server;
    final active =
        !widget.showFriends && server.id == widget.controller.activeServerId;
    final hovered = _hovered;
    final hasR2Icon =
        server.iconUrl != null &&
        (server.iconUrl!.startsWith('http://') ||
            server.iconUrl!.startsWith('https://'));
    return spyJamGlassTooltip(
      palette: p,
      message: server.name,
      hint: 'Chuột phải để tắt tiếng / tùy chọn',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect,
          child: SizedBox(
            height: 44,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 0,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    width: 3.5,
                    height: active ? 26 : (hovered ? 14 : 0),
                    decoration: BoxDecoration(
                      color: active || hovered ? p.accent : Colors.transparent,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(4),
                      ),
                      boxShadow: active || hovered
                          ? [
                              BoxShadow(
                                color: p.accent.withValues(alpha: 0.5),
                                blurRadius: 6,
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
                AnimatedScale(
                  scale: hovered && !active ? 1.06 : 1.0,
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: active
                          ? p.accent.withValues(alpha: 0.16)
                          : (hovered
                                ? p.accent.withValues(alpha: 0.10)
                                : p.surfaceElevated),
                      borderRadius: BorderRadius.circular(
                        active || hovered ? 12 : 20,
                      ),
                      border: Border.all(
                        color: active
                            ? p.accent
                            : (hovered
                                  ? p.accent.withValues(alpha: 0.55)
                                  : p.border),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: hasR2Icon
                        ? Image.network(
                            server.iconUrl!,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, _, _) => Text(
                              server.iconText,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: active || hovered
                                    ? p.accent
                                    : p.textPrimary,
                              ),
                            ),
                          )
                        : Text(
                            server.iconText,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: active || hovered
                                  ? p.accent
                                  : p.textPrimary,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelSidebar extends StatelessWidget {
  const _ChannelSidebar({
    required this.controller,
    required this.palette,
    required this.server,
    required this.onSelectTextChannel,
    required this.onSelectVoiceChannel,
    required this.onUnavailable,
    required this.onOpenSettings,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto? server;
  final ValueChanged<String> onSelectTextChannel;
  final ValueChanged<String> onSelectVoiceChannel;
  final ValueChanged<String> onUnavailable;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final textChannels = c.spyChannels
        .where((ch) => ch.kind != 'voice')
        .toList();
    final voiceChannels = c.spyChannels
        .where((ch) => ch.kind == 'voice')
        .toList();
    final description =
        (server != null &&
            (c.spyServerDescriptions[server!.id]?.isNotEmpty ?? false))
        ? c.spyServerDescriptions[server!.id]!
        : ((server?.description?.isNotEmpty ?? false)
              ? server!.description!
              : 'Cùng nhau nghe nhạc và trò chuyện.');

    return ClipRRect(
      borderRadius: const BorderRadius.only(topLeft: Radius.circular(16)),
      child: Container(
        width: 224,
        decoration: BoxDecoration(
          color: p.isGlass
              ? p.surface.withValues(alpha: 0.55)
              : (p.isLight
                    ? p.surface.withValues(alpha: 0.55)
                    : const Color(0xFF080808)),
          border: Border(right: BorderSide(color: p.border)),
        ),
        child: Column(
          children: [
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          server?.name ?? 'Spy Jam',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  _MiniIcon(
                    palette: p,
                    icon: Icons.person_add_alt_1_rounded,
                    tooltip: 'Mời vào server',
                    onTap: () => showSpyJamInviteDialog(
                      context,
                      c,
                      p,
                      isVoice: false,
                      channelName: server?.name ?? 'Spy Jam',
                    ),
                  ),
                  _MiniIcon(
                    palette: p,
                    icon: Icons.settings_outlined,
                    tooltip: 'Cài đặt máy chủ & Quản lý thành viên',
                    onTap: onOpenSettings,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 68),
                children: [
                  _ChannelGroupHeader(
                    palette: p,
                    label: 'KÊNH TRÒ CHUYỆN',
                    onAdd: () =>
                        _showCreateChannelDialog(context, c, p, kind: 'text'),
                    addTooltip: 'Thêm kênh chat mới',
                  ),
                  for (final ch in textChannels)
                    _ChannelRow(
                      palette: p,
                      name: ch.name,
                      icon: Icons.tag_rounded,
                      selected: ch.id == c.activeChannelId,
                      onTap: () => onSelectTextChannel(ch.id),
                    ),
                  const SizedBox(height: 16),
                  _ChannelGroupHeader(
                    palette: p,
                    label: 'KÊNH ĐÀM THOẠI',
                    onAdd: () =>
                        _showCreateChannelDialog(context, c, p, kind: 'voice'),
                    addTooltip: 'Thêm phòng thoại mới',
                  ),
                  for (final ch in voiceChannels) ...[
                    _ChannelRow(
                      palette: p,
                      name: ch.name,
                      icon: Icons.volume_up_rounded,
                      selected: c.inVoiceCall && c.voiceRoomName == ch.name,
                      activeDot: c.inVoiceCall && c.voiceRoomName == ch.name,
                      onTap: () => onSelectVoiceChannel(ch.name),
                    ),
                    if (c.inVoiceCall && c.voiceRoomName == ch.name)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 2, 8, 6),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 8,
                              backgroundColor: p.accent.withValues(alpha: 0.2),
                              child: Text(
                                (c.authSession.displayName.trim().isNotEmpty
                                        ? c.authSession.displayName.trim()
                                        : 'Minh Anh')
                                    .substring(0, 1)
                                    .toUpperCase(),
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${c.authSession.displayName.trim().isNotEmpty ? c.authSession.displayName.trim() : 'Minh Anh'} (Bạn)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
            if (c.inVoiceCall)
              Container(
                margin: const EdgeInsets.fromLTRB(8, 0, 8, 68),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.isLight ? p.surface : const Color(0xFF101016),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.signal_cellular_alt_rounded,
                          size: 14,
                          color: p.success,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'ĐÃ NỐI THOẠI',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '18ms',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                c.voiceRoomName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: () => c.toggleVoiceCall(),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: p.danger.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: p.danger.withValues(alpha: 0.4),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.call_end_rounded,
                              size: 14,
                              color: p.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: c.toggleMicMute,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              minimumSize: Size.zero,
                              side: BorderSide(color: p.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Icon(
                              c.micMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_none_rounded,
                              size: 15,
                              color: c.micMuted ? p.danger : p.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                showVoiceVideoSettingsDialog(context, c, p),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              minimumSize: Size.zero,
                              side: BorderSide(color: p.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Icon(
                              Icons.headphones_rounded,
                              size: 15,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                showVoiceVideoSettingsDialog(context, c, p),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              minimumSize: Size.zero,
                              side: BorderSide(color: p.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Icon(
                              Icons.settings_outlined,
                              size: 15,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChannelGroupHeader extends StatelessWidget {
  const _ChannelGroupHeader({
    required this.palette,
    required this.label,
    required this.onAdd,
    required this.addTooltip,
  });

  final SpyPalette palette;
  final String label;
  final VoidCallback onAdd;
  final String addTooltip;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 0, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: palette.textMuted,
              ),
            ),
          ),
          SizedBox(
            width: 20,
            height: 20,
            child: IconButton(
              tooltip: addTooltip,
              padding: EdgeInsets.zero,
              iconSize: 13,
              color: palette.textMuted,
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({
    required this.palette,
    required this.name,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.activeDot = false,
  });

  final SpyPalette palette;
  final String name;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool activeDot;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? (p.isLight ? p.surfaceElevated : const Color(0xFF151520))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(icon, size: 13, color: activeDot ? p.success : p.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? p.textPrimary : p.textSecondary,
                ),
              ),
            ),
            if (activeDot)
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: p.success,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChatPane extends StatelessWidget {
  const _ChatPane({
    required this.controller,
    required this.palette,
    required this.serverName,
    required this.channel,
    required this.msgCtrl,
    required this.replyingTo,
    required this.showMembers,
    required this.viewingVoiceStage,
    required this.watchPartyOpen,
    required this.screenSharing,
    required this.deafened,
    required this.cameraOn,
    required this.onReply,
    required this.onCancelReply,
    required this.onSend,
    required this.onToggleMembers,
    required this.onToggleWatchParty,
    required this.onToggleScreenShare,
    required this.onToggleDeafen,
    required this.onToggleCamera,
    required this.onOpenVoiceStage,
    required this.onMinimizeVoiceStage,
    required this.onUnavailable,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String serverName;
  final SpyJamChannelDto? channel;
  final TextEditingController msgCtrl;
  final SpyJamMessageDto? replyingTo;
  final bool showMembers;
  final bool viewingVoiceStage;
  final bool watchPartyOpen;
  final bool screenSharing;
  final bool deafened;
  final bool cameraOn;
  final ValueChanged<SpyJamMessageDto> onReply;
  final VoidCallback onCancelReply;
  final Future<void> Function() onSend;
  final VoidCallback onToggleMembers;
  final VoidCallback onToggleWatchParty;
  final VoidCallback onToggleScreenShare;
  final VoidCallback onToggleDeafen;
  final VoidCallback onToggleCamera;
  final VoidCallback onOpenVoiceStage;
  final VoidCallback onMinimizeVoiceStage;
  final ValueChanged<String> onUnavailable;

  Future<void> _showComposerPlusMenu(
    BuildContext buttonContext,
    SpyPalette p,
    List<({String value, String label})> items,
    ValueChanged<String> onSelected,
  ) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(buttonContext).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final menuHeight = items.length * 42.0 + 16.0;
    final top = (topLeft.dy - menuHeight - 8).clamp(8.0, overlay.size.height);
    final bottom = (overlay.size.height - topLeft.dy + 8).clamp(
      8.0,
      overlay.size.height,
    );
    final choice = await showMenu<String>(
      context: buttonContext,
      color: p.surface,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.border),
      ),
      position: RelativeRect.fromLTRB(
        topLeft.dx,
        top,
        overlay.size.width - topLeft.dx - 240,
        bottom,
      ),
      items: [
        for (final item in items)
          PopupMenuItem<String>(
            value: item.value,
            height: 40,
            child: Text(
              item.label,
              style: TextStyle(fontSize: 12, color: p.textPrimary),
            ),
          ),
      ],
    );
    if (choice != null) onSelected(choice);
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final name = channel?.name ?? 'general';
    final selfName =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Minh Anh';
    final topic = switch (name) {
      'chào-mừng' => 'Lời cảm ơn chân thành & giới thiệu Cộng đồng Spytify',
      'trò-chuyện-chung' => 'Giao lưu, báo lỗi và đề xuất tính năng mới',
      'chia-sẻ-nhạc' => 'Chia sẻ bài hát và album tâm đắc',
      'chill-chat' => 'Trò chuyện chill cùng nhau',
      'nhạc-hay' => 'Chia sẻ những bản nhạc hay',
      'Phòng Học Tập & Chill' => 'Học tập & thư giãn cùng nhau',
      'Lounge' => 'Giao lưu tự do',
      _ => 'Trò chuyện cùng nhau',
    };

    if (viewingVoiceStage) {
      return Container(
        color: p.isGlass
            ? p.background
            : (p.isLight ? p.background : const Color(0xFF0A0A0D)),
        child: Column(
          children: [
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: p.isGlass
                    ? p.chrome.withValues(alpha: 0.55)
                    : (p.isLight ? p.surface : const Color(0xF20E0E0E)),
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.volume_up_rounded,
                    size: 16,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    c.voiceRoomName,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('|', style: TextStyle(color: p.textMuted)),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Phòng thoại chung của $serverName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.edit_outlined, size: 13, color: p.textMuted),
                  const Spacer(),
                  _MiniIcon(
                    palette: p,
                    icon: Icons.people_alt_rounded,
                    tooltip: 'Danh sách thành viên (Discord)',
                    selected: showMembers,
                    onTap: onToggleMembers,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  Center(
                    child: watchPartyOpen
                        ? _WatchPartyPlayerCard(
                            controller: c,
                            palette: p,
                            onClose: onToggleWatchParty,
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(28, 20, 28, 92),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: AspectRatio(
                                aspectRatio: 16 / 9,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: p.isLight
                                        ? p.surface
                                        : const Color(0xFF20222A),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: c.micMuted
                                          ? p.border
                                          : p.accent.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Stack(
                                    children: [
                                      Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            CircleAvatar(
                                              radius: 44,
                                              backgroundColor: p.accent
                                                  .withValues(alpha: 0.22),
                                              child: Text(
                                                selfName
                                                    .substring(0, 1)
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 30,
                                                  fontWeight: FontWeight.w800,
                                                  color: p.accent,
                                                ),
                                              ),
                                            ),
                                            if (screenSharing) ...[
                                              const SizedBox(height: 10),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: p.danger.withValues(
                                                    alpha: 0.2,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Text(
                                                  'LIVE · Đang chia sẻ màn hình',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: p.danger,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      Positioned(
                                        left: 12,
                                        bottom: 12,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: 0.65,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '$selfName (Bạn)',
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                              if (c.micMuted) ...[
                                                const SizedBox(width: 6),
                                                Icon(
                                                  Icons.mic_off_rounded,
                                                  size: 12,
                                                  color: p.danger,
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 22,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.isLight
                              ? p.surface
                              : const Color(0xFF16161C),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: p.border),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: c.micMuted ? 'Bật mic' : 'Tắt mic',
                              icon: c.micMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_none_rounded,
                              active: c.micMuted,
                              danger: c.micMuted,
                              onTap: c.toggleMicMute,
                            ),
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: deafened ? 'Bật loa' : 'Tắt tai nghe',
                              icon: deafened
                                  ? Icons.headset_off_rounded
                                  : Icons.headphones_rounded,
                              active: deafened,
                              onTap: onToggleDeafen,
                            ),
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: cameraOn ? 'Tắt camera' : 'Bật camera',
                              icon: cameraOn
                                  ? Icons.videocam_rounded
                                  : Icons.videocam_off_outlined,
                              active: cameraOn,
                              onTap: onToggleCamera,
                            ),
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: 'Chia sẻ màn hình',
                              icon: Icons.desktop_windows_outlined,
                              active: screenSharing,
                              onTap: onToggleScreenShare,
                            ),
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: 'Xem YouTube cùng nhau (Watch Party)',
                              icon: Icons.tv_rounded,
                              active: watchPartyOpen,
                              onTap: onToggleWatchParty,
                            ),
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: 'Cài đặt Thoại & Video',
                              icon: Icons.tune_rounded,
                              onTap: () =>
                                  showVoiceVideoSettingsDialog(context, c, p),
                            ),
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: 'Mời vào phòng thoại',
                              icon: Icons.person_add_outlined,
                              onTap: () => showSpyJamInviteDialog(
                                context,
                                c,
                                p,
                                isVoice: true,
                                channelName: c.voiceRoomName,
                              ),
                            ),
                            const SizedBox(width: 2),
                            FilledButton.icon(
                              onPressed: () {
                                c.toggleVoiceCall();
                                onMinimizeVoiceStage();
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: p.danger,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                minimumSize: Size.zero,
                              ),
                              icon: const Icon(
                                Icons.call_end_rounded,
                                size: 15,
                              ),
                              label: const Text(
                                'Rời phòng',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            _VoiceDockCircle(
                              palette: p,
                              tooltip: 'Thu nhỏ về kênh chat',
                              icon: Icons.keyboard_arrow_down_rounded,
                              onTap: onMinimizeVoiceStage,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      color: p.isGlass
          ? p.background
          : (p.isLight ? p.background : const Color(0xFF0A0A0F)),
      child: Column(
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: p.isGlass
                  ? p.chrome.withValues(alpha: 0.55)
                  : (p.isLight ? p.surface : const Color(0xF20E0E0E)),
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Row(
              children: [
                Text(
                  '# $name',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Text('|', style: TextStyle(color: p.textMuted)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ),
                _MiniIcon(
                  palette: p,
                  icon: Icons.push_pin_outlined,
                  tooltip: 'Tin nhắn đã ghim',
                  onTap: () => onUnavailable('Chưa có tin nhắn nào được ghim.'),
                ),
                const SizedBox(width: 6),
                _MiniIcon(
                  palette: p,
                  icon: Icons.people_alt_rounded,
                  tooltip: 'Danh sách thành viên (Discord)',
                  selected: showMembers,
                  onTap: onToggleMembers,
                ),
              ],
            ),
          ),
          Expanded(
            child: c.spyMessages.isEmpty
                ? Center(
                    child: Text(
                      c.spyServers.isEmpty
                          ? 'Chưa có máy chủ Spy Jam nào từ Supabase. Đăng nhập hoặc bấm "+" để tạo máy chủ.'
                          : 'Chưa có tin nhắn nào trong kênh này.',
                      style: TextStyle(fontSize: 13, color: p.textSecondary),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: c.spyMessages.length,
                    itemBuilder: (context, idx) {
                      final m = c.spyMessages[idx];
                      return _MessageTile(
                        message: m,
                        palette: p,
                        onReply: () => onReply(m),
                      );
                    },
                  ),
          ),
          if (c.inVoiceCall)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: p.surfaceElevated.withValues(alpha: 0.45),
                border: Border(
                  top: BorderSide(color: p.border),
                  bottom: BorderSide(color: p.border),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.volume_up_rounded, size: 15, color: p.success),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đang ở phòng thoại: ${c.voiceRoomName}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: onOpenVoiceStage,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.accent,
                      side: BorderSide(color: p.accent.withValues(alpha: 0.45)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                    ),
                    child: const Text(
                      'Mở phòng thoại',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => c.toggleVoiceCall(),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.danger,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                    ),
                    child: const Text(
                      'Rời phòng',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          if (replyingTo != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              color: p.surfaceElevated,
              child: Row(
                children: [
                  Icon(Icons.reply_rounded, size: 15, color: p.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Đang trả lời ${replyingTo!.senderName}: ${replyingTo!.body}',
                      style: TextStyle(fontSize: 11, color: p.textSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: onCancelReply,
                    iconSize: 14,
                    constraints: const BoxConstraints(
                      minWidth: 24,
                      minHeight: 24,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.close_rounded, color: p.textMuted),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: p.isLight ? p.surface : const Color(0xFF0D0D12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Builder(
                    builder: (btnCtx) => IconButton(
                      tooltip: 'Đính kèm & Chia sẻ',
                      onPressed: () => _showComposerPlusMenu(
                        btnCtx,
                        p,
                        const [
                          (value: 'file', label: 'Tải Lên Tệp'),
                          (value: 'image', label: 'Tải Lên Ảnh'),
                          (value: 'album', label: 'Chia sẻ Album'),
                          (
                            value: 'track',
                            label: 'Đính kèm bài hát bạn đang nghe',
                          ),
                        ],
                        (choice) async {
                          if (choice == 'track') {
                            if (c.snapshot.hasTrack) {
                              msgCtrl.text =
                                  '🎵 Đang nghe: ${c.snapshot.title} — ${c.snapshot.artist}';
                            } else {
                              onUnavailable(
                                'Chưa có bài hát đang phát để đính kèm.',
                              );
                            }
                          } else if (choice == 'album') {
                            await _showShareAlbumPicker(
                              context,
                              c,
                              p,
                              onPick: (alb) => c.sendSpyJamMessage(
                                'Đã chia sẻ album ${alb.name}',
                                sharedAlbumTitle: alb.name,
                                sharedAlbumCount: alb.trackCount,
                              ),
                            );
                          } else if (choice == 'image') {
                            final path = await Win32Bridge.pickImageFile();
                            if (path != null && path.isNotEmpty) {
                              final nameOnly = path
                                  .split(RegExp(r'[/\\]'))
                                  .last;
                              final scope = c.activeChannelId ?? 'chat';
                              final cdnUrl = await c.uploadImageToR2(
                                folder: 'chat',
                                scope: scope,
                                filePath: path,
                              );
                              msgCtrl.text = cdnUrl != null
                                  ? '🖼️ $cdnUrl'
                                  : '🖼️ [Ảnh] $nameOnly';
                            }
                          } else if (choice == 'file') {
                            final path = await Win32Bridge.pickAudioFile();
                            if (path != null && path.isNotEmpty) {
                              final nameOnly = path
                                  .split(RegExp(r'[/\\]'))
                                  .last;
                              final scope = c.activeChannelId ?? 'chat';
                              final cdnUrl = await c.uploadFileToR2(
                                scope: scope,
                                filePath: path,
                              );
                              msgCtrl.text = cdnUrl != null
                                  ? '📎 $nameOnly — $cdnUrl'
                                  : '📎 [Tệp âm thanh] $nameOnly';
                            }
                          }
                        },
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        Icons.add_rounded,
                        size: 18,
                        color: p.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: msgCtrl,
                      onSubmitted: (_) => onSend(),
                      style: TextStyle(fontSize: 13, color: p.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Nhắn #$name',
                        hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Gửi tin nhắn',
                    onPressed: onSend,
                    iconSize: 18,
                    color: p.accent,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    required this.message,
    required this.palette,
    required this.onReply,
  });

  final SpyJamMessageDto message;
  final SpyPalette palette;
  final VoidCallback onReply;

  String _initial(String name) {
    final t = name.trim();
    return t.isEmpty ? '?' : t.substring(0, 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final handle = message.senderName.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      '',
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          spyJamGlassTooltip(
            palette: p,
            message: message.senderName,
            hint: '@$handle • Thành viên SpyJam',
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: p.accent.withValues(alpha: 0.125),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              alignment: Alignment.center,
              child: Text(
                _initial(message.senderName),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.accent,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    spyJamGlassTooltip(
                      palette: p,
                      message: message.senderName,
                      hint: '@$handle • Thành viên SpyJam',
                      child: Text(
                        message.senderName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      message.createdAt,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                    const Spacer(),
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: IconButton(
                        tooltip: 'Trả lời',
                        onPressed: onReply,
                        padding: EdgeInsets.zero,
                        iconSize: 13,
                        color: p.textMuted,
                        icon: const Icon(Icons.reply_rounded),
                      ),
                    ),
                  ],
                ),
                if (message.replyPreview != null &&
                    message.replyPreview!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.reply_rounded, size: 12, color: p.textMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            message.replyPreview!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  message.body,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: p.textPrimary.withValues(alpha: 0.88),
                  ),
                ),
                Builder(
                  builder: (context) {
                    var img =
                        (message.imageUrl != null &&
                            (message.imageUrl!.startsWith('http://') ||
                                message.imageUrl!.startsWith('https://')))
                        ? message.imageUrl
                        : null;
                    if (img == null && message.body.startsWith('🖼️ ')) {
                      final candidate = message.body.substring(3).trim();
                      if (candidate.startsWith('http://') ||
                          candidate.startsWith('https://')) {
                        img = candidate;
                      }
                    }
                    if (img == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 360,
                          maxHeight: 240,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            img,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (message.sharedAlbumTitle != null &&
                    message.sharedAlbumTitle!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.album_rounded, size: 16, color: p.accent),
                        const SizedBox(width: 8),
                        Text(
                          '${message.sharedAlbumTitle} (${message.sharedAlbumCount} bài)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (message.reactions.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: message.reactions
                        .map(
                          (r) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: p.isLight
                                  ? p.surfaceElevated
                                  : const Color(0x26FFFFFF),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              r,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberSidebar extends StatelessWidget {
  const _MemberSidebar({
    required this.controller,
    required this.palette,
    required this.serverName,
    required this.onClose,
    this.onMessageMember,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String serverName;
  final VoidCallback onClose;
  final ValueChanged<String>? onMessageMember;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final names = <String>[];
    for (final m in c.spyMessages) {
      final n = m.senderName.trim();
      if (n.isEmpty) continue;
      if (!names.any((e) => e.toLowerCase() == n.toLowerCase())) {
        names.add(n);
      }
    }
    final selfName =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Minh Anh';
    if (!names.any((e) => e.toLowerCase() == selfName.toLowerCase())) {
      names.insert(0, selfName);
    }
    final others = names
        .where((n) => n.toLowerCase() != selfName.toLowerCase())
        .toList();
    final total = names.length + 1; // + bot

    return Container(
      width: 224,
      decoration: BoxDecoration(
        color: p.isGlass
            ? p.surface.withValues(alpha: 0.42)
            : (p.isLight
                  ? p.surface.withValues(alpha: 0.55)
                  : const Color(0xFF0B0B0B)),
        border: Border(left: BorderSide(color: p.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'THÀNH VIÊN — $total',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        serverName,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 24,
                  height: 24,
                  child: IconButton(
                    tooltip: 'Đóng danh sách thành viên',
                    onPressed: onClose,
                    padding: EdgeInsets.zero,
                    iconSize: 14,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 76),
              children: [
                _memberSectionTitle(p, 'BOT PHÁT NHẠC — 1'),
                _memberRow(
                  context,
                  p,
                  icon: Icons.music_note_rounded,
                  name: 'Rhythm',
                  subtitle: 'Sẵn sàng nhận lệ',
                  isBot: true,
                ),
                const SizedBox(height: 14),
                _memberSectionTitle(p, 'TRỰC TUYẾN — 1'),
                _memberRow(
                  context,
                  p,
                  initial: selfName,
                  name: selfName,
                  subtitle: 'chủ',
                  online: true,
                ),
                if (others.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _memberSectionTitle(p, 'NGOẠI TUYẾN — ${others.length}'),
                  for (final name in others)
                    _memberRow(context, p, initial: name, name: name),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _memberSectionTitle(SpyPalette p, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: p.textMuted,
        ),
      ),
    );
  }

  Widget _memberRow(
    BuildContext context,
    SpyPalette p, {
    String? initial,
    IconData? icon,
    required String name,
    String? subtitle,
    bool online = false,
    bool isBot = false,
  }) {
    final handle = name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final rowBody = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isBot
                  ? p.accent.withValues(alpha: 0.18)
                  : p.surfaceElevated,
              border: Border.all(color: p.border),
            ),
            alignment: Alignment.center,
            child: icon != null
                ? Icon(icon, size: 15, color: p.accent)
                : Text(
                    (initial ?? name).isEmpty
                        ? '?'
                        : (initial ?? name).substring(0, 1).toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: online ? p.accent : p.textSecondary,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 10.5, color: p.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return spyJamGlassTooltip(
      palette: p,
      message: name,
      hint: isBot
          ? (subtitle ?? 'Bot phát nhạc')
          : '@$handle • ${subtitle ?? (online ? 'Trực tuyến' : 'Ngoại tuyến')}',
      child: isBot
          ? rowBody
          : InkWell(
              onTap: () => showMemberProfileDialog(
                context,
                controller,
                p,
                name: name,
                handle: handle,
                role: subtitle == 'chủ' ? 'Chủ' : 'Thành viên',
                onMessage: () => onMessageMember?.call(name),
              ),
              borderRadius: BorderRadius.circular(8),
              child: rowBody,
            ),
    );
  }
}

class _VoiceProfileCard extends StatelessWidget {
  const _VoiceProfileCard({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  Widget _buildDockAvatar(FerrumController c, SpyPalette p, String name) {
    final fallback = Text(
      name.substring(0, 1).toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: p.accent,
      ),
    );
    final avatar = c.profileAvatarPath?.trim();
    if (avatar != null && avatar.isNotEmpty) {
      if (avatar.startsWith('http://') || avatar.startsWith('https://')) {
        return ClipOval(
          child: Image.network(
            avatar,
            width: 34,
            height: 34,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      }
      final file = File(avatar);
      if (file.existsSync()) {
        return ClipOval(
          child: Image.file(
            file,
            width: 34,
            height: 34,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      }
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final name =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Minh Anh';
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.isLight ? p.surface : const Color(0xE60E0E0E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.125),
                  shape: BoxShape.circle,
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: _buildDockAvatar(c, p, name),
              ),
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    shape: BoxShape.circle,
                    border: Border.all(color: p.sidebarBg, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  'Just vibing',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 28,
            height: 28,
            child: IconButton(
              tooltip: c.micMuted ? 'Bật Mic' : 'Tắt Mic',
              onPressed: c.toggleMicMute,
              padding: EdgeInsets.zero,
              iconSize: 16,
              color: c.micMuted ? p.danger : p.textMuted,
              icon: Icon(
                c.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
              ),
            ),
          ),
          SizedBox(
            width: 28,
            height: 28,
            child: IconButton(
              tooltip: 'Bật/Tắt Loa',
              onPressed: () => c.toggleVoiceCall(),
              padding: EdgeInsets.zero,
              iconSize: 16,
              color: c.inVoiceCall ? p.success : p.textMuted,
              icon: Icon(
                c.inVoiceCall
                    ? Icons.headset_rounded
                    : Icons.headset_mic_rounded,
              ),
            ),
          ),
          SizedBox(
            width: 28,
            height: 28,
            child: IconButton(
              tooltip: 'Cài đặt Thoại & Video',
              onPressed: () => showVoiceVideoSettingsDialog(context, c, p),
              padding: EdgeInsets.zero,
              iconSize: 16,
              color: p.textMuted,
              icon: const Icon(Icons.settings_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniIcon extends StatelessWidget {
  const _MiniIcon({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
  });

  final SpyPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return spyJamGlassTooltip(
      palette: p,
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: selected ? p.surfaceElevated : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? p.border : Colors.transparent),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 15,
            color: selected ? p.textPrimary : p.textMuted,
          ),
        ),
      ),
    );
  }
}

class _FriendsView extends StatefulWidget {
  const _FriendsView({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_FriendsView> createState() => _FriendsViewState();
}

class _FriendsViewState extends State<_FriendsView> {
  int _filter = 1;
  String _tab = 'Trực tuyến';
  String? _activeDmFriend;
  String _autoDeleteMode = 'Tắt (Giữ vĩnh viễn)';
  final TextEditingController _dmCtrl = TextEditingController();
  final Map<String, List<({String sender, String text, String time})>>
  _dmThreads = {};

  static const _onlineFriends = <({String name, String activity})>[];

  @override
  void dispose() {
    _dmCtrl.dispose();
    super.dispose();
  }

  void _sendDm() {
    final friend = _activeDmFriend;
    final text = _dmCtrl.text.trim();
    if (friend == null || text.isEmpty) return;
    _dmCtrl.clear();
    final now = TimeOfDay.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    setState(() {
      _dmThreads.putIfAbsent(friend, () => []);
      _dmThreads[friend]!.add((sender: 'Bạn', text: text, time: stamp));
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final filters = [
      ('Trực tuyến', Icons.circle, 0),
      ('Tất cả bạn bè', Icons.people_outline_rounded, 0),
      ('Đang theo dõi', Icons.person_add_alt_rounded, 0),
      ('Thêm bạn mới', Icons.person_add_alt_1_rounded, 0),
    ];
    return Row(
      children: [
        Container(
          width: 224,
          decoration: BoxDecoration(
            color: p.isGlass
                ? p.surface.withValues(alpha: 0.55)
                : (p.isLight
                      ? p.surface.withValues(alpha: 0.55)
                      : const Color(0xFF080808)),
            border: Border(right: BorderSide(color: p.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                child: Text(
                  'Bạn bè',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
              for (var i = 0; i < filters.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: InkWell(
                    onTap: () => setState(() => _filter = i),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: _filter == i
                            ? (p.isLight
                                  ? p.surfaceElevated
                                  : const Color(0xFF151520))
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          if (i == 0)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                            )
                          else
                            Icon(filters[i].$2, size: 15, color: p.textMuted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              filters[i].$1,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _filter == i
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: _filter == i
                                    ? p.textPrimary
                                    : p.textSecondary,
                              ),
                            ),
                          ),
                          Text(
                            '${filters[i].$3}',
                            style: TextStyle(fontSize: 10, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'TIN NHẮN TRỰC TIẾP',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: p.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: p.isGlass
                ? p.background
                : (p.isLight ? p.background : const Color(0xFF0A0A0F)),
            child: Column(
              children: [
                Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Bạn bè',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Text(
                                'Bạn bè',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(height: 1, width: 1, color: p.border),
                              const SizedBox(width: 12),
                              for (final tab in [
                                'Trực tuyến',
                                'Tất cả',
                                'Đang theo dõi & Lời mời',
                              ]) ...[
                                InkWell(
                                  onTap: () => setState(() => _tab = tab),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _tab == tab
                                          ? (p.isLight
                                                ? p.surfaceElevated
                                                : const Color(0xFF23232E))
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      tab,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: _tab == tab
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _tab == tab
                                            ? p.textPrimary
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              InkWell(
                                onTap: () => setState(() => _tab = 'Thêm bạn'),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _tab == 'Thêm bạn'
                                        ? (p.isLight
                                              ? p.surfaceElevated
                                              : const Color(0xFF23232E))
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Thêm bạn',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _tab == 'Thêm bạn'
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: _tab == 'Thêm bạn'
                                          ? p.textPrimary
                                          : p.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 190,
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.search_rounded,
                              size: 14,
                              color: p.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Tìm bạn bè...',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _activeDmFriend != null
                            ? _buildDmConversation(p, _activeDmFriend!)
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      14,
                                      16,
                                      10,
                                    ),
                                    child: Text(
                                      _tab == 'Thêm bạn'
                                          ? 'THÊM BẠN BÈ'
                                          : 'BẠN BÈ TRỰC TUYẾN — ${_onlineFriends.length}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.7,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _tab == 'Thêm bạn'
                                        ? Center(
                                            child: Text(
                                              'Nhập tên người dùng để gửi lời mời kết bạn.',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          )
                                        : _onlineFriends.isEmpty
                                        ? Center(
                                            child: Text(
                                              'Chưa có bạn bè nào trực tuyến. Chọn "Thêm bạn" để kết nối bạn bè.',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          )
                                        : ListView.separated(
                                            padding: const EdgeInsets.fromLTRB(
                                              16,
                                              4,
                                              16,
                                              16,
                                            ),
                                            itemCount: _onlineFriends.length,
                                            separatorBuilder: (_, _) =>
                                                const SizedBox(height: 8),
                                            itemBuilder: (context, idx) {
                                              final f = _onlineFriends[idx];
                                              return InkWell(
                                                onTap: () => setState(
                                                  () =>
                                                      _activeDmFriend = f.name,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 10,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: p.surfaceElevated
                                                        .withValues(
                                                          alpha: 0.45,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                    border: Border.all(
                                                      color: p.border,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      CircleAvatar(
                                                        radius: 16,
                                                        backgroundColor: p
                                                            .accent
                                                            .withValues(
                                                              alpha: 0.2,
                                                            ),
                                                        child: Text(
                                                          f.name[0],
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: p.accent,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            Text(
                                                              f.name,
                                                              style: TextStyle(
                                                                fontSize: 12.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: p
                                                                    .textPrimary,
                                                              ),
                                                            ),
                                                            Text(
                                                              f.activity,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 11,
                                                                color:
                                                                    p.textMuted,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      OutlinedButton.icon(
                                                        onPressed: () => setState(
                                                          () =>
                                                              _activeDmFriend =
                                                                  f.name,
                                                        ),
                                                        style: OutlinedButton.styleFrom(
                                                          foregroundColor:
                                                              p.textPrimary,
                                                          side: BorderSide(
                                                            color: p.border,
                                                          ),
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 10,
                                                                vertical: 6,
                                                              ),
                                                          minimumSize:
                                                              Size.zero,
                                                        ),
                                                        icon: const Icon(
                                                          Icons
                                                              .chat_bubble_outline_rounded,
                                                          size: 13,
                                                        ),
                                                        label: const Text(
                                                          'Nhắn tin',
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                  ),
                                ],
                              ),
                      ),
                      Container(
                        width: 224,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                        decoration: BoxDecoration(
                          border: Border(left: BorderSide(color: p.border)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ĐANG HOẠT ĐỘNG',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'Chưa có ai đang hoạt động',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Khi bạn bè nghe nhạc, cập nhật suy nghĩ hoặc tham gia phòng thoại, hoạt động của họ sẽ hiển thị tại đây.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      height: 1.45,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDmConversation(SpyPalette p, String friend) {
    final c = widget.controller;
    final messages = _dmThreads[friend] ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(() => _activeDmFriend = null),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.textSecondary,
                  side: BorderSide(color: p.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 14),
                label: const Text('Quay lại', style: TextStyle(fontSize: 11)),
              ),
              const SizedBox(width: 10),
              CircleAvatar(
                radius: 14,
                backgroundColor: p.accent.withValues(alpha: 0.2),
                child: Text(
                  friend[0],
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: p.accent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        friend,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: p.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => c.toggleVoiceCall(roomName: 'DM · $friend'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.accent,
                  side: BorderSide(color: p.accent.withValues(alpha: 0.45)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                ),
                icon: const Icon(Icons.call_rounded, size: 14),
                label: const Text('Gọi thoại', style: TextStyle(fontSize: 11)),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: 'Cài đặt đoạn chat',
                color: p.surface,
                icon: Icon(
                  Icons.settings_outlined,
                  size: 17,
                  color: p.textSecondary,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onSelected: (value) {
                  if (value == 'clear') {
                    setState(() => _dmThreads[friend]?.clear());
                  } else {
                    setState(() => _autoDeleteMode = value);
                  }
                },
                itemBuilder: (_) => [
                  for (final opt in const [
                    'Tắt (Giữ vĩnh viễn)',
                    'Tự hủy tức thì (30 giây)',
                    'Tự hủy sau 6 tiếng',
                    'Tự hủy sau 12 tiếng',
                    'Tự hủy sau 24 tiếng (1 ngày)',
                  ])
                    PopupMenuItem(
                      value: opt,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              opt,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          if (_autoDeleteMode == opt)
                            Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: p.accent,
                            ),
                        ],
                      ),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'clear',
                    child: Text(
                      'Xóa toàn bộ tin nhắn',
                      style: TextStyle(fontSize: 12, color: p.danger),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (c.inVoiceCall && c.voiceRoomName == 'DM · $friend')
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: p.surfaceElevated.withValues(alpha: 0.4),
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: p.success.withValues(alpha: 0.2),
                      child: Text(
                        'B',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: p.success,
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: p.accent.withValues(alpha: 0.2),
                      child: Text(
                        friend[0],
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: p.accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: c.micMuted ? 'Bật mic' : 'Tắt mic',
                      onPressed: c.toggleMicMute,
                      icon: Icon(
                        c.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        size: 17,
                        color: c.micMuted ? p.danger : p.textPrimary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cài đặt Thoại & Video',
                      onPressed: () =>
                          showVoiceVideoSettingsDialog(context, c, p),
                      icon: Icon(
                        Icons.tune_rounded,
                        size: 17,
                        color: p.textPrimary,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => c.toggleVoiceCall(),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.danger,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                      ),
                      icon: const Icon(Icons.call_end_rounded, size: 14),
                      label: const Text(
                        'Kết thúc gọi',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: messages.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, idx) {
              final m = messages[idx];
              final isMe = m.sender == 'Bạn';
              return Align(
                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isMe
                          ? p.accent.withValues(alpha: 0.16)
                          : p.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isMe
                            ? p.accent.withValues(alpha: 0.4)
                            : p.border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              m.sender,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: isMe ? p.accent : p.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              m.time,
                              style: TextStyle(
                                fontSize: 9.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          m.text,
                          style: TextStyle(fontSize: 12, color: p.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: p.border)),
          ),
          child: Row(
            children: [
              Builder(
                builder: (btnCtx) => IconButton(
                  tooltip: 'Đính kèm',
                  onPressed: () async {
                    final box = btnCtx.findRenderObject() as RenderBox?;
                    final overlay =
                        Overlay.of(btnCtx).context.findRenderObject()
                            as RenderBox?;
                    if (box == null || overlay == null) return;
                    final topLeft = box.localToGlobal(
                      Offset.zero,
                      ancestor: overlay,
                    );
                    const menuHeight = 148.0;
                    final top = (topLeft.dy - menuHeight - 8).clamp(
                      8.0,
                      overlay.size.height,
                    );
                    final bottom = (overlay.size.height - topLeft.dy + 8).clamp(
                      8.0,
                      overlay.size.height,
                    );
                    final choice = await showMenu<String>(
                      context: btnCtx,
                      color: p.surface,
                      elevation: 12,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: p.border),
                      ),
                      position: RelativeRect.fromLTRB(
                        topLeft.dx,
                        top,
                        overlay.size.width - topLeft.dx - 240,
                        bottom,
                      ),
                      items: [
                        for (final label in const [
                          'Tải Lên Tệp',
                          'Gửi Ảnh',
                          'Chia sẻ Album',
                        ])
                          PopupMenuItem<String>(
                            value: label,
                            height: 40,
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                      ],
                    );
                    if (!mounted || choice == null) return;
                    if (choice == 'Chia sẻ Album') {
                      await _showShareAlbumPicker(
                        context,
                        c,
                        p,
                        onPick: (alb) {
                          _dmCtrl.text =
                              '💿 Album: ${alb.name} (${alb.trackCount} bài)';
                          _sendDm();
                        },
                      );
                    } else if (choice == 'Gửi Ảnh') {
                      final path = await Win32Bridge.pickImageFile();
                      if (path != null && path.isNotEmpty) {
                        final fileName = path.split(RegExp(r'[/\\]')).last;
                        final cdnUrl = await c.uploadImageToR2(
                          folder: 'chat',
                          scope: 'dm',
                          filePath: path,
                        );
                        _dmCtrl.text = cdnUrl != null
                            ? '🖼️ $cdnUrl'
                            : '🖼️ [Ảnh] $fileName';
                      }
                    } else if (choice == 'Tải Lên Tệp') {
                      final path = await Win32Bridge.pickAudioFile();
                      if (path != null && path.isNotEmpty) {
                        final fileName = path.split(RegExp(r'[/\\]')).last;
                        final cdnUrl = await c.uploadFileToR2(
                          scope: 'dm',
                          filePath: path,
                        );
                        _dmCtrl.text = cdnUrl != null
                            ? '📎 $fileName — $cdnUrl'
                            : '📎 [Tệp] $fileName';
                      }
                    }
                  },
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(Icons.add_rounded, size: 18, color: p.textMuted),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: _dmCtrl,
                  onSubmitted: (_) => _sendDm(),
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Nhắn tin riêng cho $friend...',
                    hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _sendDm,
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                ),
                child: const Text('Gửi', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VoiceDockCircle extends StatelessWidget {
  const _VoiceDockCircle({
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final SpyPalette palette;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bg = danger
        ? p.danger.withValues(alpha: 0.18)
        : (active ? p.accent.withValues(alpha: 0.18) : p.surfaceElevated);
    final fg = danger ? p.danger : (active ? p.accent : p.textPrimary);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: Border.all(
              color: danger
                  ? p.danger.withValues(alpha: 0.4)
                  : (active ? p.accent.withValues(alpha: 0.4) : p.border),
            ),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: fg),
        ),
      ),
    );
  }
}

Future<void> _showCreateChannelDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette p, {
  required String kind,
}) async {
  final ctrl = TextEditingController();
  final isVoice = kind == 'voice';
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.border),
      ),
      title: Text(
        isVoice ? 'Tạo phòng thoại mới' : 'Tạo kênh chat mới',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        style: TextStyle(fontSize: 13, color: p.textPrimary),
        decoration: InputDecoration(
          hintText: isVoice ? 'vd: Phòng nghe nhạc đêm' : 'vd: nhạc-chill',
          hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
          isDense: true,
          filled: true,
          fillColor: p.background,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text('Hủy', style: TextStyle(color: p.textSecondary)),
        ),
        FilledButton(
          onPressed: () {
            final name = ctrl.text.trim();
            if (name.isNotEmpty) {
              controller.createSpyJamChannel(name: name, kind: kind);
            }
            Navigator.of(ctx).pop();
          },
          style: FilledButton.styleFrom(
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
          ),
          child: const Text('Tạo'),
        ),
      ],
    ),
  );
}

Future<void> _showShareAlbumPicker(
  BuildContext context,
  FerrumController controller,
  SpyPalette p, {
  required ValueChanged<AlbumSummary> onPick,
}) async {
  if (controller.albums.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'Bạn chưa có album nào để chia sẻ. Hãy tạo album trong mục Album của bạn.',
          style: TextStyle(fontSize: 12),
        ),
        duration: Duration(seconds: 2),
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.border),
      ),
      title: Text(
        'Chọn Album để chia sẻ',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final alb in controller.albums)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: Icon(Icons.album_rounded, color: p.accent, size: 18),
                title: Text(
                  alb.name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                subtitle: Text(
                  '${alb.trackCount} bài hát',
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onPick(alb);
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text('Đóng', style: TextStyle(color: p.textSecondary)),
        ),
      ],
    ),
  );
}

class _WatchPartyPlayerCard extends StatefulWidget {
  const _WatchPartyPlayerCard({
    required this.controller,
    required this.palette,
    required this.onClose,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onClose;

  @override
  State<_WatchPartyPlayerCard> createState() => _WatchPartyPlayerCardState();
}

class _WatchPartyPlayerCardState extends State<_WatchPartyPlayerCard> {
  final TextEditingController _urlCtrl = TextEditingController();
  WebviewController? _webview;
  bool _webviewReady = false;
  bool _loading = false;
  String? _videoId;
  String? _statusMsg;

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  @override
  void initState() {
    super.initState();
    _videoId = _currentTrackVideoId();
    if (_supportsWebview) {
      unawaited(_initWebview());
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(Colors.black);
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      if (!mounted) {
        await wv.dispose();
        return;
      }
      setState(() => _webviewReady = true);
      if (_videoId != null) {
        await _loadVideo(_videoId!);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMsg = 'Không khởi tạo được WebView2: $e');
      }
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  String? _currentTrackVideoId() {
    final c = widget.controller;
    final s = c.snapshot;
    if (!s.hasTrack || s.source.toLowerCase() != 'youtube') return null;
    return YoutubeVideoResolver.extractVideoId(s.trackId) ??
        (s.coverArt != null
            ? YoutubeVideoResolver.extractVideoId(s.coverArt!)
            : null);
  }

  Future<void> _loadVideo(String vid) async {
    setState(() {
      _videoId = vid;
      _loading = true;
      _statusMsg = null;
    });
    final wv = _webview;
    if (wv == null || !_webviewReady) {
      setState(() => _loading = false);
      return;
    }
    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid,
        startSec: 0,
        muted: false,
        showControls: true,
      );
      await wv.loadUrl(url);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = 'Đang phát video ($vid)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = 'Lỗi tải video: $e';
      });
    }
  }

  void _submitUrl() {
    final raw = _urlCtrl.text.trim();
    final vid = YoutubeVideoResolver.extractVideoId(raw);
    if (vid == null) {
      setState(
        () => _statusMsg = 'Link hoặc ID YouTube không hợp lệ (ví dụ: https://youtu.be/dQw4w9WgXcQ).',
      );
      return;
    }
    unawaited(_loadVideo(vid));
  }

  Future<void> _pickTag(String query) async {
    setState(() {
      _loading = true;
      _statusMsg = 'Đang tìm "$query" trên YouTube...';
    });
    await widget.controller.search(query);
    if (!mounted) return;
    for (final t in widget.controller.searchResults) {
      final vid =
          YoutubeVideoResolver.extractVideoId(t.id) ??
          YoutubeVideoResolver.extractVideoId(t.pathOrUrl) ??
          YoutubeVideoResolver.extractVideoId(t.coverArt ?? '');
      if (vid != null) {
        _urlCtrl.text = 'https://www.youtube.com/watch?v=$vid';
        await _loadVideo(vid);
        return;
      }
    }
    setState(() {
      _loading = false;
      _statusMsg = 'Không tìm thấy video YouTube cho "$query".';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final trackVid = _currentTrackVideoId();
    final showWebview =
        _supportsWebview &&
        _webviewReady &&
        _videoId != null &&
        _webview != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 92),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.dialogSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.borderStrong),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: p.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.tv_rounded, size: 16, color: p.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      'Watch Party',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    if (trackVid != null)
                      TextButton.icon(
                        onPressed: () {
                          _urlCtrl.text =
                              'https://www.youtube.com/watch?v=$trackVid';
                          unawaited(_loadVideo(trackVid));
                        },
                        icon: Icon(
                          Icons.music_note_rounded,
                          size: 14,
                          color: p.accent,
                        ),
                        label: Text(
                          'Bài đang phát',
                          style: TextStyle(fontSize: 11.5, color: p.accent),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Đóng Watch Party',
                      onPressed: widget.onClose,
                      iconSize: 16,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _urlCtrl,
                        onSubmitted: (_) => _submitUrl(),
                        style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText:
                              'Dán link YouTube hoặc Video ID (11 ký tự)...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                          filled: true,
                          fillColor: p.surfaceElevated,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _submitUrl,
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                      child: const Text(
                        'Phát',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.borderStrong),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (showWebview)
                          Webview(_webview!)
                        else
                          Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.ondemand_video_rounded,
                                  size: 40,
                                  color: p.textMuted,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _videoId != null
                                      ? 'Sẵn sàng phát YouTube ($_videoId)'
                                      : 'Dán link YouTube hoặc chọn chủ đề bên dưới để xem cùng nhau',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_loading)
                          Container(
                            color: Colors.black.withValues(alpha: 0.45),
                            alignment: Alignment.center,
                            child: CircularProgressIndicator(color: p.accent),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _statusMsg!,
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final tag in const [
                      'Lofi Chill',
                      'MV Vpop',
                      'EDM Remix',
                      'Anime OST',
                      'Podcast',
                    ])
                      OutlinedButton(
                        onPressed: () => unawaited(_pickTag(tag)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textSecondary,
                          side: BorderSide(color: p.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: Text(tag, style: const TextStyle(fontSize: 11)),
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
