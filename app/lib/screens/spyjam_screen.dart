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
import 'package:spytify_ferrum/state/spy_mentions.dart';
import 'package:spytify_ferrum/state/vesper_icons.dart';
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
import 'package:spytify_ferrum/widgets/spy_mark.dart';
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
import 'package:spytify_ferrum/widgets/vesper_icon_picker.dart';
import 'package:spytify_ferrum/widgets/vesper_perch.dart';
import 'package:webview_windows/webview_windows.dart';

part 'spyjam/spyjam_chat.dart';
part 'spyjam/spyjam_compose.dart';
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
  const _SpyJamLoadingView({required this.palette, this.title, this.note});

  final SpyPalette palette;

  /// Đang chờ gì; để trống là đang vào Spy Jam.
  final String? title;
  final String? note;

  @override
  State<_SpyJamLoadingView> createState() => _SpyJamLoadingViewState();
}

class _SpyJamLoadingViewState extends State<_SpyJamLoadingView>
    with SingleTickerProviderStateMixin {
  static const int _columns = 40;
  static final List<(int, int)> _cells = SpyMark.cells(_columns);

  late final AnimationController _loopCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _loopCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final still = MediaQuery.disableAnimationsOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    const size = 128.0;
    return ColoredBox(
      color: p.background,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: size,
                child: still
                    ? SpyMark(size: size, color: p.accent)
                    : CustomPaint(
                        painter: _SpyJamPixelLoopPainter(
                          progress: _loopCtrl,
                          cells: _cells,
                          columns: _columns,
                          color: p.accent,
                          front: p.textPrimary,
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.title ?? tr('Đang vào Spy Jam', 'Opening Spy Jam'),
                textAlign: TextAlign.center,
                style: spyDisplayStyle(p, size: 26),
              ),
              const SizedBox(height: 6),
              Text(
                widget.note ??
                    tr('Đang nối với máy chủ', 'Connecting to the server'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vòng lặp hạt pixel: bay tụ từ phải vào giữa (0.0 → 0.44), giữ nhẹ ở giữa
/// (0.44 → 0.58), rồi tan dần từ giữa về bên trái (0.58 → 1.0).
class _SpyJamPixelLoopPainter extends CustomPainter {
  _SpyJamPixelLoopPainter({
    required this.progress,
    required this.cells,
    required this.columns,
    required this.color,
    required this.front,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final List<(int, int)> cells;
  final int columns;
  final Color color;
  final Color front;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final cell = size.width / columns;
    final paint = Paint()..isAntiAlias = false;

    for (final (x, y) in cells) {
      final noise = (((x * 73856093) ^ (y * 19349663)) & 255) / 255.0;
      double dx = 0;
      double dy = 0;
      double alpha = 1;
      double scale = 0.92;
      var moving = false;

      if (t < 0.44) {
        // Pha vào: bay từ bên phải (+x) vào giữa.
        final phase = t / 0.44;
        final delay = 0.34 * (1.0 - x / columns) * 0.65 + noise * 0.14;
        final local = ((phase - delay) / 0.52).clamp(0.0, 1.0);
        if (local <= 0) continue;
        final settle = Curves.easeOutCubic.transform(local);
        final away = 1.0 - settle;
        dx = away * (16.0 + noise * 24.0);
        dy = away * (noise - 0.5) * 20.0;
        alpha = settle;
        scale = 0.42 + 0.50 * settle;
        moving = away > 0.03;
      } else if (t > 0.58) {
        // Pha ra: tan từ giữa bay về bên trái (-x) và mờ dần.
        final phase = (t - 0.58) / 0.42;
        final delay = 0.34 * (x / columns) * 0.65 + noise * 0.14;
        final local = ((phase - delay) / 0.52).clamp(0.0, 1.0);
        final drift = Curves.easeInCubic.transform(local);
        dx = -drift * (16.0 + noise * 24.0);
        dy = drift * (noise - 0.5) * 20.0;
        alpha = 1.0 - drift;
        if (alpha <= 0.01) continue;
        scale = 0.92 - 0.50 * drift;
        moving = drift > 0.03;
      }

      final edge = cell * scale;
      final at = Offset((x + dx) * cell, (y + dy) * cell);
      paint.color = (noise > 0.86 && moving ? front : color).withValues(
        alpha: alpha.clamp(0.0, 1.0),
      );
      canvas.drawRect(at & Size.square(edge), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpyJamPixelLoopPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.front != front;
}

class _SpyJamScreenState extends State<SpyJamScreen> {
  final VesperTextController _msgCtrl = VesperTextController();
  SpyJamMessageDto? _replyingTo;
  SpyJamMessageDto? _editing;

  /// Chữ đang gõ dở trước khi bấm sửa một tin.
  String _draft = '';
  bool? _showMembers;
  bool _watchPartyOpen = false;
  bool _compactChatOpen = false;
  late final _DirectMessages _directMessages;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _directMessages = _DirectMessages(c);
    if ((!c.rustReady || c.authSession.authenticated) &&
        (!c.spyJamLoaded || (c.rustReady && !c.spyFriendsLoaded))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if ((!c.rustReady || c.authSession.authenticated) &&
            !c.spyJamLoaded &&
            !c.spyJamLoading) {
          c.loadSpyJam();
        }
        if (c.rustReady &&
            c.authSession.authenticated &&
            !c.spyFriendsLoaded &&
            !c.spyFriendsLoading) {
          unawaited(c.ensureSpyFriendsLoaded());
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

  Future<void> _send({String? imageUrl}) async {
    final text = _msgCtrl.wireText.trim();
    if (text.isEmpty && imageUrl == null) return;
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
      imageUrl: imageUrl,
    );
  }

  void _startEditing(SpyJamMessageDto message) {
    if (_editing == null) _draft = _msgCtrl.text;
    _msgCtrl.setWireText(message.body);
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
    if (_compactChatOpen) setState(() => _compactChatOpen = false);
    c
      ..setSpyJamShowFriends(false)
      ..setListeningRoomOpen(false)
      ..selectServer(id);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    if (c.rustReady && !c.authSession.authenticated) {
      _syncChatInCorner(false);
      return _buildLoginRequiredGate(context, c, p);
    }
    if (c.spyJamLoading ||
        (c.rustReady && !c.spyJamLoaded) ||
        (c.rustReady && c.authSession.authenticated && !c.spyFriendsLoaded)) {
      _syncChatInCorner(false);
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

    final showFriends = c.spyJamShowFriends || server == null;
    if (c.inListeningRoom && !showFriends) {
      return _buildRoom(context, c, p, server, channel);
    }
    final serverRow = _ServerRow(
      controller: c,
      palette: p,
      showFriends: showFriends,
      onShowFriends: () => c.setSpyJamShowFriends(true),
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

  void _syncMobileFullScreenChat(bool open) {
    final c = widget.controller;
    if (c.spyJamMobileFullScreenChat == open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) c.setSpyJamMobileFullScreenChat(open);
    });
  }

  /// Ô nhắn tin nằm ở góc thì Vesper tránh đi, xem [VesperPerch].
  void _syncChatInCorner(bool inCorner) {
    final c = widget.controller;
    if (c.spyJamChatInCorner == inCorner) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) c.setSpyJamChatInCorner(inCorner);
    });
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
    _syncMobileFullScreenChat(false);
    return LayoutBuilder(
      builder: (context, box) {
        // Cửa sổ hẹp thì nhường chỗ cho đoạn chat, bấm nút mới hiện thành viên.
        final showMembers = _showMembers ?? box.maxWidth >= 1040;
        final friends = showFriends || server == null;
        final chatting = friends
            ? _directMessages.activeFriend != null
            : !showMembers;
        _syncChatInCorner(chatting);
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
                child: _besideVesper(
                  !chatting,
                  _FriendsView(
                    controller: c,
                    palette: p,
                    messages: _directMessages,
                    onOpenServer: _openServer,
                  ),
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
                _besideVesper(true, _buildMembers(c, p)),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _besideVesper(bool beside, Widget child) => beside
      ? VesperPerch.reserve(context, widget.controller, child: child)
      : child;

  void _showCompactMembersSheet(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.isLiquidGlass ? Colors.transparent : p.dialogSurface,
      showDragHandle: !p.isLiquidGlass,
      builder: (sheet) => ListenableBuilder(
        listenable: c,
        builder: (_, _) {
          final sp = c.palette;
          final body = _buildMembers(
            c,
            sp,
            fullWidth: true,
            beforeMessage: () => Navigator.pop(sheet),
          );
          if (!sp.isLiquidGlass) return body;
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: SpyGlass(
              palette: sp,
              blurEnabled: !c.profile.lowPowerEffects,
              radius: 28,
              rim: 6,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 4),
                      decoration: BoxDecoration(
                        color: sp.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Expanded(child: body),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Bản điện thoại: danh sách kênh/phòng xếp dọc; bấm vào kênh trượt đoạn chat
  /// từ phải sang trái, bấm quay lại trượt từ trái sang phải.
  Widget _buildCompact(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
    Widget serverRow,
    SpyJamServerDto? server,
    SpyJamChannelDto? channel,
    bool showFriends,
  ) {
    final chattingDm = showFriends && _directMessages.activeFriend != null;
    final inServer = !showFriends && server != null;
    final showServerChat = inServer && _compactChatOpen;
    _syncMobileFullScreenChat(chattingDm || showServerChat);
    _syncChatInCorner(false);

    if (inServer) {
      final channelsPage = Column(
        key: ValueKey('compact-channels-${server.id}'),
        children: [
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    server.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: spyDisplayStyle(p, size: 24),
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.person_add_alt_1_outlined,
                  tooltip: tr('Mời bạn', 'Invite friends'),
                  onTap: () => showSpyJamInviteDialog(
                    context,
                    c,
                    p,
                    isVoice: false,
                    channelName: server.name,
                  ),
                  filled: false,
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.people_outline_rounded,
                  tooltip: tr('Thành viên', 'Member'),
                  onTap: () => _showCompactMembersSheet(context, c, p),
                  filled: false,
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.settings_outlined,
                  tooltip: tr(
                    'Cài đặt máy chủ & Quản lý thành viên',
                    'Server settings and members',
                  ),
                  onTap: () => showSpyJamServerSettingsDialog(
                    context,
                    c,
                    serverId: server.id,
                  ),
                  filled: false,
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: _ChannelList(
                controller: c,
                palette: p,
                server: server,
                screenSharing: c.screenSharing,
                showHeader: false,
                onSelectTextChannel: _openTextChannel,
                onSelectVoiceChannel: _openVoiceRoom,
                onOpenSettings: () => showSpyJamServerSettingsDialog(
                  context,
                  c,
                  serverId: server.id,
                ),
              ),
            ),
          ),
        ],
      );

      final chatPage = Column(
        key: ValueKey('compact-chat-${server.id}'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 8, 4),
            child: Row(
              children: [
                _RoundButton(
                  palette: p,
                  icon: Icons.arrow_back_rounded,
                  tooltip: tr('Danh sách phòng', 'Channels & rooms'),
                  onTap: () => setState(() => _compactChatOpen = false),
                  filled: false,
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel != null ? '#${channel.name}' : server.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: spyDisplayStyle(p, size: 22),
                      ),
                      Text(
                        server.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.people_outline_rounded,
                  tooltip: tr('Thành viên', 'Member'),
                  onTap: () => _showCompactMembersSheet(context, c, p),
                  filled: false,
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.settings_outlined,
                  tooltip: tr(
                    'Cài đặt máy chủ & Quản lý thành viên',
                    'Server settings and members',
                  ),
                  onTap: () => showSpyJamServerSettingsDialog(
                    context,
                    c,
                    serverId: server.id,
                  ),
                  filled: false,
                ),
              ],
            ),
          ),
          if (c.inVoiceCall)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: _ConnectedVoiceCard(
                controller: c,
                palette: p,
                onOpen: _openCurrentRoom,
              ),
            ),
          Expanded(
            child: _buildChatPane(context, c, p, server, channel, false),
          ),
        ],
      );

      return ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final isChat = child.key.toString().contains('compact-chat-');
            final begin = isChat
                ? const Offset(1.0, 0.0)
                : const Offset(-0.28, 0.0);
            return SlideTransition(
              position: Tween<Offset>(
                begin: begin,
                end: Offset.zero,
              ).animate(animation),
              child: child,
            );
          },
          child: showServerChat ? chatPage : channelsPage,
        ),
      );
    }

    return Column(
      children: [
        if (!chattingDm)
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
        Expanded(
          child: _FriendsView(
            controller: c,
            palette: p,
            messages: _directMessages,
            onOpenServer: _openServer,
            compact: true,
          ),
        ),
      ],
    );
  }

  void _openTextChannel(String id) {
    widget.controller.setListeningRoomOpen(false);
    widget.controller.selectChannel(id);
    if (widget.compact && !_compactChatOpen) {
      setState(() => _compactChatOpen = true);
    }
  }

  /// Mở phòng đang nghe từ thẻ cuộc gọi.
  void _openCurrentRoom(String name) {
    if (name.startsWith('DM · ')) return _openVoiceRoom(name);
    widget.controller.setSpyJamShowFriends(false);
    unawaited(widget.controller.openCurrentListeningRoom());
  }

  void _openVoiceRoom(String name) {
    // Cuộc gọi riêng nằm trong đoạn chat với người đó.
    final friend = name.startsWith('DM · ') ? name.substring(5) : null;
    widget.controller.setSpyJamShowFriends(friend != null);
    if (friend != null) _directMessages.open(friend);
    widget.controller
      ..joinVoiceRoom(name)
      ..setListeningRoomOpen(friend == null);
  }

  Widget _buildMembers(
    FerrumController c,
    SpyPalette p, {
    bool fullWidth = false,
    VoidCallback? beforeMessage,
  }) {
    return _MemberSidebar(
      controller: c,
      palette: p,
      fullWidth: fullWidth,
      onMessageMember: (name) {
        beforeMessage?.call();
        c.setSpyJamShowFriends(true);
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
